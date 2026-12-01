import Foundation

// Connecting FileCaddy's MCP server to AI apps. Each app keeps its MCP servers in its own file and
// format; this writes FileCaddy's entry into it without touching anything else, keeps a backup,
// and falls back to copy-paste steps where an app can only be set up in its own settings.
//
// Paths and formats checked against each vendor's documentation on 1 December 2026
// (docs/AI.md lists the sources). Paths are relative to the home folder.

public struct AIClient: Sendable, Identifiable, Hashable {
    public enum Group: String, Sendable, CaseIterable {
        case chat = "Chat apps"
        case editor = "Code editors"
        case terminal = "Terminal agents"
    }

    /// How FileCaddy's entry is written.
    public enum Format: String, Sendable {
        /// `{"mcpServers": {"filecaddy": {"command", "args"}}}`
        case mcpServers
        /// Same, with `"type": "stdio"` (Cursor, Cherry Studio).
        case mcpServersTyped
        /// GitHub Copilot (VS Code, Copilot CLI, Copilot app): type plus the required `"tools": ["*"]`.
        case copilot
        /// Cline: plus `"disabled": false, "autoApprove": []`.
        case cline
        /// Zed: `context_servers`.
        case zed
        /// opencode and Kilo Code: `"mcp"` with a command array.
        case opencode
        /// Amp: the literal key `"amp.mcpServers"`.
        case amp
        /// OpenAI Codex (CLI, IDE extension, ChatGPT desktop's Codex): `[mcp_servers.filecaddy]` in TOML.
        case codexTOML
        /// Continue: a YAML list under `mcpServers:`.
        case continueYAML
        /// Goose: `extensions:` in YAML.
        case gooseYAML
        /// Pasted into the app's own settings as a bare server object (Msty).
        case bareObject
    }

    public enum Setup: Sendable, Hashable {
        /// FileCaddy edits this file (first existing path wins, else the first path).
        case file([String])
        /// Only through the app's own settings: show these steps and a snippet to paste.
        case manual(String)
        /// The app can't run local MCP servers.
        case unsupported(String)
    }

    public let id: String
    public let name: String
    public let group: Group
    public let format: Format
    public let setup: Setup
    /// Files or folders (relative to home, or absolute) that show the app is on this Mac.
    public let detect: [String]
    public let note: String?

    public init(_ id: String, _ name: String, _ group: Group, _ format: Format, _ setup: Setup,
                detect: [String], note: String? = nil) {
        self.id = id
        self.name = name
        self.group = group
        self.format = format
        self.setup = setup
        self.detect = detect
        self.note = note
    }

    public var canConnectAutomatically: Bool { if case .file = setup { return true }; return false }
}

