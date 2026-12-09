import Foundation
import NousAutomation

/// Handles all `design_*` MCP tools by translating them into RPC calls over
/// `OpenPencilManager`'s live WebSocket bridge to the OpenPencil editor tab.
@MainActor
enum OpenPencilAutomation {
    static let toolNames: Set<String> = [
        "design_status",
        "design_open",
        "design_list_tools",
        "design_get_tree",
        "design_get_node",
        "design_query",
        "design_call_tool",
        "design_batch",
        "design_eval",
        "design_export_image",
        "design_export_code",
        "design_file"
    ]

    static func execute(
        tool: String,
        arguments args: [String: JSONValue],
        windows: BrowserWindowManager
    ) async -> AutomationResponse {
        do {
            try Task.checkCancellation()
            return try await perform(tool: tool, args: args, windows: windows)
        } catch is CancellationError {
            return AutomationResponse(error: "The Design Studio operation was cancelled.")
        } catch {
            return AutomationResponse(error: error.localizedDescription)
        }
    }

    private static func perform(
        tool: String,
        args: [String: JSONValue],
        windows: BrowserWindowManager
    ) async throws -> AutomationResponse {
        let manager = OpenPencilManager.shared

        switch tool {
        case "design_status":
            guard manager.isEditorConnected else {
                let existingTab = manager.findExistingEditorTab(in: windows)
                return AutomationResponse(result: .object([
                    "connected": .bool(false),
                    "server_running": .bool(manager.isServerRunning),
                    "editor_tab_id": existingTab.map { .string($0.id.uuidString) } ?? .null,
                    "hint": .string("Call design_open to open Design Studio in Nous Browser and connect to its live canvas.")
                ]))
            }
            let response = try await manager.callRPC(command: "nous_status")
            var body = unwrapResultObject(response)
            if let tab = manager.findExistingEditorTab(in: windows) {
                body["editor_tab_id"] = .string(tab.id.uuidString)
            }
            return AutomationResponse(result: .object(body))

        case "design_open":
            let tab = try await manager.ensureConnectedEditor(windows: windows, autoOpen: true)
            if let filePath = args["file_path"]?.stringValue {
                let openResponse = try await manager.callRPC(
                    command: "open_document",
                    args: .object(["path": .string(filePath)])
                )
                var body = unwrapResultObject(openResponse)
                if let tab { body["editor_tab_id"] = .string(tab.id.uuidString) }
                return AutomationResponse(result: .object(body))
            }
            if args["create_new"]?.boolValue == true {
                var createArgs: [String: JSONValue] = [:]
                if let name = args["name"]?.stringValue { createArgs["name"] = .string(name) }
                if let kind = args["kind"]?.stringValue { createArgs["kind"] = .string(kind) }
                let created = try await manager.callRPC(command: "create_document", args: .object(createArgs))
                var body = unwrapResultObject(created)
                if let tab { body["editor_tab_id"] = .string(tab.id.uuidString) }
                return AutomationResponse(result: .object(body))
            }
            let status = try await manager.callRPC(command: "nous_status")
            var body = unwrapResultObject(status)
            if let tab { body["editor_tab_id"] = .string(tab.id.uuidString) }
            return AutomationResponse(result: .object(body))

        case "design_list_tools":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            var payload: [String: JSONValue] = [:]
            if let query = args["query"]?.stringValue { payload["query"] = .string(query) }
            if let mutates = args["mutates"]?.boolValue { payload["mutates"] = .bool(mutates) }
            if let includeSchema = args["include_schema"]?.boolValue { payload["include_schema"] = .bool(includeSchema) }
            let response = try await manager.callRPC(command: "nous_list_tools", args: .object(payload))
            return AutomationResponse(result: unwrapResult(response))

        case "design_get_tree":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            var inner: [String: JSONValue] = [:]
            if let rootID = args["root_id"]?.stringValue { inner["root_id"] = .string(rootID) }
            if let depth = args["depth"]?.doubleValue { inner["depth"] = .number(depth) }
            let response = try await callTool(
                name: "get_page_tree",
                toolArgs: inner,
                targetArgs: args,
                manager: manager
            )
            return AutomationResponse(result: unwrapResult(response))

        case "design_get_node":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            if let id = args["id"]?.stringValue {
                let response = try await callTool(
                    name: "get_node",
                    toolArgs: ["id": .string(id)],
                    targetArgs: args,
                    manager: manager
                )
                return AutomationResponse(result: unwrapResult(response))
            } else {
                let response = try await manager.callRPC(
                    command: "selection",
                    args: targetObject(from: args)
                )
                return AutomationResponse(result: .object(["selection": unwrapResult(response)]))
            }

        case "design_query":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            if let xpath = args["xpath"]?.stringValue {
                let response = try await callTool(
                    name: "query_nodes",
                    toolArgs: ["selector": .string(xpath)],
                    targetArgs: args,
                    manager: manager
                )
                return AutomationResponse(result: unwrapResult(response))
            }
            var findArgs: [String: JSONValue] = [:]
            if let type = args["type"]?.stringValue { findArgs["type"] = .string(type) }
            if let name = args["name"]?.stringValue { findArgs["name"] = .string(name) }
            let response = try await callTool(
                name: "find_nodes",
                toolArgs: findArgs,
                targetArgs: args,
                manager: manager
            )
            return AutomationResponse(result: unwrapResult(response))

        case "design_call_tool":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            guard let name = args["name"]?.stringValue else {
                throw AutomationError("Missing required argument: name.")
            }
            let toolArgs = args["arguments"]?.objectValue ?? [:]
            let response = try await callTool(
                name: name,
                toolArgs: toolArgs,
                targetArgs: args,
                manager: manager
            )
            return AutomationResponse(result: unwrapResult(response))

        case "design_batch":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            guard let operations = args["operations"]?.arrayValue else {
                throw AutomationError("Missing required argument: operations.")
            }
            var payload = targetFields(from: args)
            payload["operations"] = .array(operations)
            if let cont = args["continue_on_error"]?.boolValue {
                payload["continue_on_error"] = .bool(cont)
            }
            let response = try await manager.callRPC(command: "nous_batch", args: .object(payload))
            return AutomationResponse(result: unwrapResult(response))

        case "design_eval":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            guard let code = args["code"]?.stringValue else {
                throw AutomationError("Missing required argument: code.")
            }
            var payload = targetFields(from: args)
            payload["code"] = .string(code)
            let response = try await manager.callRPC(command: "eval", args: .object(payload))
            return AutomationResponse(result: unwrapResult(response))

        case "design_export_image":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            var payload = targetFields(from: args)
            if let nodeIDs = args["node_ids"]?.arrayValue { payload["nodeIds"] = .array(nodeIDs) }
            if let format = args["format"]?.stringValue { payload["format"] = .string(format) }
            if let scale = args["scale"]?.doubleValue { payload["scale"] = .number(scale) }
            let response = try await manager.callRPC(command: "export", args: .object(payload))
            let resultObj = unwrapResult(response).objectValue ?? [:]
            guard let base64 = resultObj["base64"]?.stringValue else {
                throw AutomationError("Design Studio did not return image data.")
            }
            let mimeType = resultObj["mimeType"]?.stringValue ?? "image/png"
            var metadata: [String: JSONValue] = [
                "mime_type": .string(mimeType),
                "bytes": .number(Double(Data(base64Encoded: base64)?.count ?? 0))
            ]
            if let outputPath = args["output_path"]?.stringValue {
                guard outputPath.hasPrefix("/"), !outputPath.contains("\0") else {
                    throw AutomationError("output_path must be an absolute file path.")
                }
                guard let raw = Data(base64Encoded: base64) else {
                    throw AutomationError("Could not decode exported image data.")
                }
                let outURL = URL(fileURLWithPath: outputPath).standardizedFileURL
                try FileManager.default.createDirectory(
                    at: outURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try raw.write(to: outURL, options: .atomic)
                metadata["saved_to"] = .string(outURL.path)
            }
            return AutomationResponse(result: .object(metadata), imageBase64: base64)

        case "design_export_code":
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: false)
            var payload = targetFields(from: args)
            payload["style"] = .string(args["style"]?.stringValue ?? "tailwind")
            if let nodeIDs = args["node_ids"]?.arrayValue { payload["nodeIds"] = .array(nodeIDs) }
            let response = try await manager.callRPC(command: "export_jsx", args: .object(payload))
            return AutomationResponse(result: unwrapResult(response))

        case "design_file":
            guard let action = args["action"]?.stringValue else {
                throw AutomationError("Missing required argument: action.")
            }
            let autoOpen = action == "new" || action == "open"
            _ = try await manager.ensureConnectedEditor(windows: windows, autoOpen: autoOpen)
            var payload = targetFields(from: args)
            let command: String
            switch action {
            case "list":
                command = "list_documents"
            case "new":
                command = "create_document"
                if let name = args["name"]?.stringValue { payload["name"] = .string(name) }
                if let kind = args["kind"]?.stringValue { payload["kind"] = .string(kind) }
                if let path = args["file_path"]?.stringValue { payload["path"] = .string(path) }
            case "open":
                command = "open_document"
                guard let path = args["file_path"]?.stringValue else {
                    throw AutomationError("file_path is required when action is open.")
                }
                payload["path"] = .string(path)
            case "save":
                command = "save_document"
                if let path = args["file_path"]?.stringValue { payload["path"] = .string(path) }
            case "activate":
                command = "activate_document"
            case "close":
                command = "close_document"
                if let path = args["file_path"]?.stringValue { payload["path"] = .string(path) }
                if let unsaved = args["unsaved"]?.stringValue { payload["unsaved"] = .string(unsaved) }
            case "undo":
                command = "undo"
            case "redo":
                command = "redo"
            default:
                throw AutomationError("Unsupported design_file action: \(action).")
            }
            let response = try await manager.callRPC(command: command, args: .object(payload))
            return AutomationResponse(result: unwrapResult(response))

        default:
            throw AutomationError("Unknown design tool: \(tool).")
        }
    }

