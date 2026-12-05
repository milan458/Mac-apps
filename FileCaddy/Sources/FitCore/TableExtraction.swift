import Foundation

/// A word on a PDF page (or a scanned page read by OCR) with its box in points, measured from
/// the top left of the page.
public struct PDFWord: Sendable, Equatable {
    public var text: String
    public var x: Double
    public var top: Double
    public var width: Double
    public var height: Double

    public init(_ text: String, x: Double, top: Double, width: Double, height: Double) {
        self.text = text
        self.x = x
        self.top = top
        self.width = width
        self.height = height
    }

    public var right: Double { x + width }
    public var bottom: Double { top + height }
    public var midY: Double { top + height / 2 }
}

/// A drawn line on a page (a table's border or the line between two cells), measured from the
/// top left of the page. Vertical: `position` is its x and it runs from `start` to `end` down the
/// page. Horizontal: `position` is its y and it runs from `start` to `end` across.
public struct PDFRuling: Sendable, Equatable {
    public var vertical: Bool
    public var position: Double
    public var start: Double
    public var end: Double

    public init(vertical: Bool, position: Double, start: Double, end: Double) {
        self.vertical = vertical
        self.position = position
        self.start = min(start, end)
        self.end = max(start, end)
    }
}

/// Finds tables among a page's words: words become lines (by height), lines become cells (by the
/// gaps between words, or the drawn lines between cells), and runs of lines with two or more
/// cells that line up become a table with columns. PDFs store only positioned text, so this reads
/// the layout the way a person would.
public enum TableExtraction {
    /// A table found on a page: its rows of cells, and where it is.
    public struct Table: Sendable, Equatable {
        public var rows: [[String]]
        public var page: Int
        public var top: Double
        public var bottom: Double

        public init(rows: [[String]], page: Int = 0, top: Double = 0, bottom: Double = 0) {
            self.rows = rows
            self.page = page
            self.top = top
            self.bottom = bottom
        }

        public var columnCount: Int { rows.map(\.count).max() ?? 0 }
    }

    /// Words next to each other with no wide gap: one cell's text on one line.
    public struct Segment: Sendable, Equatable {
        public var text: String
        public var x0: Double
        public var x1: Double
        public var hasNumber: Bool { text.contains { $0.isNumber } }
    }

    /// One line of text across the page.
    public struct Line: Sendable, Equatable {
        public var words: [PDFWord]
        public var top: Double
        public var bottom: Double
        public var segments: [Segment] = []
        public var height: Double { bottom - top }
    }

    // MARK: Words into lines and cells

