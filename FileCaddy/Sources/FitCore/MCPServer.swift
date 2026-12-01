import Foundation

// A Model Context Protocol server over stdio (newline-delimited JSON-RPC 2.0), so AI apps such as
// Claude, Cursor, VS Code or Codex can run FileCaddy's tools on files on this Mac.
// https://modelcontextprotocol.io/specification
//
// The protocol lives here (plain Foundation, tested on Linux); `filecaddy mcp` wires it to the
// real tools and to stdin/stdout.

public struct MCPTool: Sendable, Equatable {
    public var name: String
    public var title: String
    public var description: String
    public var inputSchema: JSONValue
    public var outputSchema: JSONValue?
    public var annotations: JSONValue?

    public init(name: String, title: String, description: String, inputSchema: JSONValue,
                outputSchema: JSONValue? = nil, annotations: JSONValue? = nil) {
        self.name = name
        self.title = title
        self.description = description
        self.inputSchema = inputSchema
        self.outputSchema = outputSchema
        self.annotations = annotations
    }

    var json: JSONValue {
        var o: [String: JSONValue] = [
            "name": .string(name), "title": .string(title), "description": .string(description), "inputSchema": inputSchema,
        ]
        if let outputSchema { o["outputSchema"] = outputSchema }
        if let annotations { o["annotations"] = annotations }
        return .object(o)
    }
}

public struct MCPToolResult: Sendable, Equatable {
    /// Shown to the model. For structured results, the same JSON as text (older clients read only this).
    public var text: String
    public var structured: JSONValue?
    public var isError: Bool

    public init(text: String, structured: JSONValue? = nil, isError: Bool = false) {
        self.text = text
        self.structured = structured
        self.isError = isError
    }

    public static func failure(_ message: String) -> MCPToolResult { MCPToolResult(text: message, isError: true) }

    public static func success(_ value: JSONValue) -> MCPToolResult { MCPToolResult(text: value.string(), structured: value) }
}

/// What the server serves. Tool calls may run concurrently and can be cancelled.
public protocol MCPToolHost: Sendable {
    func listTools() -> [MCPTool]
    /// `progress` takes a fraction 0…1 and an optional message.
    func callTool(name: String, arguments: [String: JSONValue],
                  progress: @escaping @Sendable (Double, String?) async -> Void) async -> MCPToolResult
    /// Names `callTool` answers, including tools hidden from the list (e.g. switched off), so a
    /// stale client gets a helpful message rather than "unknown tool".
    func recognizes(_ name: String) -> Bool
}

extension MCPToolHost {
    public func recognizes(_ name: String) -> Bool { listTools().contains { $0.name == name } }
}

