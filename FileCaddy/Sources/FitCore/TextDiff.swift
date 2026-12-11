import Foundation

/// Compare Documents' engine, in plain Swift so it is tested on Linux too. Text is compared line
/// by line first (Swift's `CollectionDifference`), then each run of changed lines word by word,
/// so a reflowed paragraph or one changed word doesn't mark the whole page. The report is HTML
/// with insertions and deletions highlighted.
public enum TextDiff {
    public enum Kind: String, Sendable, Equatable {
        case equal, inserted, deleted
    }

    /// A stretch of text that is the same in both, only in the new one, or only in the old one.
    public struct Segment: Sendable, Equatable {
        public var kind: Kind
        public var text: String
        public init(_ kind: Kind, _ text: String) {
            self.kind = kind
            self.text = text
        }
    }

    public struct Options: Sendable, Equatable {
        /// Spaces, tabs and line breaks count as the same ("two  words" = "two words").
        public var ignoreWhitespace = true
        public var ignoreCase = false
        public init(ignoreWhitespace: Bool = true, ignoreCase: Bool = false) {
            self.ignoreWhitespace = ignoreWhitespace
            self.ignoreCase = ignoreCase
        }
    }

    // MARK: Generic diff

    /// One step that turns `old` into `new`: keep old[i] (= new[j]), delete old[i] or insert new[j].
    public enum Step: Equatable, Sendable {
        case keep(old: Int, new: Int)
        case delete(old: Int)
        case insert(new: Int)
    }

    /// The edit script between two sequences, in order, from Swift's `CollectionDifference`.
    public static func steps<T: Hashable>(_ old: [T], _ new: [T]) -> [Step] {
        let difference = new.difference(from: old)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var out: [Step] = []
        out.reserveCapacity(old.count + inserted.count)
        var i = 0, j = 0
        while i < old.count || j < new.count {
            if i < old.count, removed.contains(i) {
                out.append(.delete(old: i))
                i += 1
            } else if j < new.count, inserted.contains(j) {
                out.append(.insert(new: j))
                j += 1
            } else if i < old.count, j < new.count {
                out.append(.keep(old: i, new: j))
                i += 1
                j += 1
            } else if i < old.count {
                out.append(.delete(old: i))
                i += 1
            } else {
                out.append(.insert(new: j))
                j += 1
            }
        }
        return out
    }

    // MARK: Words

