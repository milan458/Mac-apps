import AppKit
import FitCore
import FitTools
import SwiftUI

/// Settings › AI apps: connect FileCaddy's MCP server to Claude, ChatGPT/Codex, Cursor, VS Code and
/// the rest, and install the `filecaddy` command for Terminal. The same catalog powers
/// `filecaddy connect` (AIClients in FitCore).
struct AIAppsSettings: View {
    @Environment(\.openURL) private var openURL
    @State private var statuses: [String: AIClients.Status] = [:]
    @State private var present: Set<String> = []
    @State private var message: String?
    @State private var manualClient: AIClient?
    @State private var access = AgentSettings()

    private let home = FileManager.default.homeDirectoryForCurrentUser
    private let command = AgentCatalog.commandPath()

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Let AI apps use FileCaddy.").font(.title3.weight(.semibold))
                    Text("Connected apps can run every FileCaddy tool on files on this Mac: “get this video under Discord's limit”, “merge these PDFs”. FileCaddy still does the work on your Mac and never uploads anything; the AI app sees the tool results, such as file names, sizes and extracted text.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                HStack {
                    Button("Connect all apps on this Mac") { connectAll() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Refresh") { refresh() }
                }
                if let message {
                    Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("What AI apps can do") {
                Toggle("Allow AI apps to use FileCaddy", isOn: binding(\.enabled))
                Picker("Save results to", selection: binding(\.output)) {
                    Text("A folder for each day in Downloads").tag(AgentSettings.Output.downloads)
                    Text("Next to the originals").tag(AgentSettings.Output.nextToOriginal)
                }
                .disabled(!access.enabled)
                DisclosureGroup("Tools AI apps can use (\(enabledToolCount) of \(AgentCatalog.tools.count + 1))") {
                    HStack {
                        Button("Turn All On") { update { $0.disabledTools = [] } }
                        Button("Turn All Off") { update { $0.disabledTools = AgentCatalog.tools.map(\.name) + ["rename-files"] } }
                    }
                    ForEach(AgentCatalog.tools, id: \.name) { t in
                        Toggle(t.title, isOn: toolBinding(t.name))
                    }
                    Toggle("Batch Rename (renames in place, previews first)", isOn: toolBinding("rename-files"))
                }
                .disabled(!access.enabled)
                Text("Changes apply straight away, without restarting the AI app.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ForEach(AIClient.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(sorted(group)) { client in
                        row(client)
                    }
                }
            }

            Section("Command line") {
                LabeledContent("MCP server") {
                    HStack {
                        Text("\(command) mcp").font(.caption.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                        Button("Copy") { copy("\(command) mcp") }.buttonStyle(LinkButtonStyle())
                    }
                }
                Button("Install the filecaddy command for Terminal…") { installCommand() }
                Text("Adds /usr/local/bin/filecaddy, so scripts and terminal agents can run `filecaddy list --json` or `filecaddy run compress-video --fit-under discord clip.mov`.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Set-up guide for every AI app") { openURL(URL(string: "https://filecaddy.app/mcp/")!) }
                    .buttonStyle(LinkButtonStyle())
            }
        }
        .settingsForm()
        .onAppear(perform: refresh)
        .sheet(item: $manualClient) { client in ManualSetupSheet(client: client, command: command) }
    }

    // MARK: Rows

