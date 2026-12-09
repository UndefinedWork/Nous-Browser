import Foundation
import Testing
@testable import NousBrowser

@Suite("One-click MCP client setup")
struct MCPClientSetupTests {
    private let helper = "/Applications/Nous Browser.app/Contents/MacOS/NousBrowserMCP"

    @Test func allMajorAgentsAreSupported() {
        let clients = MCPClientSetup.allCases
        #expect(clients.contains(.claudeCode))
        #expect(clients.contains(.claudeDesktop))
        #expect(clients.contains(.codex))
        #expect(clients.contains(.antigravity))
        #expect(clients.contains(.geminiCLI))
    }

    @Test func codexEntryIsAppendedOnceAndKeepsOtherSettings() {
        let original = "model = \"gpt\"\n\n[mcp_servers.other]\ncommand = \"/bin/other\"\n"
        let installed = MCPClientSetup.tomlInstalling(helper: helper, into: original)
        #expect(installed.hasPrefix(original))
        #expect(MCPClientSetup.tomlCommand(in: installed) == helper)
        #expect(MCPClientSetup.tomlInstalling(helper: helper, into: installed) == installed)
        #expect(installed.components(separatedBy: "[mcp_servers.nous-browser]").count == 2)
    }

    @Test func codexEntryWithAnOldPathIsUpdatedInPlace() {
        let original = "[mcp_servers.nous-browser]\ncommand = \"/old/NousBrowserMCP\"\nstartup_timeout_sec = 20\n\n[memories]\nuse = true\n"
        let installed = MCPClientSetup.tomlInstalling(helper: helper, into: original)
        #expect(MCPClientSetup.tomlCommand(in: installed) == helper)
        #expect(installed.contains("startup_timeout_sec = 20"))
        #expect(installed.contains("[memories]\nuse = true"))
    }

    @Test func emptyConfigGetsJustTheEntry() {
        let installed = MCPClientSetup.tomlInstalling(helper: helper, into: "")
        #expect(installed == "[mcp_servers.nous-browser]\ncommand = \"\(helper)\"\n")
    }

    @Test func jsonClientsPreserveExistingSettingsAndOtherServers() throws {
        let original = """
        {
          "theme": "dark",
          "mcpServers": {
            "other": {
              "command": "/usr/local/bin/other"
            }
          }
        }
        """
        let updated = try MCPClientSetup.jsonInstalling(helper: helper, into: original)
        #expect(MCPClientSetup.jsonCommand(in: updated) == helper)
        let data = try #require(updated.data(using: .utf8))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["theme"] as? String == "dark")
        let servers = try #require(root["mcpServers"] as? [String: Any])
        let other = try #require(servers["other"] as? [String: Any])
        #expect(other["command"] as? String == "/usr/local/bin/other")

        // Installing again is idempotent.
        let second = try MCPClientSetup.jsonInstalling(helper: helper, into: updated)
        #expect(second == updated)
    }

    @Test func symlinkConfigPathResolvesToTargetFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nous-mcp-symlink-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let target = dir.appendingPathComponent("real_mcp_config.json")
        let link = dir.appendingPathComponent("mcp_config.json")
        try Data("{}".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let resolved = MCPClientSetup.resolvedWriteURL(for: link)
        #expect(resolved.standardizedFileURL == target.resolvingSymlinksInPath().standardizedFileURL)
    }
}
