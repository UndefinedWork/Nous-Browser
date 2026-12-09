import * as v from 'valibot'

import { automationMessageTextSchema, type AutomationMessage } from '@open-pencil/collab/automation'
import { ALL_TOOLS, isToolExposed, toolInputFor, toolJSONSchema } from '@open-pencil/core/tools'
import { errorMessage } from '@open-pencil/std/errors'
import { isRecord } from '@open-pencil/std/records'
import { SECOND_MS } from '@open-pencil/std/timing'

import { makeFigmaFromStore } from '@/app/automation/bridge/figma-factory'
import { createAutomationCommandHandlers } from '@/app/automation/bridge/handlers'
import { automationFiles } from '@/app/automation/bridge/server'
import { listAutomationDocuments } from '@/app/automation/bridge/target'
import type { EditorStore } from '@/app/editor/active-store'
import { APP_VERSION } from '@/app/runtime/version'
import { IS_BROWSER } from '@/constants'

interface NousBridgeInfo {
  wsUrl: string
  token: string
}

const bridgeInfoSchema = v.object({
  wsUrl: v.pipe(v.string(), v.nonEmpty()),
  token: v.pipe(v.string(), v.nonEmpty())
})

const RECONNECT_DELAY_MS = 1.5 * SECOND_MS

async function fetchBridgeInfo(): Promise<NousBridgeInfo | null> {
  if (!IS_BROWSER) return null
  if (window.location.hostname !== '127.0.0.1' && window.location.hostname !== 'localhost') {
    return null
  }
  try {
    const res = await fetch('/__nous__/bridge-info', {
      cache: 'no-store',
      credentials: 'same-origin'
    })
    if (!res.ok) return null
    const parsed = v.safeParse(bridgeInfoSchema, await res.json())
    return parsed.success ? parsed.output : null
  } catch {
    return null
  }
}

function handleListTools(args: unknown): unknown {
  const obj = isRecord(args) ? args : {}
  const query = typeof obj.query === 'string' ? obj.query.trim().toLowerCase() : ''
  const mutatesFilter = typeof obj.mutates === 'boolean' ? obj.mutates : undefined
  const includeSchema =
    typeof obj.include_schema === 'boolean' ? obj.include_schema : query.length > 0

  const tools = ALL_TOOLS.filter((def) => {
    if (!isToolExposed(def, 'mcp')) return false
    if (mutatesFilter !== undefined && def.mutates !== mutatesFilter) return false
    if (!query) return true
    return (
      def.name.toLowerCase().includes(query) ||
      def.description.toLowerCase().includes(query) ||
      def.capabilities.some((c) => c.toLowerCase().includes(query))
    )
  }).map((def) => {
    const entry: Record<string, unknown> = {
      name: def.name,
      description: def.description,
      mutates: def.mutates,
      capabilities: def.capabilities
    }
    if (def.documentKinds) entry.document_kinds = def.documentKinds
    if (includeSchema) {
      try {
        entry.input_schema = toolJSONSchema(toolInputFor(def, 'mcp'))
      } catch {
        entry.input_schema = { type: 'object' }
      }
    }
    return entry
  })

  return {
    ok: true,
    result: {
      total_tools: ALL_TOOLS.filter((d) => isToolExposed(d, 'mcp')).length,
      matched: tools.length,
      tools
    }
  }
}

function handleStatus(store: EditorStore): unknown {
  const documents = listAutomationDocuments(store)
  const pages = store.graph.getPages().map((page) => ({
    id: page.id,
    name: page.name,
    active: page.id === store.state.currentPageId,
    child_count: store.graph.getChildren(page.id).length
  }))
  const selection = [...store.state.selectedIds]
    .map((id) => store.graph.getNode(id))
    .filter((node): node is NonNullable<typeof node> => node !== undefined)
    .map((node) => ({
      id: node.id,
      name: node.name,
      type: node.type,
      x: Math.round(node.x),
      y: Math.round(node.y),
      width: Math.round(node.width),
      height: Math.round(node.height)
    }))

  return {
    ok: true,
    result: {
      connected: true,
      open_pencil_version: APP_VERSION,
      document_name: store.state.documentName,
      document_kind: store.state.documentKind,
      current_page_id: store.state.currentPageId,
      pages,
      selection,
      documents,
      available_tool_count: ALL_TOOLS.filter((d) => isToolExposed(d, 'mcp')).length
    }
  }
}

/**
 * Connects the OpenPencil editor running inside Nous Browser to Nous Browser's
 * local loopback WebSocket bridge so external MCP agents (Claude, Codex,
 * Antigravity, Gemini) can inspect, edit, and export live design documents.
 */
