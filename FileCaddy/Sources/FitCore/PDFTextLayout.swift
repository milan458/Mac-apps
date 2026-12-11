import Foundation

/// One line of text on a PDF page, as PDFKit reads it.
public struct PDFTextLine: Sendable, Equatable {
    public var runs: [MarkdownRun]
    /// 0-based page index.
    public var page: Int
    /// Left edge, and top and bottom measured down from the top of the page, in points.
    public var x: Double
    public var top: Double
    public var bottom: Double
    public var pageHeight: Double
    public var fontSize: Double
    public var bold: Bool
    public var monospace: Bool

    public init(runs: [MarkdownRun], page: Int, x: Double, top: Double, bottom: Double, pageHeight: Double,
                fontSize: Double, bold: Bool = false, monospace: Bool = false) {
        self.runs = runs
        self.page = page
        self.x = x
        self.top = top
        self.bottom = bottom
        self.pageHeight = pageHeight
        self.fontSize = fontSize
        self.bold = bold
        self.monospace = monospace
    }

    public var text: String { runs.map(\.text).joined() }
}

/// Rebuilds paragraphs, headings and lists from a PDF's lines of text. PDFs only store positioned
/// lines, so this reads the layout: bigger type is a heading, a wider gap starts a paragraph,
/// a bullet starts a list item, and running headers, footers and page numbers are dropped.
public enum PDFTextLayout {
    public static func blocks(_ input: [PDFTextLine]) -> [MarkdownBlock] {
        let lines = withoutRunningHeaders(input.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty })
        guard !lines.isEmpty else { return [] }
        let body = bodySize(lines)
        let headingSizes = Array(Set(lines.filter { $0.fontSize >= body * 1.15 && $0.text.count <= 120 }
            .map { ($0.fontSize * 2).rounded() / 2 })).sorted(by: >)
        func headingLevel(_ line: PDFTextLine) -> Int? {
            let size = (line.fontSize * 2).rounded() / 2
            guard size >= body * 1.15, line.text.count <= 120 else { return nil }
            return min((headingSizes.firstIndex(of: size) ?? 0) + 1, 6)
        }

        var blocks: [MarkdownBlock] = []
        var para: [MarkdownRun] = []
        var paraKind: (list: Bool, ordered: Bool, depth: Int)?
        var code: [String] = []
        var previous: PDFTextLine?
        let listLeft = lines.filter { bullet(in: $0.text) != nil }.map(\.x).min() ?? 0

        func flushPara() {
            guard !para.isEmpty else { return }
            if let kind = paraKind, kind.list {
                blocks.append(.listItem(ordered: kind.ordered, depth: kind.depth, number: nil, para))
            } else {
                blocks.append(.paragraph(para))
            }
            para = []
            paraKind = nil
        }
        func flushCode() {
            guard !code.isEmpty else { return }
            blocks.append(.code(code.joined(separator: "\n"), language: nil))
            code = []
        }