public enum AIClients {
    public static let all: [AIClient] = [
        // Chat apps
        AIClient("claude-desktop", "Claude", .chat, .mcpServers,
                 .file(["Library/Application Support/Claude/claude_desktop_config.json"]),
                 detect: ["/Applications/Claude.app", "Applications/Claude.app", "Library/Application Support/Claude"],
                 note: "Quit Claude completely and open it again."),
        AIClient("chatgpt-codex", "ChatGPT desktop and Codex", .chat, .codexTOML, .file([".codex/config.toml"]),
                 detect: [".codex", "/Applications/ChatGPT.app", "/Applications/Codex.app"],
                 note: "Used by Codex in ChatGPT desktop, the Codex app, CLI and IDE extension. Ordinary ChatGPT chats can't use local tools."),
        AIClient("lm-studio", "LM Studio", .chat, .mcpServers, .file([".lmstudio/mcp.json"]),
                 detect: [".lmstudio", "/Applications/LM Studio.app"]),
        AIClient("boltai", "BoltAI", .chat, .mcpServers, .file([".boltai/mcp.json"]),
                 detect: [".boltai", "/Applications/BoltAI.app"]),
        AIClient("jan", "Jan", .chat, .mcpServers,
                 .manual("In Jan: Settings › MCP Servers › + › STDIO. Command: the FileCaddy path below, argument: mcp."),
                 detect: ["/Applications/Jan.app"]),
        AIClient("msty", "Msty Studio", .chat, .bareObject,
                 .manual("In Msty Studio: Toolbox › Add New Tool › JSON, and paste this."),
                 detect: ["/Applications/Msty Studio.app"]),
        AIClient("cherry-studio", "Cherry Studio", .chat, .mcpServersTyped,
                 .manual("In Cherry Studio: Settings › MCP › Add › Import from JSON, and paste this."),
                 detect: ["/Applications/Cherry Studio.app"]),
        AIClient("raycast", "Raycast", .chat, .mcpServers,
                 .manual("In Raycast, run “Install MCP Server”. Name: FileCaddy. Command: the FileCaddy path below. Arguments: mcp."),
                 detect: ["/Applications/Raycast.app"]),
        AIClient("perplexity", "Perplexity", .chat, .mcpServers,
                 .unsupported("Perplexity's Mac app can't run local MCP servers yet."),
                 detect: ["/Applications/Perplexity.app"]),

        // Code editors
        AIClient("cursor", "Cursor", .editor, .mcpServersTyped, .file([".cursor/mcp.json"]),
                 detect: [".cursor", "/Applications/Cursor.app"], note: "Cursor picks it up in Settings › MCP; restart Cursor if it doesn't."),
        AIClient("vscode-copilot", "VS Code and GitHub Copilot", .editor, .copilot, .file([".copilot/mcp-config.json"]),
                 detect: [".copilot", "/Applications/Visual Studio Code.app"],
                 note: "Shared by VS Code's Copilot, the Copilot CLI and the Copilot app. In VS Code, start it from the MCP Servers view."),
        AIClient("windsurf", "Windsurf (Devin Desktop)", .editor, .mcpServers,
                 .file([".config/devin/mcp_config.json", ".codeium/windsurf/mcp_config.json"]),
                 detect: [".config/devin", ".codeium/windsurf", "/Applications/Windsurf.app"],
                 note: "Press Refresh in the MCP panel."),
        AIClient("zed", "Zed", .editor, .zed, .file([".config/zed/settings.json"]),
                 detect: [".config/zed", "/Applications/Zed.app"]),
        AIClient("antigravity", "Google Antigravity", .editor, .mcpServers, .file([".gemini/config/mcp_config.json"]),
                 detect: ["/Applications/Antigravity.app", ".gemini/config"]),
        AIClient("kiro", "Kiro", .editor, .mcpServers, .file([".kiro/settings/mcp.json"]),
                 detect: [".kiro", "/Applications/Kiro.app"], note: "Also used by Kiro CLI, which replaced Amazon Q Developer CLI."),
        AIClient("junie", "JetBrains Junie", .editor, .mcpServers, .file([".junie/mcp/mcp.json"]), detect: [".junie"]),
        AIClient("jetbrains-ai", "JetBrains AI Assistant", .editor, .mcpServers,
                 .manual("In your JetBrains IDE: Settings › Tools › AI Assistant › Model Context Protocol (MCP) › Add › As JSON, and paste this."),
                 detect: ["Library/Application Support/JetBrains"]),
        AIClient("cline", "Cline", .editor, .cline,
                 .file([".cline/data/settings/cline_mcp_settings.json",
                        "Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/settings/cline_mcp_settings.json"]),
                 detect: [".cline", "Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev"]),
        AIClient("kilo-code", "Kilo Code", .editor, .opencode, .file([".config/kilo/kilo.json"]), detect: [".config/kilo"]),
        AIClient("continue", "Continue", .editor, .continueYAML, .file([".continue/config.yaml"]), detect: [".continue"]),
        AIClient("augment", "Augment", .editor, .mcpServers, .file([".augment/settings.json"]), detect: [".augment"]),
        AIClient("trae", "Trae", .editor, .mcpServers,
                 .manual("In Trae: Settings › MCP › Add › Create Manually (Raw Config), and paste this."),
                 detect: ["/Applications/Trae.app"]),

        // Terminal agents
        AIClient("claude-code", "Claude Code", .terminal, .mcpServers, .file([".claude.json"]),
                 detect: [".claude", ".claude.json"], note: "Start a new Claude Code session, or run /mcp."),
        AIClient("gemini-cli", "Gemini CLI", .terminal, .mcpServers, .file([".gemini/settings.json"]),
                 detect: [".gemini"], note: "Run /mcp reload in an open session."),
        AIClient("qwen-code", "Qwen Code", .terminal, .mcpServers, .file([".qwen/settings.json"]), detect: [".qwen"]),
        AIClient("opencode", "opencode", .terminal, .opencode, .file([".config/opencode/opencode.json"]), detect: [".config/opencode"]),
        AIClient("amp", "Amp", .terminal, .amp, .file([".config/amp/settings.json"]), detect: [".config/amp"]),
        AIClient("goose", "Goose", .terminal, .gooseYAML, .file([".config/goose/config.yaml"]),
                 detect: [".config/goose", "/Applications/Goose.app"], note: "Restart open Goose sessions."),
        AIClient("warp", "Warp", .terminal, .mcpServers, .file([".warp/.mcp.json"]), detect: [".warp", "/Applications/Warp.app"]),
    ]

