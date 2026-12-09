import Foundation

/// Adds Nous Browser (including live OpenPencil design control) to the MCP
/// settings of agent apps on this Mac, so setup is one click instead of editing
/// JSON or TOML. Only the "nous-browser" entry is written; everything else in
/// those files is left untouched.
enum MCPClientSetup: String, CaseIterable, Identifiable {
    case claudeCode
    case claudeDesktop
    case codex
    case antigravity
    case geminiCLI

    static let serverName = "nous-browser"
    var id: Self { self }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .codex: "Codex / ChatGPT"
        case .antigravity: "Antigravity"
        case .geminiCLI: "Gemini CLI"
        }
    }

    var symbol: String {
        switch self {
        case .claudeCode: "terminal"
        case .claudeDesktop: "sparkle"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .antigravity: "sparkles"
        case .geminiCLI: "wand.and.stars"
        }
    }

    var configURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return switch self {
        case .claudeCode: home.appendingPathComponent(".claude.json")
        case .claudeDesktop: home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        case .codex: home.appendingPathComponent(".codex/config.toml")
        case .antigravity: home.appendingPathComponent(".gemini/antigravity/mcp_config.json")
        case .geminiCLI: home.appendingPathComponent(".gemini/settings.json")
        }
    }

    /// The app or CLI has been installed or used on this Mac.
    var isAvailable: Bool {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        switch self {
        case .claudeCode:
            return fm.fileExists(atPath: configURL.path)
                || fm.fileExists(atPath: home.appendingPathComponent(".claude").path)
                || Self.cliExists("claude")
        case .claudeDesktop:
            return fm.fileExists(atPath: configURL.deletingLastPathComponent().path)
        case .codex:
            return fm.fileExists(atPath: configURL.deletingLastPathComponent().path)
                || Self.cliExists("codex")
        case .antigravity:
            return fm.fileExists(atPath: configURL.deletingLastPathComponent().path)
                || fm.fileExists(atPath: home.appendingPathComponent(".gemini/config").path)
                || Self.cliExists("agy")
        case .geminiCLI:
            return fm.fileExists(atPath: configURL.path)
                || fm.fileExists(atPath: configURL.deletingLastPathComponent().path)
                || Self.cliExists("gemini")
        }
    }

    func isConfigured(helper: String) -> Bool {
        let targetURL = Self.resolvedWriteURL(for: configURL)
        guard let text = try? String(contentsOf: targetURL, encoding: .utf8) else { return false }
        switch self {
        case .codex:
            return Self.tomlCommand(in: text) == helper
        case .claudeCode, .claudeDesktop, .antigravity, .geminiCLI:
            return Self.jsonCommand(in: text) == helper
        }
    }

    func install(helper: String) throws {
        let fileManager = FileManager.default
        let targetURL = Self.resolvedWriteURL(for: configURL)
        try fileManager.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = (try? String(contentsOf: targetURL, encoding: .utf8)) ?? ""
        let updated: String
        switch self {
        case .codex:
            updated = Self.tomlInstalling(helper: helper, into: existing)
        case .claudeCode, .claudeDesktop, .antigravity, .geminiCLI:
            updated = try Self.jsonInstalling(helper: helper, into: existing, path: targetURL.path)
        }
        guard updated != existing else { return }
        try Data(updated.utf8).write(to: targetURL, options: .atomic)
    }

    /// Preserves symlinks (such as Antigravity's `mcp_config.json -> ../config/mcp_config.json`)
    /// when performing atomic writes.
    static func resolvedWriteURL(for url: URL) -> URL {
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return url.resolvingSymlinksInPath()
        }
        return url
    }

    private static func cliExists(_ name: String) -> Bool {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "\(home)/.npm-global/bin/\(name)"
        ]
        return candidates.contains { fm.isExecutableFile(atPath: $0) }
    }

    // MARK: JSON (Claude Code, Claude Desktop, Antigravity, Gemini CLI)

    static func jsonCommand(in text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = root["mcpServers"] as? [String: Any],
              let entry = servers[Self.serverName] as? [String: Any] else { return nil }
        return entry["command"] as? String
    }

    static func jsonInstalling(helper: String, into existing: String, path: String = "") throws -> String {
        var root: [String: Any] = [:]
        if !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let data = existing.data(using: .utf8),
                  let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: path])
            }
            root = parsed
        }
        var servers = root["mcpServers"] as? [String: Any] ?? [:]
        var entry = servers[Self.serverName] as? [String: Any] ?? [:]
        entry["command"] = helper
        entry.removeValue(forKey: "args")
        servers[Self.serverName] = entry
        root["mcpServers"] = servers
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    // MARK: TOML (Codex)

    private static let header = "[mcp_servers.\(serverName)]"

    static func tomlCommand(in text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == header }) else { return nil }
        for line in lines[(start + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { break }
            guard trimmed.hasPrefix("command"), let equals = trimmed.firstIndex(of: "=") else { continue }
            return unquote(trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    static func tomlInstalling(helper: String, into text: String) -> String {
        let command = "command = \(quote(helper))"
        var lines = text.components(separatedBy: "\n")
        if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == header }) {
            var index = start + 1
            while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("[") {
                if lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("command") {
                    lines[index] = command
                    return lines.joined(separator: "\n")
                }
                index += 1
            }
            lines.insert(command, at: start + 1)
            return lines.joined(separator: "\n")
        }
        var result = text
        if !result.isEmpty, !result.hasSuffix("\n") { result += "\n" }
        if !result.isEmpty { result += "\n" }
        return result + header + "\n" + command + "\n"
    }

    private static func quote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") else {
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        }
        return String(value.dropFirst().dropLast())
            .replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }
}
