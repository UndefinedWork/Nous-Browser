import AppKit
import SwiftUI

struct BrowserAutomationSettingsView: View {
    @Bindable var service: BrowserAutomationService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false
    @State private var showsConfiguration = false
    @State private var copyResetTask: Task<Void, Never>?
    @State private var copiedCommand = false
    @State private var setupError: String?
    @State private var refresh = 0

    var body: some View {
        let openPencil = OpenPencilManager.shared
        SettingsForm {
            SettingsRow("Access") {
                Toggle(L10n.string("Allow AI agents to use Nous Browser"), isOn: Binding(
                    get: { service.isEnabled }, set: { service.setEnabled($0) }
                ))
                .toggleStyle(.checkbox)
                SettingsNote("Connect Claude, Codex, Antigravity, Gemini, or other trusted MCP agents on this Mac to control webpages and Design Studio canvases.")
                SettingsNote("Agents can read and interact with your open webpages and Design Studio canvases. Turn this off at any time to stop access.")
            }
            SettingsRow("Status") {
                VStack(alignment: .leading, spacing: 4) {
                    Label(statusTitle, systemImage: statusSymbol)
                        .foregroundStyle(service.statusMessage != nil ? Color.red : Color.primary)
                        .symbolRenderingMode(.hierarchical)
                        .accessibilityIdentifier("automationStatus")
                    HStack(spacing: 8) {
                        Label(
                            L10n.string(openPencil.isEditorConnected ? "Design canvas connected" : "Design Studio ready on demand"),
                            systemImage: openPencil.isEditorConnected ? "square.on.circle.fill" : "square.on.circle"
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .symbolRenderingMode(.hierarchical)
                    }
                }
            }
            SettingsGap()
            SettingsRow("Connect") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(MCPClientSetup.allCases.enumerated()), id: \.element.id) { index, client in
                        if index > 0 { Divider() }
                        clientRow(client)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .frame(width: 380)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                }
                if let setupError {
                    Text(setupError).font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true).frame(width: 380, alignment: .leading)
                }
                SettingsNote("Add Nous Browser once to Claude, Codex, Antigravity, or Gemini. When an agent needs the browser or Design Studio, Nous opens by itself. Restart the agent app after adding.")
                HStack(spacing: 12) {
                    Button {
                        withAnimation(reduceMotion ? nil : BrowserMotion.spring) { showsConfiguration.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .rotationEffect(.degrees(showsConfiguration ? 90 : 0))
                                .frame(width: 10)
                            Text(L10n.string("Other Apps"))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityValue(L10n.string(showsConfiguration ? "Expanded" : "Collapsed"))

                    Button(L10n.string(copiedCommand ? "Copied" : "Copy Claude CLI Command")) {
                        copy(service.claudeCodeCommand)
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                    .help(service.claudeCodeCommand)
                }
                if showsConfiguration {
                    Text(service.connectionConfig)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(width: 360, alignment: .leading)
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                        }
                    Button(action: copyConfiguration) {
                        Label(L10n.string(copied ? "Configuration Copied" : "Copy Connection Configuration"),
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
            }
            SettingsRow("Recent Activity") {
                Text(service.lastActivity ?? L10n.string("No agent activity yet."))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: 380, alignment: .leading)
            }
        }
        .animation(reduceMotion ? nil : BrowserMotion.spring, value: copied)
        .onDisappear { copyResetTask?.cancel() }
    }

    private func clientRow(_ client: MCPClientSetup) -> some View {
        let added = refresh >= 0 && client.isConfigured(helper: service.helperPath)
        return HStack(spacing: 10) {
            clientIcon(client.symbol)
            Text(verbatim: client.title)
            Spacer(minLength: 12)
            if added {
                Label(L10n.string("Added"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .symbolRenderingMode(.hierarchical)
            } else {
                Button(L10n.string("Add")) {
                    do {
                        try client.install(helper: service.helperPath)
                        setupError = nil
                    } catch {
                        setupError = L10n.format("%@ settings could not be updated: %@", client.title, error.localizedDescription)
                    }
                    refresh += 1
                }
                .disabled(!client.isAvailable)
                .help(client.isAvailable ? client.configURL.path : L10n.string("Not installed on this Mac."))
            }
        }
        .padding(.vertical, 7)
    }

    private func clientIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 18)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedCommand = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copiedCommand = false
        }
    }

    private var statusTitle: String {
        if !service.isEnabled { return L10n.string("Access is off") }
        if service.statusMessage != nil { return L10n.string("Could not start. Turn access off and try again.") }
        return L10n.string(service.isRunning ? "Ready for local agents" : "Starting…")
    }

    private var statusSymbol: String {
        if !service.isEnabled { return "pause.circle" }
        if service.statusMessage != nil { return "exclamationmark.circle" }
        return service.isRunning ? "checkmark.circle" : "ellipsis.circle"
    }

    private func copyConfiguration() {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(service.connectionConfig, forType: .string) else { return }
        copyResetTask?.cancel()
        copied = true
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