    public static func client(id: String) -> AIClient? { all.first { $0.id == id.lowercased() } }

    public static let serverName = "filecaddy"

    // MARK: Entries and snippets

    /// FileCaddy's server entry in a client's format (JSON formats only).
    public static func entry(_ format: AIClient.Format, command: String) -> JSONValue {
        let cmd = JSONValue.string(command)
        switch format {
        case .mcpServers, .bareObject: return ["command": cmd, "args": ["mcp"]]
        case .mcpServersTyped: return ["type": "stdio", "command": cmd, "args": ["mcp"]]
        case .copilot: return ["type": "stdio", "command": cmd, "args": ["mcp"], "tools": ["*"]]
        case .cline: return ["command": cmd, "args": ["mcp"], "disabled": false, "autoApprove": []]
        case .zed: return ["command": cmd, "args": ["mcp"], "env": [:]]
        case .opencode: return ["type": "local", "command": [cmd, "mcp"], "enabled": true]
        case .amp: return ["command": cmd, "args": ["mcp"]]
        case .codexTOML, .continueYAML, .gooseYAML: return ["command": cmd, "args": ["mcp"]]
        }
    }

    /// The key under which servers live, for JSON formats.
    static func containerKey(_ format: AIClient.Format) -> String {
        switch format {
        case .zed: return "context_servers"
        case .opencode: return "mcp"
        case .amp: return "amp.mcpServers"
        default: return "mcpServers"
        }
    }

    /// What a person would paste or add by hand.
    public static func snippet(for client: AIClient, command: String) -> String {
        switch client.format {
        case .bareObject:
            return entry(.bareObject, command: command).string(pretty: true)
        case .codexTOML:
            return codexBlock(command: command)
        case .continueYAML:
            return "mcpServers:\n" + continueItem(command: command, indent: "  ")
        case .gooseYAML:
            return "extensions:\n" + gooseItem(command: command, indent: "  ")
        default:
            let wrapped: JSONValue = .object([containerKey(client.format): .object([serverName: entry(client.format, command: command)])])
            return wrapped.string(pretty: true)
        }
    }

    // MARK: Status and connecting

    public enum Status: Equatable, Sendable {
        case connected
        case notConnected
        /// Set up with an older or different FileCaddy path (e.g. the app moved).
        case outdated
        case manualOnly
        case unsupported
    }

    public enum ConnectResult: Equatable, Sendable {
        case added(path: String, backup: String?)
        case alreadyConnected(path: String)
    }

    public static func configPath(_ client: AIClient, home: URL) -> URL? {
        guard case .file(let paths) = client.setup else { return nil }
        let urls = paths.map { home.appendingPathComponent($0) }
        return urls.first { FileManager.default.fileExists(atPath: $0.path) } ?? urls.first
    }

    public static func isPresent(_ client: AIClient, home: URL) -> Bool {
        client.detect.contains { p in
            FileManager.default.fileExists(atPath: p.hasPrefix("/") ? p : home.appendingPathComponent(p).path)
        }
    }