    private static func callTool(
        name: String,
        toolArgs: [String: JSONValue],
        targetArgs: [String: JSONValue],
        manager: OpenPencilManager
    ) async throws -> JSONValue {
        var payload = targetFields(from: targetArgs)
        payload["name"] = .string(name)
        payload["args"] = .object(toolArgs)
        return try await manager.callRPC(command: "tool", args: .object(payload))
    }

    private static func targetFields(from args: [String: JSONValue]) -> [String: JSONValue] {
        var fields: [String: JSONValue] = [:]
        if let docID = args["document_id"]?.stringValue { fields["document_id"] = .string(docID) }
        if let pageID = args["page_id"]?.stringValue { fields["page_id"] = .string(pageID) }
        return fields
    }

    private static func targetObject(from args: [String: JSONValue]) -> JSONValue {
        .object(targetFields(from: args))
    }

    private static func unwrapResult(_ response: JSONValue) -> JSONValue {
        guard let obj = response.objectValue else { return response }
        if let inner = obj["result"] {
            if let target = obj["target"], var innerObj = inner.objectValue {
                innerObj["target"] = target
                return .object(innerObj)
            }
            return inner
        }
        return response
    }

    private static func unwrapResultObject(_ response: JSONValue) -> [String: JSONValue] {
        unwrapResult(response).objectValue ?? ["result": unwrapResult(response)]
    }
}