export function startNousBridge(getStore: () => EditorStore): () => void {
  let stopped = false
  let ws: WebSocket | null = null
  let reconnectTimer: ReturnType<typeof setTimeout> | undefined
  const running = new Map<string, { controller: AbortController; socket: WebSocket }>()

  function scheduleReconnect(info: NousBridgeInfo) {
    if (stopped || reconnectTimer) return
    reconnectTimer = setTimeout(() => {
      reconnectTimer = undefined
      if (!stopped) connect(info)
    }, RECONNECT_DELAY_MS)
  }

  function connect(info: NousBridgeInfo) {
    if (stopped) return
    const { handleRequest } = createAutomationCommandHandlers(
      makeFigmaFromStore,
      automationFiles(info.wsUrl, info.token)
    )

    let socket: WebSocket
    try {
      socket = new WebSocket(info.wsUrl)
      ws = socket
    } catch {
      scheduleReconnect(info)
      return
    }

    socket.onopen = () => {
      socket.send(JSON.stringify({ type: 'register', token: info.token } satisfies AutomationMessage))
    }

    socket.onmessage = async (event) => {
      try {
        const parsed = v.safeParse(automationMessageTextSchema, event.data)
        if (!parsed.success) return
        const msg = parsed.output
        if (msg.type === 'cancel') {
          const call = running.get(msg.id)
          if (call?.socket === socket) {
            call.controller.abort(new Error('The request timed out and was cancelled'))
          }
          return
        }
        if (msg.type !== 'request') return

        const controller = new AbortController()
        const call = { controller, socket }
        running.set(msg.id, call)

        try {
          let result: unknown
          const store = getStore()

          if (msg.command === 'nous_list_tools') {
            result = handleListTools(msg.args)
          } else if (msg.command === 'nous_status') {
            result = handleStatus(store)
          } else if (msg.command === 'nous_batch') {
            const batchArgs = isRecord(msg.args) ? msg.args : {}
            const operations = Array.isArray(batchArgs.operations) ? batchArgs.operations : []
            const continueOnError = batchArgs.continue_on_error === true
            const documentId =
              typeof batchArgs.document_id === 'string' ? batchArgs.document_id : undefined
            const pageId = typeof batchArgs.page_id === 'string' ? batchArgs.page_id : undefined

            const results: Array<Record<string, unknown>> = []
            let succeeded = 0
            let failed = 0

            for (let i = 0; i < operations.length; i++) {
              const op = operations[i]
              if (!isRecord(op) || typeof op.tool !== 'string' || !op.tool) {
                failed++
                results.push({ index: i, ok: false, error: 'Each operation requires a tool name.' })
                if (!continueOnError) break
                continue
              }
              const toolArgs: Record<string, unknown> = {
                name: op.tool,
                args: isRecord(op.args) ? op.args : {}
              }
              if (documentId) toolArgs.document_id = documentId
              if (pageId) toolArgs.page_id = pageId
              try {
                const step = (await handleRequest(
                  getStore(),
                  'tool',
                  toolArgs,
                  controller.signal
                )) as Record<string, unknown>
                succeeded++
                results.push({
                  index: i,
                  tool: op.tool,
                  ok: true,
                  result: step.result ?? step
                })
              } catch (err) {
                failed++
                results.push({
                  index: i,
                  tool: op.tool,
                  ok: false,
                  error: errorMessage(err)
                })
                if (!continueOnError) break
              }
            }
            result = {
              ok: failed === 0 || continueOnError,
              result: { succeeded, failed, results }
            }
          } else {
            result = await handleRequest(store, msg.command, msg.args, controller.signal)
          }

          if (socket.readyState !== WebSocket.OPEN) return
          socket.send(JSON.stringify({ type: 'response', id: msg.id, ...(result as object) }))
        } catch (err) {
          if (socket.readyState !== WebSocket.OPEN) return
          socket.send(
            JSON.stringify({
              type: 'response',
              id: msg.id,
              ok: false,
              error: errorMessage(err)
            } satisfies AutomationMessage)
          )
        } finally {
          if (running.get(msg.id) === call) running.delete(msg.id)
        }
      } catch {
        // Ignore malformed bridge frames
      }
    }

    socket.onclose = (event) => {
      if (ws === socket) ws = null
      for (const call of running.values()) {
        if (call.socket === socket) {
          call.controller.abort(new Error('Bridge connection closed'))
        }
      }
      if (!stopped && event.code !== 1000) {
        scheduleReconnect(info)
      }
    }

    socket.onerror = () => {
      socket.close()
    }
  }

  void fetchBridgeInfo().then((info) => {
    if (info && !stopped) connect(info)
  })

  return () => {
    stopped = true
    if (reconnectTimer) {
      clearTimeout(reconnectTimer)
      reconnectTimer = undefined
    }
    for (const call of running.values()) {
      call.controller.abort(new Error('Editor unmounted'))
    }
    running.clear()
    if (ws) {
      ws.close(1000, 'Editor unmounted')
      ws = null
    }
  }
}
