import Foundation

/// What AI apps may do, set in FileCaddy › Settings › AI apps and read by `filecaddy mcp` on every
/// request, so a change applies straight away without restarting the AI app.
/// Stored at ~/Library/Application Support/FileCaddy/agents.json.
public struct AgentSettings: Codable, Equatable, Sendable {
    public enum Output: String, Codable, Sendable, CaseIterable {
        /// A folder per day in Downloads (Downloads/FileCaddy/2026-12-01), unless the AI app names one.
        case downloads
        /// Next to each original, like the app.
        case nextToOriginal
    }

    /// "Allow AI apps to use FileCaddy". Off: only the status tool answers, and it says why.
    public var enabled = true
    /// Tool names (as in `filecaddy list`) that AI apps can't use.
    public var disabledTools: [String] = []
    public var output: Output = .downloads

    public init(enabled: Bool = true, disabledTools: [String] = [], output: Output = .downloads) {
        self.enabled = enabled
        self.disabledTools = disabledTools
        self.output = output
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        disabledTools = try c.decodeIfPresent([String].self, forKey: .disabledTools) ?? []
        output = (try? c.decodeIfPresent(Output.self, forKey: .output)) ?? .downloads
    }

    public func allows(_ toolName: String) -> Bool { enabled && !disabledTools.contains(toolName) }

    public static func url(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/FileCaddy/agents.json")
    }

    /// Missing or unreadable file: the defaults (AI access on, every tool, results in Downloads).
    public static func load(home: URL) -> AgentSettings {
        guard let data = try? Data(contentsOf: url(home: home)),
              let s = try? JSONDecoder().decode(AgentSettings.self, from: data) else { return AgentSettings() }
        return s
    }

    public func save(home: URL) throws {
        let u = Self.url(home: home)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(self).write(to: u, options: .atomic)
    }

    /// Where results go when the AI app doesn't name a folder; nil = next to each original.
    public func resultsFolder(home: URL, now: Date = Date()) -> URL? {
        guard output == .downloads else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return home.appendingPathComponent("Downloads/FileCaddy/\(f.string(from: now))", isDirectory: true)
    }
}

/// Lets at most `limit` tool runs work at once, so a batch from an AI app never makes the Mac sluggish.
public actor RunGate {
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    public init(limit: Int) { self.limit = max(1, limit) }

    public func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    public func release() {
        if waiting.isEmpty {
            running = max(0, running - 1)
        } else {
            waiting.removeFirst().resume()
        }
    }
}
