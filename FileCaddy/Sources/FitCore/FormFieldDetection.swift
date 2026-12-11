import Foundation

/// Make PDF Fillable: finding the blanks on a flat form. The tool renders each page to a grey
/// bitmap and reads the page's words; this part finds drawn lines and boxes in the bitmap, runs of
/// "____" and "[ ]" in the text, decides which are places to write or tick, and names each one
/// after the nearest label. All geometry is in page points with the origin at the bottom left, as
/// PDF pages are.
public enum FormFieldDetection {
    /// A rectangle in page points (origin bottom-left).
    public struct Box: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var minX: Double { x }
        public var maxX: Double { x + width }
        public var minY: Double { y }
        public var maxY: Double { y + height }
        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }
        public var area: Double { max(0, width) * max(0, height) }

        func overlapArea(_ o: Box) -> Double {
            let w = min(maxX, o.maxX) - max(minX, o.minX)
            let h = min(maxY, o.maxY) - max(minY, o.minY)
            return w > 0 && h > 0 ? w * h : 0
        }

        func contains(_ o: Box, slack: Double = 0) -> Bool {
            o.minX >= minX - slack && o.maxX <= maxX + slack && o.minY >= minY - slack && o.maxY <= maxY + slack
        }

        func union(_ o: Box) -> Box {
            let x0 = min(minX, o.minX), y0 = min(minY, o.minY)
            return Box(x: x0, y: y0, width: max(maxX, o.maxX) - x0, height: max(maxY, o.maxY) - y0)
        }
    }

    /// A rendered page: grey levels (0 black … 255 white), row 0 at the top.
    public struct Bitmap: Sendable {
        public let width: Int
        public let height: Int
        public let pixels: [UInt8]

        public init(width: Int, height: Int, pixels: [UInt8]) {
            self.width = width
            self.height = height
            self.pixels = pixels
        }
    }

    /// How a bitmap maps onto its page: pixels per point, and the page box it shows.
    public struct Mapping: Sendable {
        public let scale: Double
        public let pageBox: Box

        public init(scale: Double, pageBox: Box) {
            self.scale = scale
            self.pageBox = pageBox
        }

        /// Pixel columns x0..<x1 and rows top..<bottom (row 0 at the top) as a page box.
        func box(x0: Int, x1: Int, top: Int, bottom: Int, imageHeight: Int) -> Box {
            Box(x: pageBox.x + Double(x0) / scale, y: pageBox.y + Double(imageHeight - bottom) / scale,
                width: Double(x1 - x0) / scale, height: Double(bottom - top) / scale)
        }
    }

    /// A word of the page's text with where it is.
    public struct Word: Sendable, Equatable {
        public var text: String
        public var box: Box

        public init(_ text: String, _ box: Box) {
            self.text = text
            self.box = box
        }
    }

    public enum Kind: String, Sendable {
        case text, checkbox
    }

    public struct Field: Sendable, Equatable {
        public var kind: Kind
        public var box: Box
        /// The nearest label, cleaned up ("Date of birth"); nil when there's none.
        public var label: String?
        /// Where it came from, for the report: "line", "box", "underscores", "brackets".
        public var source: String
    }

    public struct Options: Sendable {
        public var lines = true
        public var boxes = true
        public var checkboxes = true
        public init() {}
    }

    // MARK: Words

    /// Characters (in reading order, with their boxes) grouped into words. Words break at spaces,
    /// at gaps, at line changes, and where a run of underscores starts or ends ("Name:____").
    public static func words(from glyphs: [(character: Character, box: Box)]) -> [Word] {
        var out: [Word] = []
        var text = ""
        var box: Box?
        var lastUnderscore = false
        func flush() {
            if let b = box, !text.isEmpty { out.append(Word(text, b)) }
            text = ""
            box = nil
        }
        for (c, b) in glyphs {
            if c.isWhitespace || c.isNewline || b.width <= 0 || b.height <= 0 {
                flush()
                continue
            }
            let underscore = c == "_"
            if let current = box {
                let gap = b.minX - current.maxX
                let lineHeight = max(current.height, b.height)
                let sameLine = abs(b.midY - current.midY) < lineHeight * 0.5
                if !sameLine || gap > lineHeight * 0.6 || gap < -lineHeight * 2 || underscore != lastUnderscore {
                    flush()
                }
            }
            text.append(c)
            box = box.map { $0.union(b) } ?? b
            lastUnderscore = underscore
        }
        flush()
        return out
    }

    // MARK: Lines in the bitmap

    struct Run {
        var x0: Int
        var x1: Int
        var top: Int
        var bottom: Int
    }

    /// Dark horizontal strokes at least `minLength` pixels long and at most `maxThickness` rows thick.
    static func horizontalRuns(_ b: Bitmap, minLength: Int, maxThickness: Int, dark: UInt8 = 140) -> [Run] {
        var done: [Run] = []
        var open: [Run] = []
        for row in 0..<b.height {
            var runs: [(Int, Int)] = []
            var x = 0
            let base = row * b.width
            while x < b.width {
                if b.pixels[base + x] <= dark {
                    let start = x
                    while x < b.width, b.pixels[base + x] <= dark { x += 1 }
                    if x - start >= minLength { runs.append((start, x)) }
                } else {
                    x += 1
                }
            }
            var next: [Run] = []
            var used = Set<Int>()
            for var r in open {
                if let k = runs.indices.first(where: { !used.contains($0) && overlaps(runs[$0], (r.x0, r.x1)) }) {
                    used.insert(k)
                    r.x0 = min(r.x0, runs[k].0)
                    r.x1 = max(r.x1, runs[k].1)
                    r.bottom = row + 1
                    next.append(r)
                } else {
                    done.append(r)
                }
            }
            for k in runs.indices where !used.contains(k) {
                next.append(Run(x0: runs[k].0, x1: runs[k].1, top: row, bottom: row + 1))
            }
            open = next
        }
        done += open
        return done.filter { $0.bottom - $0.top <= maxThickness }
    }

    static func overlaps(_ a: (Int, Int), _ b: (Int, Int)) -> Bool {
        let shorter = min(a.1 - a.0, b.1 - b.0)
        let common = min(a.1, b.1) - max(a.0, b.0)
        return shorter > 0 && Double(common) >= Double(shorter) * 0.8
    }

    /// Dark vertical strokes, as runs with x and y swapped back.
    static func verticalRuns(_ b: Bitmap, minLength: Int, maxThickness: Int) -> [Run] {
        var t = [UInt8](repeating: 255, count: b.width * b.height)
        for y in 0..<b.height {
            let row = y * b.width
            for x in 0..<b.width { t[x * b.height + y] = b.pixels[row + x] }
        }
        let flipped = Bitmap(width: b.height, height: b.width, pixels: t)
        return horizontalRuns(flipped, minLength: minLength, maxThickness: maxThickness).map {
            Run(x0: $0.top, x1: $0.bottom, top: $0.x0, bottom: $0.x1)
        }
    }

    struct Rectangle {
        var x0: Int, x1: Int, top: Int, bottom: Int
    }

    /// Closed boxes: a top and a bottom stroke of the same width joined by strokes at both ends.
    static func rectangles(horizontal: [Run], vertical: [Run], tolerance: Int, maxHeight: Int, minHeight: Int) -> [Rectangle] {
        let hs = horizontal.sorted { $0.top < $1.top }
        var out: [Rectangle] = []
        func hasVertical(near x: Int, from top: Int, to bottom: Int) -> Bool {
            vertical.contains { v in
                abs((v.x0 + v.x1) / 2 - x) <= tolerance + (v.x1 - v.x0) && v.top <= top + tolerance && v.bottom >= bottom - tolerance
            }
        }
        for (i, a) in hs.enumerated() {
            for b in hs[(i + 1)...] {
                let gap = b.top - a.bottom
                if gap > maxHeight { break }
                guard gap >= minHeight, abs(a.x0 - b.x0) <= tolerance, abs(a.x1 - b.x1) <= tolerance else { continue }
                let x0 = min(a.x0, b.x0), x1 = max(a.x1, b.x1)
                guard hasVertical(near: x0 + 1, from: a.top, to: b.bottom), hasVertical(near: x1 - 1, from: a.top, to: b.bottom) else { continue }
                out.append(Rectangle(x0: x0, x1: x1, top: a.top, bottom: b.bottom))
                break
            }
        }
        return out
    }

    // MARK: Finding fields

    /// The blanks on one page, labelled, in reading order (top to bottom, left to right).
    public static func fields(bitmap: Bitmap, mapping: Mapping, words: [Word], options: Options) -> [Field] {
        let s = mapping.scale
        let px = { (points: Double) -> Int in max(1, Int((points * s).rounded())) }
        let textWords = words.filter { !isUnderscores($0.text) }
        let pageArea = mapping.pageBox.area

        let hRuns = horizontalRuns(bitmap, minLength: px(6), maxThickness: px(3))
        var candidates: [Field] = []

        // Boxes and checkboxes.
        var edges: [Box] = []
        if options.boxes || options.checkboxes {
            let vRuns = verticalRuns(bitmap, minLength: px(6), maxThickness: px(3))
            let rects = rectangles(horizontal: hRuns, vertical: vRuns, tolerance: px(2), maxHeight: px(80), minHeight: px(4))
                .map { mapping.box(x0: $0.x0, x1: $0.x1, top: $0.top, bottom: $0.bottom, imageHeight: bitmap.height) }
            for r in rects {
                edges.append(Box(x: r.minX, y: r.maxY - 3, width: r.width, height: 3))
                edges.append(Box(x: r.minX, y: r.minY, width: r.width, height: 3))
            }
            // A box holding other boxes is a frame or a table's outline, not a field.
            let inner = rects.filter { r in !rects.contains { o in o != r && r.contains(o, slack: 1) && o.area < r.area * 0.9 } }
            for r in inner where r.area < pageArea * 0.2 {
                // Letters such as "o" or "D" close into little boxes: anything crossing a word is type.
                if textWords.contains(where: { w in
                    let overlap = w.box.overlapArea(r)
                    return overlap > 0 && !r.contains(w.box, slack: 1) && (overlap > w.box.area * 0.15 || overlap > r.area * 0.15)
                }) { continue }
                let aspect = r.width / max(r.height, 0.1)
                if r.width >= 5, r.width <= 24, r.height >= 5, r.height <= 24, aspect > 0.7, aspect < 1.4 {
                    if options.checkboxes, !textWords.contains(where: { r.contains($0.box, slack: 0.5) }) {
                        candidates.append(Field(kind: .checkbox, box: r, label: nil, source: "box"))
                    }
                    continue
                }
                guard options.boxes, r.width >= 30, r.height >= 9, r.height <= 72 else { continue }
                let inside = textWords.filter { r.contains($0.box, slack: 1) }
                var field = r
                var label: String?
                if !inside.isEmpty {
                    // A small caption in the top part of the box ("Name") is a label; anything more is content.
                    let width = inside.reduce(0) { $0 + $1.box.width }
                    let lowest = inside.map(\.box.minY).min() ?? r.minY
                    guard width < r.width * 0.6, lowest > r.minY + r.height * 0.4, r.maxY - lowest < r.height * 0.6 else { continue }
                    label = clean(inside.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " "))
                    field = Box(x: r.minX, y: r.minY, width: r.width, height: max(6, lowest - r.minY - 1))
                }
                candidates.append(Field(kind: .text, box: inset(field, by: 1.5), label: label, source: "box"))
            }
        }

        // Lines to write on.
        if options.lines {
            for run in hRuns where run.x1 - run.x0 >= px(30) && run.bottom - run.top <= px(2.5) {
                let line = mapping.box(x0: run.x0, x1: run.x1, top: run.top, bottom: run.bottom, imageHeight: bitmap.height)
                if edges.contains(where: { $0.overlapArea(line) > 0 && abs($0.midY - line.midY) < 3 && $0.width > line.width * 0.6 }) { continue }
                if line.width > mapping.pageBox.width * 0.95 { continue }
                // Text sitting on the line means it's an underline, not a blank.
                let above = Box(x: line.minX + 2, y: line.maxY, width: max(0, line.width - 4), height: 9)
                if textWords.contains(where: { $0.box.overlapArea(above) > $0.box.area * 0.25 }) { continue }
                let room = textWords.filter { $0.box.minY > line.maxY && $0.box.maxX > line.minX && $0.box.minX < line.maxX }
                    .map { $0.box.minY - line.maxY }.min() ?? 18
                let height = min(18, max(9, room - 1))
                candidates.append(Field(kind: .text, box: Box(x: line.minX, y: line.maxY + 0.5, width: line.width, height: height),
                                        label: nil, source: "line"))
            }
        }

        // The text's own blanks: "_____" and "[ ]" or ☐.
        for (i, w) in words.enumerated() {
            if options.lines, isUnderscores(w.text), w.text.count >= 3, w.box.width >= 18 {
                let h = min(16, max(10, w.box.height))
                candidates.append(Field(kind: .text, box: Box(x: w.box.minX, y: w.box.minY + w.box.height * 0.15, width: w.box.width, height: h),
                                        label: nil, source: "underscores"))
            }
            guard options.checkboxes else { continue }
            if ["☐", "□", "❑", "❒", "▢", "[ ]", "[]", "( )"].contains(w.text) {
                let side = min(max(w.box.height * 0.8, 8), 16)
                candidates.append(Field(kind: .checkbox, box: Box(x: w.box.midX - side / 2, y: w.box.midY - side / 2, width: side, height: side),
                                        label: nil, source: "brackets"))
            } else if w.text == "[", i + 1 < words.count, words[i + 1].text == "]", words[i + 1].box.minX - w.box.maxX < w.box.height * 1.5 {
                let both = w.box.union(words[i + 1].box)
                let side = min(max(both.height * 0.8, 8), 16)
                candidates.append(Field(kind: .checkbox, box: Box(x: both.midX - side / 2, y: both.midY - side / 2, width: side, height: side),
                                        label: nil, source: "brackets"))
            }
        }

        // One field per place: earlier kinds (boxes) win over later ones.
        var fields: [Field] = []
        for c in candidates {
            if fields.contains(where: { f in
                let overlap = f.box.overlapArea(c.box)
                return overlap > min(f.box.area, c.box.area) * 0.4
            }) { continue }
            fields.append(c)
        }

        // Labels.
        for k in fields.indices where fields[k].label == nil {
            fields[k].label = label(for: fields[k], words: textWords, others: fields)
        }
        return fields.sorted { a, b in
            if abs(a.box.maxY - b.box.maxY) > 4 { return a.box.maxY > b.box.maxY }
            return a.box.minX < b.box.minX
        }
    }

    static func inset(_ b: Box, by d: Double) -> Box {
        guard b.width > 2 * d + 4, b.height > 2 * d + 4 else { return b }
        return Box(x: b.x + d, y: b.y + d, width: b.width - 2 * d, height: b.height - 2 * d)
    }

    static func isUnderscores(_ s: String) -> Bool { !s.isEmpty && s.allSatisfy { $0 == "_" } }

    // MARK: Labels

    /// The words that name a field: to its left on the same line, else (for checkboxes) to its
    /// right, else on the line above, else on the line below (a signature line's caption).
    static func label(for field: Field, words: [Word], others: [Field]) -> String? {
        let f = field.box
        let lineWords = words.filter { w in
            let mid = w.box.midY
            return mid >= f.minY - 7 && mid <= f.maxY + 2 && w.box.height < 40
        }
        func phrase(_ start: Word, leftwards: Bool) -> String {
            var picked = [start]
            var edge = start
            let pool = lineWords.filter { $0 != start }
            while picked.count < 7 {
                let gapLimit = max(8, edge.box.height * 1.1)
                let next = pool.filter { w in
                    !picked.contains(w) && (leftwards ? (edge.box.minX - w.box.maxX >= -1 && edge.box.minX - w.box.maxX <= gapLimit)
                                                      : (w.box.minX - edge.box.maxX >= -1 && w.box.minX - edge.box.maxX <= gapLimit))
                }.min { abs($0.box.midX - edge.box.midX) < abs($1.box.midX - edge.box.midX) }
                guard let n = next, !others.contains(where: { $0.box.overlapArea(n.box) > 0 }) else { break }
                // A sentence ending stops a phrase going back further.
                if leftwards, n.text.hasSuffix(".") || n.text.hasSuffix(":") && picked.count > 0 { break }
                picked.append(n)
                edge = n
            }
            let ordered = picked.sorted { $0.box.minX < $1.box.minX }
            return ordered.map(\.text).joined(separator: " ")
        }

        let left = lineWords.filter { $0.box.maxX <= f.minX + 3 && f.minX - $0.box.maxX <= 160 }
            .filter { w in !others.contains { o in o.box != f && o.box.minX >= w.box.maxX - 1 && o.box.maxX <= f.minX + 1 && abs(o.box.midY - f.midY) < 10 } }
            .max { $0.box.maxX < $1.box.maxX }
        let right = lineWords.filter { $0.box.minX >= f.maxX - 3 && $0.box.minX - f.maxX <= 40 }
            .min { $0.box.minX < $1.box.minX }

        if field.kind == .checkbox, let r = right, let text = clean(phrase(r, leftwards: false)) { return text }
        if let l = left, let text = clean(phrase(l, leftwards: true)) { return text }
        if field.kind == .checkbox, let l = left, let text = clean(l.text) { return text }

        // The line above, within the field's width.
        let aboveWords = words.filter { $0.box.minY >= f.maxY - 2 && $0.box.minY - f.maxY <= 22 && $0.box.midX >= f.minX - 8 && $0.box.midX <= f.maxX + 8 }
        if let nearest = aboveWords.min(by: { $0.box.minY < $1.box.minY }) {
            let line = aboveWords.filter { abs($0.box.midY - nearest.box.midY) < nearest.box.height * 0.6 }.sorted { $0.box.minX < $1.box.minX }
            if let text = clean(line.prefix(7).map(\.text).joined(separator: " ")) { return text }
        }
        // The line below (a caption under a signature line).
        let belowWords = words.filter { $0.box.maxY <= f.minY + 2 && f.minY - $0.box.maxY <= 14 && $0.box.midX >= f.minX - 4 && $0.box.midX <= f.maxX + 4 }
        if let nearest = belowWords.max(by: { $0.box.maxY < $1.box.maxY }) {
            let line = belowWords.filter { abs($0.box.midY - nearest.box.midY) < nearest.box.height * 0.6 }.sorted { $0.box.minX < $1.box.minX }
            if let text = clean(line.prefix(7).map(\.text).joined(separator: " ")) { return text }
        }
        return nil
    }

    /// "Date of birth:" → "Date of birth". nil when nothing readable is left.
    public static func clean(_ text: String) -> String? {
        var s = text.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: " ")
        s = s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: ":*•·-–—()[]☐□ ").union(.whitespaces))
        if s.count > 40 { s = String(s.prefix(40)).trimmingCharacters(in: .whitespaces) }
        guard s.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return s
    }

    /// Field names made unique across the whole document ("Name", "Name 2"), with "Text field 3"
    /// or "Checkbox 4" for fields that have no label.
    public static func names(for fields: [Field]) -> [String] {
        var used: [String: Int] = [:]
        var textCount = 0, boxCount = 0
        return fields.map { f in
            var base: String
            if let l = f.label, !l.isEmpty {
                base = l
            } else if f.kind == .checkbox {
                boxCount += 1
                base = "Checkbox \(boxCount)"
            } else {
                textCount += 1
                base = "Text field \(textCount)"
            }
            let key = base.lowercased()
            if let n = used[key] {
                used[key] = n + 1
                base += " \(n + 1)"
            } else {
                used[key] = 1
            }
            return base
        }
    }
}
