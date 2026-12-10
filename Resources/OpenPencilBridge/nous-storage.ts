import { ref } from 'vue'

import type { SkiaRenderer } from '@open-pencil/core/canvas'
import { documentThumbnailSubject } from '@open-pencil/core/io/formats/fig'
import { renderCover } from '@open-pencil/core/io/formats/raster'
import { extractFigThumbnailFromReader, figArchiveKind } from '@open-pencil/fig'
import type { DocumentKind, SceneGraph } from '@open-pencil/scene-graph'
import { errorMessage } from '@open-pencil/std/errors'

import { IS_BROWSER } from '@/constants'

import { StorageDocumentNotFoundError, StorageUnavailableError } from '../errors'
import { defineStorageProvider } from '../registry'
import type { StorageAdapter, StorageDocument, StorageUsage } from '../types'

export const NOUS_STORAGE_PROVIDER_ID = 'nous-library'

export interface NousStorageInfo {
  loaded: boolean
  isUsingICloud: boolean
  folderPath: string
  folderName: string
  documentCount: number
  bytesUsed: number
}

export const nousStorageInfo = ref<NousStorageInfo>({
  loaded: false,
  isUsingICloud: false,
  folderPath: '',
  folderName: 'Designs',
  documentCount: 0,
  bytesUsed: 0
})

interface NousDesignListItem {
  id: string
  filename: string
  name: string
  kind?: string
  size: number
  updatedAt: string
  revision: string | null
  hasCover?: boolean
  isPlaceholder?: boolean
}

interface NousDesignListResponse {
  storage?: {
    isUsingICloud?: boolean
    folderPath?: string
    folderName?: string
  }
  usage?: {
    bytesUsed?: number
    documentCount?: number
  }
  documents?: NousDesignListItem[]
}

let cachedToken: string | null = null
let tokenPromise: Promise<string | null> | null = null

async function fetchNousToken(forceRefresh = false): Promise<string | null> {
  if (!IS_BROWSER) return null
  if (window.location.hostname !== '127.0.0.1' && window.location.hostname !== 'localhost') {
    return null
  }
  if (!forceRefresh && cachedToken) return cachedToken
  if (!forceRefresh && tokenPromise) return tokenPromise

  tokenPromise = (async () => {
    try {
      const response = await fetch('/__nous__/bridge-info', {
        cache: 'no-store',
        credentials: 'same-origin'
      })
      if (!response.ok) return null
      const json = (await response.json()) as { token?: unknown }
      if (typeof json.token === 'string' && json.token.length > 0) {
        cachedToken = json.token
        return cachedToken
      }
      return null
    } catch {
      return null
    } finally {
      tokenPromise = null
    }
  })()

  return tokenPromise
}

async function nousFetch(path: string, init: RequestInit = {}): Promise<Response> {
  const token = await fetchNousToken(false)
  if (!token) {
    throw new StorageUnavailableError('Nous Browser Library storage is unavailable.')
  }
  const makeHeaders = (bearer: string) => {
    const headers = new Headers(init.headers)
    headers.set('Authorization', `Bearer ${bearer}`)
    return headers
  }
  let response = await fetch(path, {
    ...init,
    cache: init.cache ?? 'no-store',
    credentials: 'same-origin',
    headers: makeHeaders(token)
  })
  if (response.status === 401) {
    const refreshed = await fetchNousToken(true)
    if (refreshed) {
      response = await fetch(path, {
        ...init,
        cache: init.cache ?? 'no-store',
        credentials: 'same-origin',
        headers: makeHeaders(refreshed)
      })
    }
  }
  return response
}

function normalizeKind(raw: string | undefined): DocumentKind {
  if (raw === 'board' || raw === 'slides') return raw
  return 'design'
}

function designPath(id: string): string {
  return `/__nous__/designs/${encodeURIComponent(id)}`
}

export async function revealNousDesign(id?: string): Promise<void> {
  try {
    await nousFetch('/__nous__/designs/reveal', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(id ? { id } : {})
    })
  } catch {
    // Best-effort Finder reveal.
  }
}