public actor MCPServer {
    /// Newest first. The server answers with the client's version when it supports it.
    public static let supportedProtocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    public struct Info: Sendable {
        public var name: String
        public var title: String
        public var version: String
        public var instructions: String
        public init(name: String, title: String, version: String, instructions: String) {
            self.name = name
            self.title = title
            self.version = version
            self.instructions = instructions
        }
    }

    private let info: Info
    private let host: MCPToolHost
    private let send: @Sendable (String) -> Void
    private var running: [String: Task<Void, Never>] = [:]
    private var cancelled: Set<String> = []
    private var lastProgress: [String: Double] = [:]

    /// `send` gets one JSON message per call, without a trailing newline.
    public init(info: Info, host: MCPToolHost, send: @escaping @Sendable (String) -> Void) {
        self.info = info
        self.host = host
        self.send = send
    }

    /// Handles one line from the client. Tool calls start in the background and answer when done.
    public func receive(_ line: String) async {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let message = try? JSONValue(data: Data(trimmed.utf8)) else {
            reply(error: -32700, "Parse error: not valid JSON.", id: .null)
            return
        }
        if case .array(let batch) = message {
            for m in batch { await handle(m) }
        } else {
            await handle(message)
        }
    }

    /// Waits for every tool call in flight (used at end of input and in tests).
    public func drain() async {
        while let (_, task) = running.first {
            await task.value
        }
    }

    // MARK: Dispatch

    private func handle(_ message: JSONValue) async {
        guard case .object(let m) = message else {
            reply(error: -32600, "Invalid request.", id: .null)
            return
        }
        let id = m["id"]
        guard let method = m["method"]?.stringValue else {
            // A response to something we sent; this server sends no requests.
            if id == nil { reply(error: -32600, "Invalid request: no method.", id: .null) }
            return
        }
        let params = m["params"]?.objectValue ?? [:]

        // Notifications (no id) never get a reply.
        guard let id, id != .null else {
            if method == "notifications/cancelled", let requestID = params["requestId"] {
                cancel(requestID)
            }
            return
        }

        switch method {
        case "initialize":
            let asked = params["protocolVersion"]?.stringValue ?? ""
            let version = Self.supportedProtocolVersions.contains(asked) ? asked : Self.supportedProtocolVersions[0]
            reply(result: [
                "protocolVersion": .string(version),
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": .string(info.name), "title": .string(info.title), "version": .string(info.version)],
                "instructions": .string(info.instructions),
            ], id: id)
        case "ping":
            reply(result: [:], id: id)
        case "tools/list":
            reply(result: ["tools": .array(host.listTools().map(\.json))], id: id)
        case "tools/call":
            guard let name = params["name"]?.stringValue else {
                reply(error: -32602, "Invalid params: tools/call needs a tool name.", id: id)
                return
            }
            guard host.recognizes(name) else {
                reply(error: -32602, "Unknown tool: \(name).", id: id)
                return
            }
            let arguments = params["arguments"]?.objectValue ?? [:]
            let token = params["_meta"]?["progressToken"]
            startCall(id: id, name: name, arguments: arguments, progressToken: token)
        case "resources/list":
            reply(result: ["resources": []], id: id)
        case "resources/templates/list":
            reply(result: ["resourceTemplates": []], id: id)
        case "prompts/list":
            reply(result: ["prompts": []], id: id)
        case "logging/setLevel":
            reply(result: [:], id: id)
        default:
            reply(error: -32601, "Method not found: \(method).", id: id)
        }
    }

    private func startCall(id: JSONValue, name: String, arguments: [String: JSONValue], progressToken: JSONValue?) {
        let key = id.string()
        let host = self.host
        // The server lives as long as the process, so holding it strongly here is fine.
        let task = Task {
            let result = await host.callTool(name: name, arguments: arguments) { fraction, message in
                guard let progressToken else { return }
                await self.progress(token: progressToken, key: key, fraction: fraction, message: message)
            }
            self.finish(id: id, key: key, result: result)
        }
        running[key] = task
    }

    private func finish(id: JSONValue, key: String, result: MCPToolResult) {
        running[key] = nil
        lastProgress[key] = nil
        // A cancelled request gets no response (spec: the client has stopped waiting).
        if cancelled.remove(key) != nil { return }
        var r: [String: JSONValue] = [
            "content": [["type": "text", "text": .string(result.text)]],
            "isError": .bool(result.isError),
        ]
        if let s = result.structured, !result.isError { r["structuredContent"] = s }
        reply(result: .object(r), id: id)
    }

    private func cancel(_ requestID: JSONValue) {
        let key = requestID.string()
        guard let task = running[key] else { return }
        cancelled.insert(key)
        task.cancel()
    }

    private func progress(token: JSONValue, key: String, fraction: Double, message: String?) {
        let f = min(max(fraction, 0), 1)
        // At most one update per percent, plus the final one.
        if let last = lastProgress[key], f - last < 0.01, f < 1 { return }
        lastProgress[key] = f
        var p: [String: JSONValue] = ["progressToken": token, "progress": .double((f * 1000).rounded() / 1000), "total": 1]
        if let message { p["message"] = .string(message) }
        write(["jsonrpc": "2.0", "method": "notifications/progress", "params": .object(p)])
    }

    // MARK: Output

    private func reply(result: JSONValue, id: JSONValue) {
        write(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func reply(error code: Int, _ message: String, id: JSONValue) {
        write(["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]])
    }

    private func write(_ value: JSONValue) {
        send(value.string())
    }
}
