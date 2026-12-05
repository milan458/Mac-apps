import Foundation

/// A stretch of text on a line with a wide gap before the next one (a table cell, or a column).
public struct PDFTextCell: Sendable, Equatable {
    public var x: Double
    public var right: Double
    public var runs: [MarkdownRun]

    public init(x: Double, right: Double, runs: [MarkdownRun]) {
        self.x = x
        self.right = right
        self.runs = runs
    }

    public var text: String { runs.map(\.text).joined() }
}

/// One line of a PDF page for PDF to Word: its cells left to right, where it sits, and its type.
public struct PDFWordLine: Sendable, Equatable {
    public var cells: [PDFTextCell]
    public var page: Int
    /// Measured down from the top of the page, in points.
    public var top: Double
    public var bottom: Double
    public var pageWidth: Double
    public var pageHeight: Double
    public var fontSize: Double
    public var bold: Bool
    public var monospace: Bool

    public init(cells: [PDFTextCell], page: Int, top: Double, bottom: Double, pageWidth: Double, pageHeight: Double,
                fontSize: Double, bold: Bool = false, monospace: Bool = false) {
        self.cells = cells
        self.page = page
        self.top = top
        self.bottom = bottom
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.fontSize = fontSize
        self.bold = bold
        self.monospace = monospace
    }

    public var x: Double { cells.first?.x ?? 0 }
    public var right: Double { cells.last?.right ?? 0 }
    public var text: String { cells.map(\.text).joined(separator: " ") }

    /// The cells as one run of text, a space between cells.
    public var runs: [MarkdownRun] {
        var out: [MarkdownRun] = []
        for (i, cell) in cells.enumerated() {
            if i > 0 { out.append(MarkdownRun(" ")) }
            out += cell.runs
        }
        return out
    }

    /// The same line as `PDFTextLayout` sees it.
    public var textLine: PDFTextLine {
        PDFTextLine(runs: runs, page: page, x: x, top: top, bottom: bottom, pageHeight: pageHeight,
                    fontSize: fontSize, bold: bold, monospace: monospace)
    }

    /// One cell on its own, as a line.
    func line(for cell: PDFTextCell) -> PDFWordLine {
        var copy = self
        copy.cells = [cell]
        return copy
    }
}

/// A picture on a PDF page, where it's drawn (points, measured down from the top of the page).
public struct PDFWordPicture: Sendable, Equatable {
    public var page: Int
    public var top: Double
    public var left: Double
    public var width: Double
    public var height: Double
    /// Index into the document's pictures.
    public var index: Int

    public init(page: Int, top: Double, left: Double, width: Double, height: Double, index: Int) {
        self.page = page
        self.top = top
        self.left = left
        self.width = width
        self.height = height
        self.index = index
    }
}

/// Rebuilds an editable document from a PDF's lines for PDF to Word. PDFs only store positioned
/// text, so the layout is read rather than copied: `PDFTextLayout`'s rules make paragraphs,
/// headings and lists (and drop running headers and page numbers); lines whose cells line up in
/// columns become tables; prose in two columns is read one column at a time; pictures go where
/// they were on the page; centred lines stay centred.
public enum PDFWordLayout {
    public struct Options: Sendable, Equatable {
        public var keepPageBreaks: Bool
        public var pictures: Bool
        public var tables: Bool

        public init(keepPageBreaks: Bool = false, pictures: Bool = true, tables: Bool = true) {
            self.keepPageBreaks = keepPageBreaks
            self.pictures = pictures
            self.tables = tables
        }
    }

    public struct Result: Sendable, Equatable {
        public var blocks: [DOCXBlock]
        public var bodySize: Double
        public var headings = 0
        public var tables = 0
        public var pictures = 0
        public var paragraphs = 0
    }

    enum Unit {
        case line(PDFWordLine)
        case table([[[MarkdownRun]]], page: Int, top: Double)
        case picture(PDFWordPicture)

        var page: Int {
            switch self {
            case .line(let l): return l.page
            case .table(_, let page, _): return page
            case .picture(let p): return p.page
            }
        }

        var top: Double {
            switch self {
            case .line(let l): return l.top
            case .table(_, _, let top): return top
            case .picture(let p): return p.top
            }
        }
    }