const listedItemCache = new Map<string, { size: number; hasCover: boolean }>()
let inFlightListPromise: Promise<NousDesignListResponse> | null = null

async function fetchListShared(): Promise<NousDesignListResponse> {
  if (inFlightListPromise) return inFlightListPromise
  inFlightListPromise = (async () => {
    const response = await nousFetch('/__nous__/designs', { method: 'GET' })
    if (!response.ok) {
      throw new Error(`Failed to list designs (HTTP ${response.status})`)
    }
    const data = (await response.json()) as NousDesignListResponse
    updateStorageInfoFromResponse(data)
    listedItemCache.clear()
    for (const item of data.documents ?? []) {
      listedItemCache.set(item.id, {
        size: typeof item.size === 'number' ? item.size : 0,
        hasCover: Boolean(item.hasCover)
      })
    }
    return data
  })().finally(() => {
    inFlightListPromise = null
  })
  return inFlightListPromise
}

export async function refreshNousStorageInfo(): Promise<NousStorageInfo> {
  await fetchListShared()
  return nousStorageInfo.value
}

function updateStorageInfoFromResponse(data: NousDesignListResponse): void {
  const docs = Array.isArray(data.documents) ? data.documents : []
  nousStorageInfo.value = {
    loaded: true,
    isUsingICloud: Boolean(data.storage?.isUsingICloud),
    folderPath: typeof data.storage?.folderPath === 'string' ? data.storage.folderPath : '',
    folderName: typeof data.storage?.folderName === 'string' ? data.storage.folderName : 'Designs',
    documentCount:
      typeof data.usage?.documentCount === 'number' ? data.usage.documentCount : docs.length,
    bytesUsed: typeof data.usage?.bytesUsed === 'number' ? data.usage.bytesUsed : 0
  }
}

function drawNousCover(
  graph: SceneGraph,
  renderer: SkiaRenderer,
  pageId: string
): Uint8Array | null {
  const subject = documentThumbnailSubject(graph, pageId)
  if (!subject) return null
  return renderCover(renderer.ck, renderer, graph, subject.pageId, 640, 360, subject.nodeIds)
}