        for line in lines {
            defer { previous = line }
            if line.monospace {
                flushPara()
                code.append(line.text)
                continue
            }
            flushCode()
            if let level = headingLevel(line) {
                // A heading that wraps onto a second line continues the last heading.
                if case .heading(let l, let runs)? = blocks.last, para.isEmpty, l == level, let prev = previous,
                   prev.page == line.page, line.top - prev.bottom < line.fontSize * 0.8, headingLevel(prev) == level {
                    blocks[blocks.count - 1] = .heading(l, runs + [MarkdownRun(" ")] + plain(line.runs))
                    continue
                }
                flushPara()
                blocks.append(.heading(level, plain(line.runs)))
                continue
            }
            var runs = line.runs
            if let mark = bullet(in: line.text) {
                flushPara()
                runs = drop(mark.length, from: runs)
                let depth = max(0, Int(((line.x - listLeft) / max(body * 1.5, 1)).rounded()))
                paraKind = (true, mark.ordered, min(depth, 6))
                para = runs
                continue
            }
            if let prev = previous, !para.isEmpty, continues(prev: prev, line: line, body: body, inList: paraKind?.list == true) {
                let prevText = para.map(\.text).joined()
                if prevText.hasSuffix("-"), prevText.dropLast().last?.isLetter == true, line.text.first?.isLowercase == true {
                    // A word broken across lines.
                    para[para.count - 1].text.removeLast()
                } else {
                    para.append(MarkdownRun(" "))
                }
                para += runs
            } else {
                flushPara()
                para = runs
            }
        }
        flushCode()
        flushPara()
        return blocks
    }

    /// Whether `line` carries on the paragraph `prev` is in.
    static func continues(prev: PDFTextLine, line: PDFTextLine, body: Double, inList: Bool) -> Bool {
        let size = max(line.fontSize, 1)
        if abs(line.fontSize - prev.fontSize) > size * 0.15 { return false }
        if line.page != prev.page {
            let end = prev.text.trimmingCharacters(in: .whitespaces).last
            return !(end.map { ".!?:”\"".contains($0) } ?? true)
        }
        let gap = line.top - prev.bottom
        if gap > size * 0.75 || gap < -size * 2 { return false }
        // A first-line indent starts a new paragraph (but list items wrap with an indent).
        if !inList && line.x > prev.x + size * 1.2 { return false }
        return true
    }

    /// The most common text size, weighted by how much text uses it.
    static func bodySize(_ lines: [PDFTextLine]) -> Double {
        var weight: [Double: Int] = [:]
        for l in lines { weight[(l.fontSize * 2).rounded() / 2, default: 0] += l.text.count }
        return weight.max { $0.value < $1.value }?.key ?? 12
    }

    /// Leaves out lines repeated at the top or bottom of most pages, and page numbers there.
    static func withoutRunningHeaders(_ lines: [PDFTextLine]) -> [PDFTextLine] {
        let pages = Set(lines.map(\.page)).count
        func inMargin(_ l: PDFTextLine) -> Bool { l.top < l.pageHeight * 0.09 || l.bottom > l.pageHeight * 0.91 }
        func key(_ l: PDFTextLine) -> String {
            String(l.text.lowercased().filter { !$0.isNumber && !$0.isWhitespace })
        }
        var counts: [String: Set<Int>] = [:]
        if pages >= 3 {
            for l in lines where inMargin(l) { counts[key(l), default: []].insert(l.page) }
        }
        return lines.filter { l in
            guard inMargin(l) else { return true }
            let t = l.text.trimmingCharacters(in: .whitespaces).lowercased()
            if isPageNumber(t) { return false }
            if pages >= 3, let seen = counts[key(l)], Double(seen.count) >= Double(pages) * 0.5, !key(l).isEmpty || seen.count > 1 { return false }
            return true
        }
    }

    static func isPageNumber(_ t: String) -> Bool {
        if !t.isEmpty, t.count <= 4, t.allSatisfy(\.isNumber) { return true }
        let words = t.split(separator: " ")
        if words.first == "page", words.count >= 2, words[1].allSatisfy(\.isNumber) { return true }
        if words.count == 3, words[1] == "of", words[0].allSatisfy(\.isNumber), words[2].allSatisfy(\.isNumber) { return true }
        if t.hasPrefix("- "), t.hasSuffix(" -"), t.dropFirst(2).dropLast(2).allSatisfy(\.isNumber) { return true }
        return false
    }

    /// A list marker at the start of a line: its length and whether it's numbered.
    static func bullet(in text: String) -> (length: Int, ordered: Bool)? {
        let t = Substring(text)
        let lead = t.prefix { $0 == " " }.count
        let s = t.dropFirst(lead)
        guard let first = s.first else { return nil }
        if "•◦▪▫●○■□–—·*-‣⁃".contains(first) {
            let after = s.dropFirst()
            if after.first == " " || after.first == "\t" {
                return (lead + 1 + after.prefix { $0 == " " || $0 == "\t" }.count, false)
            }
            return nil
        }
        let digits = s.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let rest = s.dropFirst(digits.count)
            if let d = rest.first, d == "." || d == ")", rest.dropFirst().first == " " {
                return (lead + digits.count + 1 + rest.dropFirst().prefix { $0 == " " }.count, true)
            }
        }
        return nil
    }

    static func drop(_ count: Int, from runs: [MarkdownRun]) -> [MarkdownRun] {
        var left = count
        var out: [MarkdownRun] = []
        for var r in runs {
            if left > 0 {
                let n = min(left, r.text.count)
                r.text = String(r.text.dropFirst(n))
                left -= n
            }
            if !r.text.isEmpty { out.append(r) }
        }
        return out
    }

    static func plain(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        runs.map { var r = $0; r.bold = false; return r }
    }
}