    /// Words, runs of spaces and single punctuation marks, every character kept.
    public static func tokens(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        var currentClass = 0 // 1 word, 2 space
        for ch in text {
            let cls = ch.isLetter || ch.isNumber || ch == "_" ? 1 : (ch.isWhitespace ? 2 : 3)
            if cls == 3 {
                if !current.isEmpty { out.append(current) }
                out.append(String(ch))
                current = ""
                currentClass = 0
                continue
            }
            if cls != currentClass, !current.isEmpty {
                out.append(current)
                current = ""
            }
            currentClass = cls
            current.append(ch)
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    static func key(_ token: String, _ o: Options) -> String {
        if o.ignoreWhitespace, token.first?.isWhitespace == true { return " " }
        return o.ignoreCase ? token.lowercased() : token
    }

    /// Word-by-word differences, neighbouring pieces of the same kind merged. The equal text is
    /// taken from the new version.
    public static func words(_ old: String, _ new: String, options: Options = Options()) -> [Segment] {
        let a = tokens(old), b = tokens(new)
        let script = steps(a.map { key($0, options) }, b.map { key($0, options) })
        var out: [Segment] = []
        func add(_ kind: Kind, _ text: String) {
            if let last = out.last, last.kind == kind {
                out[out.count - 1].text += text
            } else {
                out.append(Segment(kind, text))
            }
        }
        for step in script {
            switch step {
            case .keep(_, let j): add(.equal, b[j])
            case .delete(let i): add(.deleted, a[i])
            case .insert(let j): add(.inserted, b[j])
            }
        }
        return tidy(out)
    }

    /// Moves a lone space between two changes into the change, so "red cat" → "blue dog" reads
    /// as one replacement rather than two, and puts what was taken out before what was put in.
    static func tidy(_ segments: [Segment]) -> [Segment] {
        var out: [Segment] = []
        var deleted = "", inserted = ""
        func flush() {
            if !deleted.isEmpty { out.append(Segment(.deleted, deleted)) }
            if !inserted.isEmpty { out.append(Segment(.inserted, inserted)) }
            deleted = ""
            inserted = ""
        }
        for (i, s) in segments.enumerated() {
            switch s.kind {
            case .deleted: deleted += s.text
            case .inserted: inserted += s.text
            case .equal:
                let inRun = !deleted.isEmpty || !inserted.isEmpty
                if inRun, i + 1 < segments.count, segments[i + 1].kind != .equal,
                   !s.text.isEmpty, s.text.allSatisfy(\.isWhitespace), !s.text.contains("\n") {
                    // The space is in the new text, so it always goes with what was put in.
                    if !deleted.isEmpty { deleted += s.text }
                    inserted += s.text
                } else {
                    flush()
                    out.append(s)
                }
            }
        }
        flush()
        return out
    }

    // MARK: Lines

    public enum LineChange: Sendable, Equatable {
        case same(old: Int, new: Int, text: String)
        case removed(old: Int, text: String)
        case added(new: Int, text: String)
        /// A line that was edited: its word-level differences.
        case changed(old: Int, new: Int, segments: [Segment])
    }

    static func lineKey(_ line: String, _ o: Options) -> String {
        var s = line
        if o.ignoreWhitespace {
            s = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        return o.ignoreCase ? s.lowercased() : s
    }

    /// Line-by-line differences (line numbers count from 1). Inside each run of changes, old and
    /// new lines that are mostly alike are paired as edited lines with their word differences.
    public static func lines(_ old: String, _ new: String, options: Options = Options()) -> [LineChange] {
        let a = TextCleanup.splitLines(old), b = TextCleanup.splitLines(new)
        let script = steps(a.map { lineKey($0, options) }, b.map { lineKey($0, options) })
        var out: [LineChange] = []
        var deleted: [Int] = [], inserted: [Int] = []
        func flush() {
            let pairs = min(deleted.count, inserted.count)
            var k = 0
            var di = 0, ii = 0
            // Pair in order while the lines look alike; anything else is plainly removed or added.
            while di < deleted.count || ii < inserted.count {
                if di < deleted.count, ii < inserted.count, k < pairs, similarity(a[deleted[di]], b[inserted[ii]]) >= 0.4 {
                    out.append(.changed(old: deleted[di] + 1, new: inserted[ii] + 1,
                                        segments: words(a[deleted[di]], b[inserted[ii]], options: options)))
                    di += 1
                    ii += 1
                    k += 1
                } else if di < deleted.count && (ii >= inserted.count || deleted.count - di >= inserted.count - ii) {
                    out.append(.removed(old: deleted[di] + 1, text: a[deleted[di]]))
                    di += 1
                } else {
                    out.append(.added(new: inserted[ii] + 1, text: b[inserted[ii]]))
                    ii += 1
                }
            }
            deleted = []
            inserted = []
        }
        for step in script {
            switch step {
            case .keep(let i, let j):
                flush()
                out.append(.same(old: i + 1, new: j + 1, text: b[j]))
            case .delete(let i): deleted.append(i)
            case .insert(let j): inserted.append(j)
            }
        }
        flush()
        return out
    }

    /// Share of words two lines have in common, 0…1.
    public static func similarity(_ a: String, _ b: String) -> Double {
        let x = tokens(a).filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        let y = tokens(b).filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        if x.isEmpty && y.isEmpty { return 1 }
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        let kept = steps(x, y).filter { if case .keep = $0 { return true } else { return false } }.count
        return Double(2 * kept) / Double(x.count + y.count)
    }

    // MARK: Document comparison

    /// Word-level differences for whole documents: lines are compared first (fast), then each
    /// stretch of changed lines word by word.
    public static func document(_ old: String, _ new: String, options: Options = Options()) -> [Segment] {
        let a = TextCleanup.splitLines(old), b = TextCleanup.splitLines(new)
        let script = steps(a.map { lineKey($0, options) }, b.map { lineKey($0, options) })
        var out: [Segment] = []
        var oldRun: [String] = [], newRun: [String] = []
        func add(_ segment: Segment) {
            if let last = out.last, last.kind == segment.kind, segment.kind == .equal {
                out[out.count - 1].text += segment.text
            } else {
                out.append(segment)
            }
        }
        func flush() {
            guard !oldRun.isEmpty || !newRun.isEmpty else { return }
            let o = oldRun.map { $0 + "\n" }.joined(), n = newRun.map { $0 + "\n" }.joined()
            for s in words(o, n, options: options) { add(s) }
            oldRun = []
            newRun = []
        }
        for step in script {
            switch step {
            case .keep(_, let j):
                flush()
                add(Segment(.equal, b[j] + "\n"))
            case .delete(let i): oldRun.append(a[i])
            case .insert(let j): newRun.append(b[j])
            }
        }
        flush()
        // The text ends as the new file does.
        if new.unicodeScalars.last != "\n", let last = out.indices.last, out[last].text.hasSuffix("\n") {
            out[last].text.removeLast()
            if out[last].text.isEmpty { out.removeLast() }
        }
        return out
    }

    public struct Summary: Sendable, Equatable {
        public var wordsAdded = 0
        public var wordsRemoved = 0
        public var linesAdded = 0
        public var linesRemoved = 0
        public var linesChanged = 0
        public var isIdentical: Bool { wordsAdded == 0 && wordsRemoved == 0 && linesAdded == 0 && linesRemoved == 0 && linesChanged == 0 }

        public init() {}

        /// "12 words added, 4 removed"
        public var wordsText: String {
            "\(wordsAdded) word\(wordsAdded == 1 ? "" : "s") added, \(wordsRemoved) removed"
        }
        public var linesText: String {
            "\(linesChanged) line\(linesChanged == 1 ? "" : "s") changed, \(linesAdded) added, \(linesRemoved) removed"
        }
    }

    static func wordCount(_ text: String) -> Int {
        tokens(text).filter { $0.first?.isLetter == true || $0.first?.isNumber == true }.count
    }

    public static func summary(_ segments: [Segment]) -> Summary {
        var s = Summary()
        for seg in segments {
            switch seg.kind {
            case .equal: break
            case .inserted: s.wordsAdded += wordCount(seg.text)
            case .deleted: s.wordsRemoved += wordCount(seg.text)
            }
        }
        return s
    }

    public static func summary(_ changes: [LineChange]) -> Summary {
        var s = Summary()
        for c in changes {
            switch c {
            case .same: break
            case .removed(_, let text):
                s.linesRemoved += 1
                s.wordsRemoved += wordCount(text)
            case .added(_, let text):
                s.linesAdded += 1
                s.wordsAdded += wordCount(text)
            case .changed(_, _, let segments):
                s.linesChanged += 1
                let w = summary(segments)
                s.wordsAdded += w.wordsAdded
                s.wordsRemoved += w.wordsRemoved
            }
        }
        return s
    }

    // MARK: HTML report

    public enum ReportStyle: String, Sendable {
        /// The new document's text with deletions struck through and insertions highlighted.
        case words
        /// Only the changed lines, with line numbers and a little context, like a code review.
        case lines
    }

    public static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }

    static func html(_ segments: [Segment]) -> String {
        segments.map { s -> String in
            let text = escape(s.text)
            switch s.kind {
            case .equal: return text
            case .inserted: return "<ins>\(text)</ins>"
            case .deleted: return "<del>\(text)</del>"
            }
        }.joined()
    }

    static let css = """
    body{font:15px/1.55 -apple-system,"Helvetica Neue",Helvetica,Arial,sans-serif;color:#1d1d1f;margin:0;padding:28px 36px;background:#fff}
    h1{font-size:22px;margin:0 0 4px}
    .files{color:#555;margin:0 0 14px;font-size:13px}
    .files b{color:#1d1d1f}
    .summary{display:flex;gap:8px;flex-wrap:wrap;margin:0 0 18px}
    .chip{border-radius:999px;padding:3px 11px;font-size:13px;background:#f1f1f3}
    .chip.add{background:#dcf5df;color:#14532d}.chip.del{background:#fde0de;color:#7f1d1d}
    ins{background:#c9f0cd;color:#0f3d1b;text-decoration:none;border-radius:3px;padding:0 1px}
    del{background:#fdd3d0;color:#7a1a14;text-decoration:line-through;border-radius:3px;padding:0 1px}
    .doc{white-space:pre-wrap;word-wrap:break-word;border:1px solid #e3e3e6;border-radius:10px;padding:18px 20px}
    table{border-collapse:collapse;width:100%;font:12.5px/1.5 ui-monospace,Menlo,monospace;table-layout:fixed}
    td{padding:1px 8px;vertical-align:top;white-space:pre-wrap;word-wrap:break-word}
    td.n{width:44px;color:#999;text-align:right;user-select:none}
    td.m{width:14px;color:#888}
    tr.add td{background:#effbf0}tr.del td{background:#fff1f0}tr.chg td{background:#fffbea}
    tr.gap td{color:#888;background:#f6f6f8;text-align:center;font-style:italic}
    .note{color:#666;font-size:12px;margin-top:16px}
    """

    /// The HTML report: a title, the two file names, a summary, then the differences.
    public static func report(old: String, new: String, oldName: String, newName: String, style: ReportStyle,
                              options: Options = Options(), context: Int = 2, generated: Date = Date()) -> (html: String, summary: Summary) {
        var body = ""
        let summary: Summary
        switch style {
        case .words:
            let segments = document(old, new, options: options)
            summary = Self.summary(segments)
            body = "<div class=\"doc\">\(html(segments))</div>"
        case .lines:
            let changes = lines(old, new, options: options)
            summary = Self.summary(changes)
            body = "<table>" + lineRows(changes, context: context) + "</table>"
        }
        var chips = "<span class=\"chip add\">\(summary.wordsAdded) word\(summary.wordsAdded == 1 ? "" : "s") added</span>"
        chips += "<span class=\"chip del\">\(summary.wordsRemoved) word\(summary.wordsRemoved == 1 ? "" : "s") removed</span>"
        if style == .lines { chips += "<span class=\"chip\">\(summary.linesText)</span>" }
        let date = ISO8601DateFormatter.string(from: generated, timeZone: .current, formatOptions: [.withFullDate])
        let html = """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8"><title>Compare: \(escape(oldName)) → \(escape(newName))</title>
        <style>\(css)</style></head><body>
        <h1>What changed</h1>
        <p class="files">From <b>\(escape(oldName))</b> to <b>\(escape(newName))</b> · \(date)</p>
        <div class="summary">\(chips)</div>
        \(body)
        <p class="note"><ins>Green</ins> is new text; <del>red</del> was taken out. \(options.ignoreWhitespace ? "Spacing and line breaks aren't counted as changes." : "")</p>
        </body></html>
        """
        return (html, summary)
    }

    static func lineRows(_ changes: [LineChange], context: Int) -> String {
        // Show changed lines with `context` unchanged lines around them; fold the rest.
        let isChange = changes.map { if case .same = $0 { return false } else { return true } }
        var show = [Bool](repeating: false, count: changes.count)
        for (i, changed) in isChange.enumerated() where changed {
            for k in max(0, i - context)...min(changes.count - 1, i + context) { show[k] = true }
        }
        var rows = ""
        var hidden = 0
        func flushHidden() {
            if hidden > 0 {
                rows += "<tr class=\"gap\"><td colspan=\"4\">\(hidden) unchanged line\(hidden == 1 ? "" : "s")</td></tr>"
                hidden = 0
            }
        }
        for (i, change) in changes.enumerated() {
            guard show[i] else { hidden += 1; continue }
            flushHidden()
            switch change {
            case .same(let o, let n, let text):
                rows += "<tr><td class=\"n\">\(o)</td><td class=\"n\">\(n)</td><td class=\"m\"></td><td>\(escape(text))</td></tr>"
            case .removed(let o, let text):
                rows += "<tr class=\"del\"><td class=\"n\">\(o)</td><td class=\"n\"></td><td class=\"m\">−</td><td><del>\(escape(text))</del></td></tr>"
            case .added(let n, let text):
                rows += "<tr class=\"add\"><td class=\"n\"></td><td class=\"n\">\(n)</td><td class=\"m\">+</td><td><ins>\(escape(text))</ins></td></tr>"
            case .changed(let o, let n, let segments):
                rows += "<tr class=\"chg\"><td class=\"n\">\(o)</td><td class=\"n\">\(n)</td><td class=\"m\">~</td><td>\(html(segments))</td></tr>"
            }
        }
        flushHidden()
        return rows
    }
}

// MARK: - Changed areas in pictures

/// Turns a per-pixel "changed" mask (from Core Image's difference of two rendered pages) into a
/// few boxes around the changed areas: the mask is read in cells, neighbouring changed cells are
/// joined, and boxes close together are merged.
public enum ChangedAreas {
    /// `changed(x, y)` says whether a pixel differs. Boxes are in pixels, origin at the top-left
    /// of the mask as given, padded by `padding` and clipped to the picture.
    public static func boxes(width: Int, height: Int, cell: Int = 8, minPixels: Int = 3, padding: Int = 6,
                             changed: (Int, Int) -> Bool) -> [Box] {
        guard width > 0, height > 0, cell > 0 else { return [] }
        let cols = (width + cell - 1) / cell, rows = (height + cell - 1) / cell
        var grid = [Bool](repeating: false, count: cols * rows)
        for cy in 0..<rows {
            for cx in 0..<cols {
                var count = 0
                let x0 = cx * cell, y0 = cy * cell
                search: for y in y0..<min(height, y0 + cell) {
                    for x in x0..<min(width, x0 + cell) where changed(x, y) {
                        count += 1
                        if count >= minPixels { break search }
                    }
                }
                grid[cy * cols + cx] = count >= minPixels
            }
        }
        return boxes(grid: grid, columns: cols, rows: rows, cell: cell, width: width, height: height, padding: padding)
    }

    public struct Box: Sendable, Equatable {
        public var x: Int, y: Int, width: Int, height: Int
        public init(x: Int, y: Int, width: Int, height: Int) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
        var maxX: Int { x + width }
        var maxY: Int { y + height }
        func near(_ o: Box, gap: Int) -> Bool {
            x - gap <= o.maxX && o.x <= maxX + gap && y - gap <= o.maxY && o.y <= maxY + gap
        }
        func union(_ o: Box) -> Box {
            let nx = min(x, o.x), ny = min(y, o.y)
            return Box(x: nx, y: ny, width: max(maxX, o.maxX) - nx, height: max(maxY, o.maxY) - ny)
        }
    }

    /// Connected changed cells (8-neighbourhood) → boxes, then boxes within `cell * 2` merged.
    static func boxes(grid: [Bool], columns: Int, rows: Int, cell: Int, width: Int, height: Int, padding: Int) -> [Box] {
        var seen = [Bool](repeating: false, count: grid.count)
        var found: [Box] = []
        for start in grid.indices where grid[start] && !seen[start] {
            var stack = [start]
            seen[start] = true
            var minX = Int.max, minY = Int.max, maxX = 0, maxY = 0
            while let i = stack.popLast() {
                let cx = i % columns, cy = i / columns
                minX = min(minX, cx); maxX = max(maxX, cx)
                minY = min(minY, cy); maxY = max(maxY, cy)
                for dy in -1...1 {
                    for dx in -1...1 {
                        let nx = cx + dx, ny = cy + dy
                        guard nx >= 0, ny >= 0, nx < columns, ny < rows else { continue }
                        let j = ny * columns + nx
                        if grid[j] && !seen[j] {
                            seen[j] = true
                            stack.append(j)
                        }
                    }
                }
            }
            let x0 = max(0, minX * cell - padding), y0 = max(0, minY * cell - padding)
            let x1 = min(width, (maxX + 1) * cell + padding), y1 = min(height, (maxY + 1) * cell + padding)
            found.append(Box(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        }
        // Merge boxes that touch or nearly touch, until nothing changes.
        var merged = true
        while merged {
            merged = false
            outer: for i in found.indices {
                for j in found.indices where j > i && found[i].near(found[j], gap: cell * 2) {
                    found[i] = found[i].union(found[j])
                    found.remove(at: j)
                    merged = true
                    break outer
                }
            }
        }
        return found.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }
}