export function createNousStorageAdapter(): StorageAdapter {
  async function fetchList(): Promise<NousDesignListResponse> {
    return fetchListShared()
  }

  return {
    async testConnection() {
      try {
        const data = await fetchList()
        const location = data.storage?.isUsingICloud ? 'iCloud Drive' : 'Local Library'
        return { ok: true, message: `Connected to Nous Browser ${location}.` }
      } catch (error) {
        return { ok: false, message: errorMessage(error) }
      }
    },

    async listDocuments(): Promise<StorageDocument[]> {
      const data = await fetchList()
      const items = Array.isArray(data.documents) ? data.documents : []
      return items.map((item) => ({
        id: item.id,
        name: item.name,
        kind: normalizeKind(item.kind),
        updatedAt: item.updatedAt,
        metadataAuthoritative: true,
        revision: item.revision ?? null
      }))
    },

    async getDocument(id, onProgress, signal) {
      const response = await nousFetch(designPath(id), { method: 'GET', signal })
      if (response.status === 404) {
        throw new StorageDocumentNotFoundError(`Design "${id}" was not found in Nous Library.`)
      }
      if (!response.ok) {
        throw new Error(`Failed to open design (HTTP ${response.status})`)
      }
      const buffer = await response.arrayBuffer()
      const bytes = new Uint8Array(buffer)
      onProgress?.({ transferredBytes: bytes.byteLength, totalBytes: bytes.byteLength })
      const revision = response.headers.get('X-Nous-Revision')
      return { bytes, revision }
    },

    async putDocument(id, bytes, metadata, onProgress, options) {
      const kind = figArchiveKind(bytes) ?? 'design'
      const name = metadata.name.trim() || 'Untitled'
      const body = new Uint8Array(bytes.byteLength)
      body.set(bytes)
      const response = await nousFetch(designPath(id), {
        method: 'PUT',
        headers: {
          'Content-Type': 'application/octet-stream',
          'X-Nous-Document-Name': encodeURIComponent(name),
          'X-Nous-Document-Kind': kind
        },
        body
      })
      if (!response.ok) {
        throw new Error(`Failed to save design (HTTP ${response.status})`)
      }
      onProgress?.({ transferredBytes: bytes.byteLength, totalBytes: bytes.byteLength })

      if (options?.cover && options.cover.byteLength > 0) {
        const coverCopy = new Uint8Array(options.cover.byteLength)
        coverCopy.set(options.cover)
        void nousFetch(`${designPath(id)}/cover`, {
          method: 'PUT',
          headers: { 'Content-Type': 'image/png' },
          body: coverCopy
        }).catch(() => undefined)
      }

      const result = (await response.json().catch(() => ({}))) as { revision?: string | null }
      return { revision: typeof result.revision === 'string' ? result.revision : null }
    },

    async deleteDocument(id) {
      const response = await nousFetch(designPath(id), { method: 'DELETE' })
      if (!response.ok && response.status !== 404) {
        throw new Error(`Failed to delete design (HTTP ${response.status})`)
      }
    },

    async getDocumentMetadata(id) {
      const data = await fetchList()
      const found = (data.documents ?? []).find((item) => item.id === id)
      return found ? { name: found.name, updatedAt: found.updatedAt } : null
    },

    async getUsage(): Promise<StorageUsage> {
      const data = await fetchList()
      const count = data.usage?.documentCount ?? data.documents?.length ?? 0
      const bytesUsed = data.usage?.bytesUsed ?? 0
      return {
        bytesUsed,
        objectCount: count,
        documentCount: count
      }
    },

    async getThumbnail(id) {
      const cached = listedItemCache.get(id)

      // 1. Only fetch /cover when the server reports one exists (avoids 404 storms for external .fig files).
      if (!cached || cached.hasCover) {
        try {
          const coverResponse = await nousFetch(`${designPath(id)}/cover`, {
            method: 'GET',
            cache: 'default'
          })
          if (coverResponse.ok) {
            const buf = await coverResponse.arrayBuffer()
            if (buf.byteLength > 0) return new Uint8Array(buf)
          }
        } catch {
          // Fall back to reading the thumbnail embedded in the .fig archive.
        }
      }

      // 2. Read embedded thumbnail.png via HTTP Range requests using known size (skipping HEAD).
      try {
        let size = cached?.size ?? 0
        if (!Number.isFinite(size) || size <= 0) {
          const head = await nousFetch(designPath(id), { method: 'HEAD' })
          if (!head.ok) return null
          const sizeHeader = head.headers.get('X-Nous-File-Size') ?? head.headers.get('Content-Length')
          size = Number(sizeHeader ?? 0)
        }
        if (!Number.isFinite(size) || size <= 0) return null
        const extracted = await extractFigThumbnailFromReader({
          size,
          read: async (start, endExclusive) => {
            const end = Math.max(start, Math.min(size - 1, endExclusive - 1))
            const res = await nousFetch(designPath(id), {
              method: 'GET',
              headers: { Range: `bytes=${start}-${end}` }
            })
            if (!res.ok) throw new Error(`Range read failed (HTTP ${res.status})`)
            return new Uint8Array(await res.arrayBuffer())
          }
        })
        // Warm the server-side cover cache so future Home visits load in 1 request.
        if (extracted && extracted.byteLength > 0) {
          const copy = new Uint8Array(extracted.byteLength)
          copy.set(extracted)
          listedItemCache.set(id, { size, hasCover: true })
          void nousFetch(`${designPath(id)}/cover`, {
            method: 'PUT',
            headers: { 'Content-Type': 'image/png' },
            body: copy
          }).catch(() => undefined)
        }
        return extracted
      } catch {
        return null
      }
    }
  }
}

export const NOUS_STORAGE_PROVIDER = defineStorageProvider({
  id: NOUS_STORAGE_PROVIDER_ID,
  label: 'Nous Library',
  description: 'Stored automatically in Nous Browser Library alongside Screenshots and Recordings',
  preferenceFields: [],
  credentialFields: [],
  drawCover: drawNousCover,
  createAdapter: () => createNousStorageAdapter()
})
