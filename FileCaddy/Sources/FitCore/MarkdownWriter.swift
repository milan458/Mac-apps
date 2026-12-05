import Foundation

/// A stretch of text with one style, as read from a Word file, RTF or PDF.
public struct MarkdownRun: Sendable, Equatable {
    public var text: String
    public var bold = false
    public var italic = false
    public var code = false
    public var strike = false
    public var link: String?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, code: Bool = false, strike: Bool = false, link: String? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.code = code
        self.strike = strike
        self.link = link
    }

    func sameStyle(as other: MarkdownRun) -> Bool {
        bold == other.bold && italic == other.italic && code == other.code && strike == other.strike && link == other.link
    }
}

/// A block of a document, ready to be written as Markdown.
public enum MarkdownBlock: Sendable, Equatable {
    case heading(Int, [MarkdownRun])
    case paragraph([MarkdownRun])
    /// depth 0 is the outer list; `number` is set for numbered items.
    case listItem(ordered: Bool, depth: Int, number: Int?, [MarkdownRun])
    case quote([MarkdownRun])
    case code(String, language: String?)
    /// Rows of cells; the first row is the header.
    case table([[[MarkdownRun]]])
    case image(alt: String, source: String)
    case rule
}

/// Writes blocks as CommonMark-style Markdown (GitHub tables, `~~` for strike-through).
public enum MarkdownWriter {
    public static func markdown(_ blocks: [MarkdownBlock]) -> String {
        var parts: [String] = []
        var inList = false
        var topOrdered = false
        var listNumbers: [Int: Int] = [:]
        for block in blocks {
            var text: String
            if case .listItem(let ordered, let depth, let number, let runs) = block {
                let body = HTMLMarkdown.singleLine(inline(runs))
                guard !body.isEmpty else { continue }
                // Items join the list above unless the outer list changes between bullets and numbers.
                let joins = inList && (depth > 0 || ordered == topOrdered)
                if !joins { listNumbers = [:] }
                if depth == 0 { topOrdered = ordered }
                for key in listNumbers.keys where key > depth { listNumbers[key] = nil }
                let indent = String(repeating: "    ", count: max(0, min(depth, 8)))
                let marker: String
                if ordered {
                    let n = number ?? ((listNumbers[depth] ?? 0) + 1)
                    listNumbers[depth] = n
                    marker = "\(n)."
                } else {
                    marker = "-"
                }
                text = indent + marker + " " + body
                if joins, !parts.isEmpty { parts[parts.count - 1] += "\n" + text } else { parts.append(text) }
                inList = true
                continue
            }
            switch block {
            case .heading(let level, let runs):
                let body = HTMLMarkdown.singleLine(inline(runs))
                guard !body.isEmpty else { continue }
                text = String(repeating: "#", count: min(max(level, 1), 6)) + " " + body
            case .paragraph(let runs):
                let body = inline(runs)
                guard !body.isEmpty else { continue }
                text = HTMLMarkdown.escapeLineStart(body)
            case .quote(let runs):
                let body = inline(runs)
                guard !body.isEmpty else { continue }
                text = body.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
            case .code(let code, let language):
                let trimmed = code.trimmingCharacters(in: .newlines)
                guard !trimmed.isEmpty else { continue }
                let fence = String(repeating: "`", count: max(3, HTMLMarkdown.longestRun(of: "`", in: trimmed) + 1))
                text = fence + (language ?? "") + "\n" + trimmed + "\n" + fence
            case .table(let rows):
                guard let t = table(rows) else { continue }
                text = t
            case .image(let alt, let source):
                text = "![\(HTMLMarkdown.escape(alt))](\(source.contains(" ") ? "<\(source)>" : source))"
            case .rule:
                text = "---"
            case .listItem:
                continue
            }
            parts.append(text)
            inList = false
        }
        let out = parts.joined(separator: "\n\n")
        return out.isEmpty ? "" : out + "\n"
    }

    /// Runs as inline Markdown: neighbours with the same style are joined first, and spaces at the
    /// edges move outside the markers (`** bold**` isn't bold in Markdown).
    public static func inline(_ runs: [MarkdownRun]) -> String {
        var merged: [MarkdownRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = merged.last, last.sameStyle(as: run) {
                merged[merged.count - 1].text += run.text
            } else {
                merged.append(run)
            }
        }
        var out = ""
        for run in merged {
            let text = run.text.replacingOccurrences(of: "\u{00A0}", with: " ")
            let core = text.trimmingCharacters(in: .whitespaces)
            if core.isEmpty {
                if text.contains("\n") { out = out.trimmingTrailingSpaces() + "  \n" } else if !out.hasSuffix(" ") && !out.hasSuffix("\n") { out += " " }
                continue
            }
            let lead = String(text.prefix { $0 == " " || $0 == "\t" })
            let trail = String(text.reversed().prefix { $0 == " " || $0 == "\t" })
            var body: String
            if run.code {
                let ticks = String(repeating: "`", count: HTMLMarkdown.longestRun(of: "`", in: core) + 1)
                let pad = core.hasPrefix("`") || core.hasSuffix("`") ? " " : ""
                body = ticks + pad + core + pad + ticks
            } else {
                body = HTMLMarkdown.escape(core).replacingOccurrences(of: "\n", with: "  \n")
                if run.bold && run.italic { body = "***" + body + "***" } else if run.bold { body = "**" + body + "**" } else if run.italic { body = "*" + body + "*" }
                if run.strike { body = "~~" + body + "~~" }
            }
            if let link = run.link, !link.isEmpty {
                body = "[" + body + "](" + (link.contains(" ") ? "<\(link)>" : link) + ")"
            }
            if !lead.isEmpty, !out.isEmpty, !out.hasSuffix(" "), !out.hasSuffix("\n") { out += " " }
            out += body
            if !trail.isEmpty { out += " " }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func table(_ rows: [[[MarkdownRun]]]) -> String? {
        let cells = rows.map { row in
            row.map { HTMLMarkdown.singleLine(inline($0)).replacingOccurrences(of: "|", with: "\\|") }
        }.filter { !$0.allSatisfy(\.isEmpty) }
        let width = cells.map(\.count).max() ?? 0
        guard width > 0, !cells.isEmpty else { return nil }
        let padded = cells.map { $0 + Array(repeating: "", count: width - $0.count) }
        var lines = ["| " + padded[0].joined(separator: " | ") + " |",
                     "|" + Array(repeating: " --- |", count: width).joined()]
        for row in padded.dropFirst() { lines.append("| " + row.joined(separator: " | ") + " |") }
        return lines.joined(separator: "\n")
    }
}

private extension String {
    func trimmingTrailingSpaces() -> String {
        var s = self
        while s.hasSuffix(" ") { s.removeLast() }
        return s
    }
}