    private func sorted(_ group: AIClient.Group) -> [AIClient] {
        AIClients.all.filter { $0.group == group }.sorted { a, b in
            let pa = present.contains(a.id), pb = present.contains(b.id)
            return pa != pb ? pa : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    @ViewBuilder
    private func row(_ client: AIClient) -> some View {
        let status = statuses[client.id] ?? .notConnected
        HStack(spacing: 10) {
            Circle()
                .fill(status == .connected ? Color.green : (present.contains(client.id) ? Color.secondary : Color.clear))
                .overlay(Circle().stroke(Color.secondary.opacity(0.5)))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(client.name)
                Text(caption(client, status)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch status {
            case .connected:
                Button("Disconnect") { act(client, remove: true) }.disabled(!client.canConnectAutomatically || client.format == .continueYAML || client.format == .gooseYAML)
            case .notConnected:
                Button("Connect") { act(client, remove: false) }
            case .outdated:
                Button("Update") { act(client, remove: false) }
            case .manualOnly:
                Button("Show steps") { manualClient = client }
            case .unsupported:
                Text("Not supported").font(.caption).foregroundStyle(.secondary)
            }
        }
        .help(client.note ?? "")
    }

    private func caption(_ client: AIClient, _ status: AIClients.Status) -> String {
        let here = present.contains(client.id) ? "On this Mac" : "Not found on this Mac"
        switch status {
        case .connected: return "Connected" + (client.note.map { ". \($0)" } ?? "")
        case .outdated: return "Connected to an old FileCaddy location"
        case .manualOnly: return "\(here), set up in its own settings"
        case .unsupported:
            if case .unsupported(let why) = client.setup { return why }
            return "Not supported"
        case .notConnected: return here
        }
    }

    // MARK: Actions

    private var enabledToolCount: Int {
        (AgentCatalog.tools.map(\.name) + ["rename-files"]).filter { !access.disabledTools.contains($0) }.count
    }

    private func update(_ change: (inout AgentSettings) -> Void) {
        change(&access)
        do { try access.save(home: home) } catch { message = "Couldn't save: \(error.localizedDescription)" }
    }

    private func binding<V>(_ key: WritableKeyPath<AgentSettings, V>) -> Binding<V> {
        Binding(get: { access[keyPath: key] }, set: { v in update { $0[keyPath: key] = v } })
    }

    private func toolBinding(_ name: String) -> Binding<Bool> {
        Binding(get: { !access.disabledTools.contains(name) },
                set: { on in update { s in
                    s.disabledTools.removeAll { $0 == name }
                    if !on { s.disabledTools.append(name) }
                } })
    }

    private func refresh() {
        access = AgentSettings.load(home: home)
        statuses = Dictionary(uniqueKeysWithValues: AIClients.all.map { ($0.id, AIClients.status($0, command: command, home: home)) })
        present = Set(AIClients.all.filter { AIClients.isPresent($0, home: home) }.map(\.id))
    }

    private func act(_ client: AIClient, remove: Bool) {
        do {
            if remove {
                try AIClients.disconnect(client, home: home)
                message = "Removed FileCaddy from \(client.name)."
            } else {
                _ = try AIClients.connect(client, command: command, home: home)
                message = "Connected \(client.name)." + (client.note.map { " \($0)" } ?? "")
            }
        } catch {
            let f = ToolFailure.from(error)
            message = "\(client.name): \(f.message)"
            if f.suggestion != nil { manualClient = client }
        }
        refresh()
    }

    private func connectAll() {
        var done: [String] = []
        var failed: [String] = []
        for c in AIClients.all where c.canConnectAutomatically && present.contains(c.id) {
            if (try? AIClients.connect(c, command: command, home: home)) != nil { done.append(c.name) } else { failed.append(c.name) }
        }
        message = done.isEmpty && failed.isEmpty
            ? "No AI apps that FileCaddy can set up automatically were found. Use Show steps for the others."
            : "Connected: \(done.joined(separator: ", "))." + (failed.isEmpty ? "" : " Couldn't change: \(failed.joined(separator: ", ")); use Show steps.")
            + " Restart the apps that were open."
        refresh()
    }

    private func installCommand() {
        let link = "/usr/local/bin/filecaddy"
        let shell = "mkdir -p /usr/local/bin && ln -sf '\(command)' '\(link)'"
        var error: NSDictionary?
        let script = NSAppleScript(source: "do shell script \"\(shell)\" with administrator privileges")
        script?.executeAndReturnError(&error)
        if error == nil {
            message = "Installed. Open a new Terminal window and run: filecaddy list"
        } else {
            copy("sudo \(shell)")
            message = "Couldn't install it automatically. The command is on your clipboard: paste it into Terminal."
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Steps and a snippet for apps that are only set up in their own settings (and for files
/// FileCaddy won't rewrite, such as settings with comments).
private struct ManualSetupSheet: View {
    let client: AIClient
    let command: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect \(client.name)").font(.title3.weight(.semibold))
            Text(steps).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(AIClients.snippet(for: client, command: command))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(minHeight: 120, maxHeight: 220)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.tileRadius))
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(AIClients.snippet(for: client, command: command), forType: .string)
                }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(GlassBackdrop(dense: true))
    }

    private var steps: String {
        switch client.setup {
        case .manual(let s): return s
        case .unsupported(let s): return s
        case .file:
            let path = AIClients.configPath(client, home: FileManager.default.homeDirectoryForCurrentUser)?.path ?? ""
            return "Add this to \(path), keeping what's already there."
        }
    }
}
