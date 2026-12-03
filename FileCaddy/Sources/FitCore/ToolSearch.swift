import Foundation

/// A sidebar/search entry that opens a tool with a preset ("HEIC to JPG" → Convert Images, JPG).
public struct ToolShortcut: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let toolID: String
    public let presetName: String
    public let keywords: [String]

    public init(id: String, name: String, toolID: String, presetName: String, keywords: [String] = []) {
        self.id = id
        self.name = name
        self.toolID = toolID
        self.presetName = presetName
        self.keywords = keywords
    }
}

public enum ToolSearch {
    /// Tools that can take every dropped file, best first. Mixed drops (images + PDFs)
    /// only suggest tools that accept all of the kinds present.
    public static func suggestions(for urls: [URL], among tools: [ToolDescriptor]) -> [ToolDescriptor] {
        let kinds = Set(urls.map(FileKind.of))
        guard !kinds.isEmpty, !kinds.contains(.other) || kinds.count > 1 else { return [] }
        let relevant = kinds.subtracting([.other])
        return tools
            .filter { relevant.isSubset(of: $0.accepts) }
            .sorted { ($0.pickerRank, $0.name) < ($1.pickerRank, $1.name) }
    }

    /// Fuzzy score of `query` against a tool's name and keywords; nil when it doesn't match.
    /// Prefix and word-start matches beat scattered letters ("cv" → Compress Video).
    public static func score(_ query: String, name: String, keywords: [String] = []) -> Int? {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return 0 }
        let n = name.lowercased()
        if n == q { return 1000 }
        if n.hasPrefix(q) { return 900 - n.count }
        let words = n.split(separator: " ").map(String.init)
        if words.contains(where: { $0.hasPrefix(q) }) { return 800 - n.count }
        if keywords.contains(where: { $0.lowercased() == q }) { return 750 }
        if keywords.contains(where: { $0.lowercased().hasPrefix(q) }) { return 700 }
        // One letter is in nearly every name, so it only counts at the start of a word.
        if q.count == 1 { return nil }
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(q) { return 650 }
        if n.contains(q) { return 600 - n.count }
        if keywords.contains(where: { $0.lowercased().contains(q) }) { return 500 }
        // Letters in order, anywhere.
        var idx = n.startIndex
        var gaps = 0
        for ch in q where ch != " " {
            guard let found = n[idx...].firstIndex(of: ch) else { return nil }
            gaps += n.distance(from: idx, to: found)
            idx = n.index(after: found)
        }
        return max(1, 300 - gaps * 10 - n.count)
    }

    public static func search(_ query: String, tools: [ToolDescriptor]) -> [ToolDescriptor] {
        tools.compactMap { t in score(query, name: t.name, keywords: t.keywords).map { (t, $0) } }
            .sorted { ($1.1, $0.0.name) < ($0.1, $1.0.name) }
            .map(\.0)
    }
}