    /// The document's blocks. `textWidth` is the width pictures may take in the Word file.
    public static func layout(_ input: [PDFWordLine], pictures: [PDFWordPicture], textWidth: Double,
                              options: Options = Options()) -> Result {
        let nonEmpty = input.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && !$0.cells.isEmpty }
        // Running headers and page numbers, decided on the whole lines.
        let kept = PDFTextLayout.withoutRunningHeaders(nonEmpty.map(\.textLine))
        var lines: [PDFWordLine] = []
        var k = 0
        for line in nonEmpty where k < kept.count && kept[k] == line.textLine {
            lines.append(line)
            k += 1
        }
        let body = lines.isEmpty ? 12 : PDFTextLayout.bodySize(lines.map(\.textLine))

        var units = self.units(lines, body: body, tables: options.tables)
        if options.pictures {
            for picture in pictures.sorted(by: { ($0.page, $0.top) < ($1.page, $1.top) }) {
                let at = units.firstIndex { $0.page > picture.page || ($0.page == picture.page && $0.top >= picture.top) } ?? units.count
                units.insert(.picture(picture), at: at)
            }
        }
        var result = paragraphs(units, body: body, textWidth: textWidth, keepPageBreaks: options.keepPageBreaks)
        result.bodySize = body
        return result
    }

    // MARK: Tables and columns

    /// Lines, tables found among them, and two-column prose split into its columns.
    static func units(_ lines: [PDFWordLine], body: Double, tables: Bool) -> [Unit] {
        var units: [Unit] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            guard line.cells.count >= 2 else {
                units.append(.line(line))
                i += 1
                continue
            }
            var end = i
            while end + 1 < lines.count, lines[end + 1].page == line.page, lines[end + 1].cells.count >= 2,
                  lines[end + 1].top - lines[end].bottom < max(lines[end].fontSize * 2.5, 6) {
                end += 1
            }
            let run = Array(lines[i...end])
            let columns = columnStarts(run, tolerance: max(body * 1.2, 6))
            if run.count >= 2, columns.count >= 2 {
                let averageLength = Double(run.flatMap(\.cells).map { $0.text.count }.reduce(0, +)) / Double(max(1, run.flatMap(\.cells).count))
                if averageLength > 40 {
                    // Prose set in columns: read each column top to bottom.
                    for c in columns.indices {
                        for row in run {
                            for cell in row.cells where nearest(cell.x, in: columns) == c { units.append(.line(row.line(for: cell))) }
                        }
                    }
                    i = end + 1
                    continue
                }
                if tables, columns.count <= 12 {
                    let rows = run.map { row -> [[MarkdownRun]] in
                        var cells = [[MarkdownRun]](repeating: [], count: columns.count)
                        for cell in row.cells {
                            let c = nearest(cell.x, in: columns)
                            if !cells[c].isEmpty { cells[c].append(MarkdownRun(" ")) }
                            cells[c] += cell.runs
                        }
                        return cells
                    }
                    let filled = rows.filter { $0.filter { !$0.isEmpty }.count >= 2 }.count
                    if filled >= 2 {
                        units.append(.table(rows, page: line.page, top: line.top))
                        i = end + 1
                        continue
                    }
                }
            }
            // Not a table: each line as it reads.
            for row in run { units.append(.line(row)) }
            i = end + 1
        }
        return units
    }

    /// Where columns start: the cells' left edges, grouped when they're within `tolerance`.
    static func columnStarts(_ rows: [PDFWordLine], tolerance: Double) -> [Double] {
        let xs = rows.flatMap { $0.cells.map(\.x) }.sorted()
        var groups: [[Double]] = []
        for x in xs {
            if let last = groups.last?.last, x - last <= tolerance {
                groups[groups.count - 1].append(x)
            } else {
                groups.append([x])
            }
        }
        // A column needs cells on at least two rows, unless the run is only two rows long.
        let minimum = rows.count >= 3 ? 2 : 1
        return groups.filter { $0.count >= minimum }.map { $0.reduce(0, +) / Double($0.count) }
    }

    static func nearest(_ x: Double, in columns: [Double]) -> Int {
        var best = 0
        for (i, c) in columns.enumerated() where abs(c - x) < abs(columns[best] - x) { best = i }
        return best
    }

    // MARK: Paragraphs

    static func paragraphs(_ units: [Unit], body: Double, textWidth: Double, keepPageBreaks: Bool) -> Result {
        let textLines: [PDFTextLine] = units.compactMap { if case .line(let l) = $0 { return l.textLine } else { return nil } }
        let headingSizes = Array(Set(textLines.filter { $0.fontSize >= body * 1.15 && $0.text.count <= 120 }
            .map { ($0.fontSize * 2).rounded() / 2 })).sorted(by: >)
        func headingLevel(_ line: PDFTextLine) -> Int? {
            let size = (line.fontSize * 2).rounded() / 2
            guard size >= body * 1.15, line.text.count <= 120 else { return nil }
            return min((headingSizes.firstIndex(of: size) ?? 0) + 1, 6)
        }
        let listLeft = textLines.filter { PDFTextLayout.bullet(in: $0.text) != nil }.map(\.x).min() ?? 0

        var result = Result(blocks: [], bodySize: body)
        var para: [MarkdownRun] = []
        var paraLines: [PDFWordLine] = []
        var paraKind: (ordered: Bool, depth: Int)?
        var code: [String] = []
        var previous: PDFWordLine?
        var lastPage: Int?

        func flushPara() {
            guard !para.isEmpty else { paraLines = []; paraKind = nil; return }
            if let kind = paraKind {
                result.blocks.append(.listItem(ordered: kind.ordered, depth: kind.depth, para))
            } else {
                result.blocks.append(.paragraph(para, alignment(of: paraLines)))
                result.paragraphs += 1
            }
            para = []
            paraLines = []
            paraKind = nil
        }
        func flushCode() {
            guard !code.isEmpty else { return }
            result.blocks.append(.code(code.joined(separator: "\n")))
            code = []
        }

        for unit in units {
            if keepPageBreaks, let last = lastPage, unit.page > last {
                flushCode()
                flushPara()
                result.blocks.append(.pageBreak)
                previous = nil
            }
            lastPage = unit.page
            switch unit {
            case .picture(let p):
                flushCode()
                flushPara()
                var w = p.width, h = p.height
                if w > textWidth { h *= textWidth / w; w = textWidth }
                result.blocks.append(.picture(p.index, width: w, height: h))
                result.pictures += 1
                previous = nil
                continue
            case .table(let rows, _, _):
                flushCode()
                flushPara()
                result.blocks.append(.table(rows))
                result.tables += 1
                previous = nil
                continue
            case .line(let wordLine):
                let line = wordLine.textLine
                defer { previous = wordLine }
                if line.monospace {
                    flushPara()
                    code.append(line.text)
                    continue
                }
                flushCode()
                if let level = headingLevel(line) {
                    if case .heading(let l, let runs)? = result.blocks.last, para.isEmpty, l == level, let prev = previous,
                       prev.page == line.page, line.top - prev.bottom < line.fontSize * 0.8, headingLevel(prev.textLine) == level {
                        result.blocks[result.blocks.count - 1] = .heading(l, runs + [MarkdownRun(" ")] + PDFTextLayout.plain(line.runs))
                        continue
                    }
                    flushPara()
                    result.blocks.append(.heading(level, PDFTextLayout.plain(line.runs)))
                    result.headings += 1
                    continue
                }
                var runs = line.runs
                if let mark = PDFTextLayout.bullet(in: line.text) {
                    flushPara()
                    runs = PDFTextLayout.drop(mark.length, from: runs)
                    let depth = max(0, Int(((line.x - listLeft) / max(body * 1.5, 1)).rounded()))
                    paraKind = (mark.ordered, min(depth, 6))
                    para = runs
                    paraLines = [wordLine]
                    continue
                }
                if let prev = previous, !para.isEmpty,
                   PDFTextLayout.continues(prev: prev.textLine, line: line, body: body, inList: paraKind != nil) {
                    let prevText = para.map(\.text).joined()
                    if prevText.hasSuffix("-"), prevText.dropLast().last?.isLetter == true, line.text.first?.isLowercase == true {
                        para[para.count - 1].text.removeLast()
                    } else {
                        para.append(MarkdownRun(" "))
                    }
                    para += runs
                    paraLines.append(wordLine)
                } else {
                    flushPara()
                    para = runs
                    paraLines = [wordLine]
                }
            }
        }
        flushCode()
        flushPara()
        return result
    }

    /// Centred when every line sits in the middle of the page away from the left margin;
    /// right-aligned for a single line pushed to the right edge.
    static func alignment(of lines: [PDFWordLine]) -> DOCXAlignment {
        guard let first = lines.first, first.pageWidth > 0 else { return .left }
        let width = first.pageWidth
        let centred = lines.allSatisfy { l in
            abs((l.x + l.right) / 2 - width / 2) < width * 0.04 && l.x > width * 0.2
        }
        if centred { return .center }
        if lines.count == 1, first.x > width * 0.55, first.right > width * 0.75 { return .right }
        return .left
    }

    /// Runs without spaces at the start of the first or the end of the last (PDFKit often ends a
    /// line with one).
    public static func trimmed(_ runs: [MarkdownRun]) -> [MarkdownRun] {
        var r = runs.filter { !$0.text.isEmpty }
        while let first = r.first, first.text.allSatisfy({ $0.isWhitespace }) { r.removeFirst() }
        while let last = r.last, last.text.allSatisfy({ $0.isWhitespace }) { r.removeLast() }
        guard !r.isEmpty else { return [] }
        r[0].text = String(r[0].text.drop { $0.isWhitespace })
        while let c = r[r.count - 1].text.last, c.isWhitespace { r[r.count - 1].text.removeLast() }
        return r
    }

    /// PDFKit sometimes gives the cells of one row as separate lines, one after another. A line
    /// that sits at the same height as the one before it, and starts right of where that one
    /// ends, becomes another cell of it. (Text in columns comes a whole column at a time, so its
    /// lines are never next to each other at one height.)
    public static func joinSameRow(_ lines: [PDFWordLine]) -> [PDFWordLine] {
        var out: [PDFWordLine] = []
        for line in lines {
            if var last = out.last, last.page == line.page, !line.cells.isEmpty, line.x >= last.right - 1 {
                let overlap = min(last.bottom, line.bottom) - max(last.top, line.top)
                let shorter = min(last.bottom - last.top, line.bottom - line.top)
                if shorter > 0, overlap >= shorter * 0.5 {
                    last.cells += line.cells
                    last.top = min(last.top, line.top)
                    last.bottom = max(last.bottom, line.bottom)
                    last.fontSize = max(last.fontSize, line.fontSize)
                    last.bold = last.bold && line.bold
                    last.monospace = last.monospace && line.monospace
                    out[out.count - 1] = last
                    continue
                }
            }
            out.append(line)
        }
        return out
    }

    // MARK: Scanned pages

    /// Text recognised on a scanned page, one piece per recognised line, merged into rows: pieces
    /// at the same height become cells of one line, so tables in scans are found too.
    public static func rows(_ pieces: [PDFWordLine]) -> [PDFWordLine] {
        let sorted = pieces.sorted { ($0.page, $0.top, $0.x) < ($1.page, $1.top, $1.x) }
        var rows: [PDFWordLine] = []
        for piece in sorted {
            if var last = rows.last, last.page == piece.page {
                let overlap = min(last.bottom, piece.bottom) - max(last.top, piece.top)
                let shorter = min(last.bottom - last.top, piece.bottom - piece.top)
                if shorter > 0, overlap >= shorter * 0.5 {
                    last.cells = (last.cells + piece.cells).sorted { $0.x < $1.x }
                    last.top = min(last.top, piece.top)
                    last.bottom = max(last.bottom, piece.bottom)
                    last.fontSize = max(last.fontSize, piece.fontSize)
                    rows[rows.count - 1] = last
                    continue
                }
            }
            rows.append(piece)
        }
        return rows
    }

    /// Splits a line of characters into cells where the gap between two characters is wider than
    /// `gap` points. `characters` are each character's text and left and right edges, in order.
    public static func cells(_ characters: [(text: String, left: Double, right: Double)], gap: Double) -> [PDFTextCell] {
        var cells: [PDFTextCell] = []
        var text = ""
        var left = 0.0, right = 0.0
        var lastRight: Double?
        for c in characters {
            let blank = c.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if blank {
                if !text.isEmpty { text += " " }
                continue
            }
            if let lastRight, c.left - lastRight > gap, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                cells.append(PDFTextCell(x: left, right: right, runs: [MarkdownRun(text.trimmingCharacters(in: .whitespaces))]))
                text = ""
            }
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                left = c.left
                right = c.right
                text = ""
            }
            text += c.text
            right = max(right, c.right)
            lastRight = c.right
        }
        let rest = text.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { cells.append(PDFTextCell(x: left, right: right, runs: [MarkdownRun(rest)])) }
        return cells
    }
}