    public static func status(_ client: AIClient, command: String, home: URL) -> Status {
        switch client.setup {
        case .manual: return .manualOnly
        case .unsupported: return .unsupported
        case .file: break
        }
        guard let url = configPath(client, home: home),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return .notConnected }
        switch client.format {
        case .codexTOML:
            guard text.contains("[mcp_servers.\(serverName)]") else { return .notConnected }
            return text.contains(tomlString(command)) ? .connected : .outdated
        case .continueYAML, .gooseYAML:
            guard yamlHasServer(text, format: client.format) else { return .notConnected }
            return text.contains(command) ? .connected : .outdated
        default:
            guard let root = try? JSONValue(data: Data(text.utf8)),
                  let existing = root[containerKey(client.format)]?[serverName] else {
                // Can't parse (comments in a JSONC file): fall back to a text check.
                return text.contains("\"\(serverName)\"") ? (text.contains(command) ? .connected : .outdated) : .notConnected
            }
            return existing == entry(client.format, command: command) || existing.string().contains(command) ? .connected : .outdated
        }
    }

    /// Adds or updates FileCaddy's entry. Keeps everything else in the file, and saves a copy of
    /// the original next to it (`<name>.filecaddy-backup`) before changing it.
    public static func connect(_ client: AIClient, command: String, home: URL) throws -> ConnectResult {
        guard let url = configPath(client, home: home) else {
            throw ToolFailure("\(client.name) is set up in its own settings.", suggestion: snippet(for: client, command: command))
        }
        let fm = FileManager.default
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if status(client, command: command, home: home) == .connected { return .alreadyConnected(path: url.path) }

        let updated: String
        switch client.format {
        case .codexTOML:
            updated = upsertTOML(existing, command: command)
        case .continueYAML:
            updated = try upsertContinue(existing, command: command)
        case .gooseYAML:
            updated = try upsertGoose(existing, command: command)
        default:
            updated = try upsertJSON(existing, format: client.format, command: command, clientName: client.name)
        }

        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var backup: String?
        if !existing.isEmpty {
            let b = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".filecaddy-backup")
            try? fm.removeItem(at: b)
            try fm.copyItem(at: url, to: b)
            backup = b.path
        }
        try Data(updated.utf8).write(to: url, options: .atomic)
        return .added(path: url.path, backup: backup)
    }

    /// Removes FileCaddy's entry (JSON and TOML formats; YAML clients are edited by hand).
    public static func disconnect(_ client: AIClient, home: URL) throws {
        guard let url = configPath(client, home: home), let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let updated: String
        switch client.format {
        case .codexTOML:
            updated = removeTOMLBlock(text)
        case .continueYAML, .gooseYAML:
            throw ToolFailure("Remove the filecaddy entry from \(url.path) by hand.")
        default:
            guard var root = try? JSONValue(data: Data(text.utf8)).objectValue else {
                throw ToolFailure("\(url.lastPathComponent) has comments, so FileCaddy won't rewrite it.", suggestion: "Remove the “filecaddy” entry by hand.")
            }
            let key = containerKey(client.format)
            var servers = root[key]?.objectValue ?? [:]
            servers[serverName] = nil
            root[key] = .object(servers)
            updated = JSONValue.object(root).string(pretty: true) + "\n"
        }
        try Data(updated.utf8).write(to: url, options: .atomic)
    }

    // MARK: Editing each format

    static func upsertJSON(_ text: String, format: AIClient.Format, command: String, clientName: String) throws -> String {
        var root: [String: JSONValue] = [:]
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = try? JSONValue(data: Data(text.utf8)), let o = parsed.objectValue else {
                throw ToolFailure("\(clientName)'s settings file has comments or isn't plain JSON, so FileCaddy won't rewrite it.",
                                  suggestion: "Add this to it by hand:\n" + JSONValue.object([containerKey(format): .object([serverName: entry(format, command: command)])]).string(pretty: true))
            }
            root = o
        }
        if format == .opencode, root.isEmpty { root["$schema"] = "https://opencode.ai/config.json" }
        let key = containerKey(format)
        var servers = root[key]?.objectValue ?? [:]
        servers[serverName] = entry(format, command: command)
        root[key] = .object(servers)
        return JSONValue.object(root).string(pretty: true) + "\n"
    }

    static func tomlString(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func codexBlock(command: String) -> String {
        "[mcp_servers.\(serverName)]\ncommand = \(tomlString(command))\nargs = [\"mcp\"]\n"
    }

    static func removeTOMLBlock(_ text: String) -> String {
        var out: [Substring] = []
        var skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") { skipping = (t == "[mcp_servers.\(serverName)]" || t.hasPrefix("[mcp_servers.\(serverName).")) }
            if !skipping { out.append(line) }
        }
        return out.joined(separator: "\n")
    }

    static func upsertTOML(_ text: String, command: String) -> String {
        var base = removeTOMLBlock(text)
        while base.hasSuffix("\n\n") { base.removeLast() }
        if !base.isEmpty && !base.hasSuffix("\n") { base += "\n" }
        return base + (base.isEmpty ? "" : "\n") + codexBlock(command: command)
    }

    static func yamlHasServer(_ text: String, format: AIClient.Format) -> Bool {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        switch format {
        case .continueYAML: return lines.contains("- name: \(serverName)") || lines.contains("name: \(serverName)")
        default: return lines.contains("\(serverName):")
        }
    }

    static func continueItem(command: String, indent: String) -> String {
        "\(indent)- name: \(serverName)\n\(indent)  type: stdio\n\(indent)  command: \"\(command)\"\n\(indent)  args:\n\(indent)    - mcp\n"
    }

    static func gooseItem(command: String, indent: String) -> String {
        let i = indent, j = indent + "  "
        return "\(i)\(serverName):\n\(j)type: stdio\n\(j)name: \(serverName)\n\(j)enabled: true\n\(j)cmd: \"\(command)\"\n\(j)args: [\"mcp\"]\n\(j)env_keys: []\n\(j)envs: {}\n\(j)timeout: 300\n"
    }

    /// Inserts a block under a top-level YAML key, matching the indentation already used there.
    static func insertUnderYAMLKey(_ text: String, key: String, block: (String) -> String, creating header: String) throws -> String {
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        if let i = lines.firstIndex(where: { $0.hasPrefix("\(key):") }) {
            let rest = lines[i].dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            guard rest.isEmpty else {
                throw ToolFailure("The “\(key)” section is written on one line, so FileCaddy won't edit it.", suggestion: "Add the FileCaddy entry by hand.")
            }
            let next = lines[(i + 1)...].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            let indent = next.map { String($0.prefix { $0 == " " }) }.flatMap { $0.isEmpty ? nil : $0 } ?? "  "
            let insert = block(indent).split(separator: "\n", omittingEmptySubsequences: false).map(String.init).dropLast()
            lines.insert(contentsOf: insert, at: i + 1)
            return lines.joined(separator: "\n")
        }
        var base = text
        if !base.isEmpty && !base.hasSuffix("\n") { base += "\n" }
        return base + (base.isEmpty ? header : "") + "\(key):\n" + block("  ")
    }

    static func upsertContinue(_ text: String, command: String) throws -> String {
        if yamlHasServer(text, format: .continueYAML) {
            throw ToolFailure("Continue already has a server named filecaddy with a different path.", suggestion: "Update its command to: \(command)")
        }
        return try insertUnderYAMLKey(text, key: "mcpServers", block: { continueItem(command: command, indent: $0) },
                                      creating: "name: Local Config\nversion: 1.0.0\nschema: v1\n")
    }

    static func upsertGoose(_ text: String, command: String) throws -> String {
        if yamlHasServer(text, format: .gooseYAML) {
            throw ToolFailure("Goose already has an extension named filecaddy with a different path.", suggestion: "Update its cmd to: \(command)")
        }
        return try insertUnderYAMLKey(text, key: "extensions", block: { gooseItem(command: command, indent: $0) }, creating: "")
    }
}