    /// Groups words into lines, top to bottom, each line's words left to right. A word joins a line
    /// when most of its height overlaps the line's.
    public static func lines(_ words: [PDFWord], rulings: [PDFRuling] = []) -> [Line] {
        let sorted = words.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && $0.height > 0 }
            .sorted { $0.midY != $1.midY ? $0.midY < $1.midY : $0.x < $1.x }
        var lines: [Line] = []
        for word in sorted {
            var placed = false
            for k in lines.indices.suffix(2).reversed() {
                let line = lines[k]
                let overlap = min(line.bottom, word.bottom) - max(line.top, word.top)
                guard overlap >= min(line.height, word.height) * 0.5 else { continue }
                lines[k].words.append(word)
                // Keep the line's band from growing with tall letters or superscripts.
                if word.height <= line.height * 1.5 {
                    lines[k].top = min(line.top, word.top)
                    lines[k].bottom = max(line.bottom, word.bottom)
                }
                placed = true
                break
            }
            if placed { continue }
            lines.append(Line(words: [word], top: word.top, bottom: word.bottom))
        }
        let verticals = rulings.filter(\.vertical)
        for k in lines.indices {
            lines[k].words.sort { $0.x < $1.x }
            lines[k].segments = segments(lines[k].words, height: lines[k].height, verticals: verticals,
                                         top: lines[k].top, bottom: lines[k].bottom)
        }
        return lines
    }

    /// Splits a line's words into cells: where the gap between two words is wider than about half
    /// the line's height (a few spaces), or a drawn line runs between them.
    static func segments(_ words: [PDFWord], height: Double, verticals: [PDFRuling], top: Double, bottom: Double) -> [Segment] {
        var out: [Segment] = []
        let wordHeight = median(words.map(\.height)) ?? height
        let gapLimit = max(wordHeight * 0.55, 2.5)
        for word in words {
            if var last = out.last {
                let gap = word.x - last.x1
                let ruled = verticals.contains { r in
                    r.position > last.x1 - 0.5 && r.position < word.x + 0.5 && r.start <= bottom - 1 && r.end >= top + 1
                }
                if gap <= gapLimit && !ruled {
                    last.text += (gap > wordHeight * 0.08 ? " " : "") + word.text
                    last.x1 = max(last.x1, word.right)
                    out[out.count - 1] = last
                    continue
                }
            }
            out.append(Segment(text: word.text, x0: word.x, x1: word.right))
        }
        return out
    }

    // MARK: Tables

    /// Every table on a page. A table is two or more lines in a row with two or more cells each
    /// (a line or two of one cell may sit between them, such as a cell's text wrapping), whose
    /// cells line up into at least two columns.
    public static func tables(_ words: [PDFWord], rulings: [PDFRuling] = [], page: Int = 0) -> [Table] {
        let all = lines(words, rulings: rulings)
        guard all.count >= 2 else { return [] }
        let lineHeight = median(all.map(\.height)) ?? 10
        var tables: [Table] = []
        var k = 0
        while k < all.count {
            guard all[k].segments.count >= 2 else { k += 1; continue }
            var region = [all[k]]
            var j = k + 1
            var pending: [Line] = []
            while j < all.count {
                let line = all[j]
                let previous = pending.last ?? region.last!
                if line.top - previous.bottom > lineHeight * 2.2 { break }
                if line.segments.count >= 2 {
                    region += pending + [line]
                    pending = []
                } else {
                    // One-cell lines can belong to the table (a wrapped cell), but not more than two in a row.
                    pending.append(line)
                    if pending.count > 2 { j += 1; break }
                }
                j += 1
            }
            // In a ruled table, one-cell lines above its bottom border are still inside it.
            if !pending.isEmpty, region.count >= 2 {
                let segs = region.flatMap(\.segments)
                let left = segs.map(\.x0).min() ?? 0, right = segs.map(\.x1).max() ?? 0
                if let border = rulings.filter({ !$0.vertical && $0.start <= left + 2 && $0.end >= right - 2
                    && $0.position >= region.last!.bottom && $0.position <= pending.last!.bottom + lineHeight }).map(\.position).max() {
                    while let line = pending.first, line.bottom <= border + 1 {
                        region.append(line)
                        pending.removeFirst()
                    }
                }
            }
            if region.count >= 2, let table = table(from: region, rulings: rulings, page: page) {
                tables.append(table)
                k = j - pending.count
            } else {
                k += 1
            }
        }
        return tables
    }

    /// The whole page laid out in columns, one row per line: for pages that are one big table, or
    /// to keep the text around a table too.
    public static func pageGrid(_ words: [PDFWord], rulings: [PDFRuling] = []) -> [[String]] {
        let all = lines(words, rulings: rulings)
        guard !all.isEmpty else { return [] }
        let cols = columns(for: all, rulings: rulings)
        return all.map { cells(of: $0, columns: cols) }
    }

    static func table(from region: [Line], rulings: [PDFRuling], page: Int) -> Table? {
        let cols = columns(for: region, rulings: rulings)
        guard cols.count >= 2 else { return nil }
        var rows: [[String]] = []
        var rowLines: [Line] = []
        let top = region.first!.top, bottom = region.last!.bottom
        // Drawn lines across the table split it into rows: lines between two of them are one row.
        let left = region.flatMap(\.segments).map(\.x0).min() ?? 0
        let right = region.flatMap(\.segments).map(\.x1).max() ?? 0
        let across = rulings.filter { !$0.vertical && $0.start <= left + (right - left) * 0.25 && $0.end >= right - (right - left) * 0.25 }
            .map(\.position).filter { $0 > top - 4 && $0 < bottom + 6 }.sorted()
        let ruledRows = across.count >= 2
        func band(_ line: Line) -> Int { across.filter { $0 <= line.top + line.height * 0.5 }.count }

        for line in region {
            let cells = cells(of: line, columns: cols)
            if let last = rowLines.last, !rows.isEmpty {
                let merge: Bool
                if ruledRows {
                    merge = band(last) == band(line)
                } else {
                    merge = isContinuation(cells, previous: rows[rows.count - 1], gap: line.top - last.bottom, height: line.height)
                }
                if merge {
                    for c in cells.indices where !cells[c].isEmpty {
                        rows[rows.count - 1][c] += rows[rows.count - 1][c].isEmpty ? cells[c] : " " + cells[c]
                    }
                    rowLines.append(line)
                    continue
                }
            }
            rows.append(cells)
            rowLines.append(line)
        }
        // Columns no row uses (a stray gap in one line) are dropped.
        let used = (0..<cols.count).filter { c in rows.contains { !$0[c].isEmpty } }
        rows = rows.map { row in used.map { row[$0] } }
        guard used.count >= 2 else { return nil }
        // Most rows must use two or more cells, or this is text in columns rather than a table.
        let multi = rows.filter { $0.filter { !$0.isEmpty }.count >= 2 }.count
        guard multi >= 2, Double(multi) >= Double(rows.count) * 0.5 else { return nil }
        return Table(rows: rows, page: page, top: top, bottom: bottom)
    }

    /// A line that only carries on the cells of the row above (a cell's text wrapping onto a
    /// second line): its first cell is empty, it has fewer cells than the row above, every cell it
    /// has continues one there, none of them is a number, and it sits close under it.
    static func isContinuation(_ cells: [String], previous: [String], gap: Double, height: Double) -> Bool {
        guard cells.first?.isEmpty == true, previous.first?.isEmpty == false else { return false }
        let filled = cells.indices.filter { !cells[$0].isEmpty }
        guard !filled.isEmpty, filled.count < previous.filter({ !$0.isEmpty }).count else { return false }
        guard filled.allSatisfy({ !previous[$0].isEmpty && !cells[$0].contains(where: \.isNumber) }) else { return false }
        return gap < height * 0.45
    }

    /// Column bands, left to right. Drawn vertical lines that run the height of the lines set the
    /// columns when there are any; otherwise the cells of the lines with the most cells do, merged
    /// where they overlap.
    static func columns(for lines: [Line], rulings: [PDFRuling]) -> [(Double, Double)] {
        guard let top = lines.first?.top, let bottom = lines.last?.bottom else { return [] }
        let segs = lines.flatMap(\.segments)
        guard let left = segs.map(\.x0).min(), let right = segs.map(\.x1).max() else { return [] }
        let span = bottom - top
        var xs: [Double] = []
        for r in rulings where r.vertical && r.start <= top + span * 0.3 && r.end >= bottom - span * 0.3 {
            if !xs.contains(where: { abs($0 - r.position) < 2 }) { xs.append(r.position) }
        }
        xs.sort()
        if xs.count >= 2 {
            var bands: [(Double, Double)] = []
            var edges = xs
            if left < edges[0] - 1 { edges.insert(left - 1, at: 0) }
            if right > edges[edges.count - 1] + 1 { edges.append(right + 1) }
            for i in 0..<(edges.count - 1) {
                let band = (edges[i], edges[i + 1])
                if segs.contains(where: { $0.x0 < band.1 && $0.x1 > band.0 }) { bands.append(band) }
            }
            if bands.count >= 2 { return bands }
        }
        let multi = lines.filter { $0.segments.count >= 2 }
        guard !multi.isEmpty else { return [(left, right)] }
        var counts: [Int: Int] = [:]
        for l in multi { counts[l.segments.count, default: 0] += 1 }
        let mode = counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }!.key
        let anchors = multi.filter { $0.segments.count >= mode }
        let intervals = anchors.flatMap(\.segments).map { ($0.x0, $0.x1) }.sorted { $0.0 < $1.0 }
        var bands: [(Double, Double)] = []
        for iv in intervals {
            if let last = bands.last, iv.0 < last.1 - 0.5 {
                bands[bands.count - 1].1 = max(last.1, iv.1)
            } else {
                bands.append(iv)
            }
        }
        return bands
    }

    /// A line's text placed in columns: each cell goes to the column it overlaps most, or the
    /// nearest one; two cells in one column are joined with a space.
    static func cells(of line: Line, columns: [(Double, Double)]) -> [String] {
        var out = [String](repeating: "", count: columns.count)
        guard !columns.isEmpty else { return out }
        for seg in line.segments {
            // Text starting inside a column belongs there, even when it runs on past it.
            if let c = columns.firstIndex(where: { seg.x0 >= $0.0 - 0.5 && seg.x0 <= $0.1 }) {
                out[c] += out[c].isEmpty ? seg.text : " " + seg.text
                continue
            }
            var best = 0
            var bestScore = -Double.infinity
            for (c, band) in columns.enumerated() {
                let overlap = min(band.1, seg.x1) - max(band.0, seg.x0)
                let score = overlap > 0 ? overlap : -min(abs(seg.x0 - band.1), abs(band.0 - seg.x1), abs((seg.x0 + seg.x1) / 2 - (band.0 + band.1) / 2))
                if score > bestScore { bestScore = score; best = c }
            }
            out[best] += out[best].isEmpty ? seg.text : " " + seg.text
        }
        return out
    }

    // MARK: Putting tables together

    /// Tables from many pages as one sheet, as a bank statement continues from page to page: a
    /// header row that repeats the first table's is left out, and rows are padded to the widest.
    public static func combine(_ tables: [Table]) -> [[String]] {
        var rows: [[String]] = []
        var header: [String]?
        for table in tables {
            var body = table.rows
            if let h = header, let first = body.first, normalized(first) == normalized(h) {
                body.removeFirst()
            }
            if header == nil { header = table.rows.first }
            rows += body
        }
        let width = rows.map(\.count).max() ?? 0
        return rows.map { $0 + [String](repeating: "", count: width - $0.count) }
    }

    static func normalized(_ row: [String]) -> String {
        row.filter { !$0.isEmpty }.map { $0.lowercased().filter { !$0.isWhitespace } }.joined(separator: "|")
    }

    /// "1,234.56" → "1234.56", "(12.50)" → "-12.50", "1.234,56" → "1234.56", "$ 99" → "99", so
    /// a spreadsheet can add them up. Anything else is returned unchanged.
    public static func cleanNumber(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.count <= 24 else { return raw }
        var negative = false
        if s.hasPrefix("("), s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        if s.hasSuffix("-"), s.dropLast().last?.isNumber == true { negative = true; s.removeLast() }
        if s.hasPrefix("-") || s.hasPrefix("−") { negative = !negative; s.removeFirst() }
        for symbol in ["$", "€", "£", "¥", "₹"] where s.hasPrefix(symbol) || s.hasSuffix(symbol) {
            s = s.replacingOccurrences(of: symbol, with: "").trimmingCharacters(in: .whitespaces)
        }
        if s.hasPrefix("-") || s.hasPrefix("−") { negative = !negative; s.removeFirst() }
        let english = #"^\d{1,3}(,\d{3})+(\.\d+)?$"#
        let european = #"^\d{1,3}(\.\d{3})*,\d{1,2}$"#
        let plain = #"^\d+(\.\d+)?$"#
        var number: String
        if s.range(of: english, options: .regularExpression) != nil {
            number = s.replacingOccurrences(of: ",", with: "")
        } else if s.range(of: european, options: .regularExpression) != nil {
            number = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else if s.range(of: plain, options: .regularExpression) != nil {
            number = s
        } else {
            return raw
        }
        // Leading zeros (account numbers, codes) stay text.
        if number.count > 1, number.hasPrefix("0"), !number.hasPrefix("0.") { return raw }
        if negative { number = "-" + number }
        return number
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
