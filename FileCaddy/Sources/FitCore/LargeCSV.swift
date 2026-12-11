import Foundation

/// Open Large CSV: a CSV file mapped into memory (not read into it) and indexed once, so any
/// row can be shown at once however big the file is. The index keeps the byte offset of every
/// 32nd row; a row is found by jumping to its checkpoint and stepping over at most 31 records.
public final class LargeCSVFile: @unchecked Sendable {
    public let url: URL
    public let byteCount: Int
    public let layout: CSVScan.Layout
    private let data: Data
    private var checkpoints: [Int] = []
    public private(set) var rowCount = 0
    public private(set) var isIndexed = false
    private let lock = NSLock()
    private var cache: [Int: [[String]]] = [:]
    private var cacheOrder: [Int] = []

    static let stride = 32

    public init(url: URL, delimiter: Character? = nil) throws {
        self.url = url
        let mapped: Data
        do { mapped = try Data(contentsOf: url, options: .alwaysMapped) } catch { throw ToolFailure.unreadable(url) }
        let fallback: Character = url.pathExtension.lowercased() == "tsv" ? "\t" : ","
        let found = mapped.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> CSVScan.Layout? in
            CSVScan.layout(b, delimiter: delimiter, fallback: fallback)
        }
        guard let found else {
            throw ToolFailure("“\(url.lastPathComponent)” is saved as UTF-16, which can't be opened this way.",
                              suggestion: "Run Clean Up CSV on it first to save it as UTF-8.")
        }
        data = mapped
        byteCount = mapped.count
        layout = found
    }

    /// Scans the whole file once. `progress` gets 0…1 and returns false to stop.
    public func buildIndex(progress: (Double) -> Bool = { _ in true }) throws {
        var points: [Int] = []
        var count = 0
        let total = max(1, byteCount)
        let delimiter = layout.delimiter
        try data.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            var at = layout.start
            while let r = CSVScan.next(b, from: at, delimiter: delimiter) {
                if count % Self.stride == 0 { points.append(r.range.lowerBound) }
                count += 1
                at = r.next
                if count % 200_000 == 0 && !progress(Double(at) / Double(total)) { throw CancellationError() }
            }
        }
        lock.lock()
        checkpoints = points
        rowCount = count
        isIndexed = true
        cache = [:]
        cacheOrder = []
        lock.unlock()
        _ = progress(1)
    }

    /// Byte range of each row in the block of 32 that starts at checkpoint `block`.
    private func ranges(inBlock block: Int, _ b: UnsafeRawBufferPointer) -> [Range<Int>] {
        guard block < checkpoints.count else { return [] }
        var out: [Range<Int>] = []
        var at = checkpoints[block]
        while out.count < Self.stride, let r = CSVScan.next(b, from: at, delimiter: layout.delimiter) {
            out.append(r.range)
            at = r.next
        }
        return out
    }

    /// The fields of row `index` (0 is the first line of the file). Empty past the end.
    public func row(_ index: Int) -> [String] {
        guard index >= 0, index < rowCount else { return [] }
        let block = index / Self.stride
        lock.lock()
        defer { lock.unlock() }
        if let rows = cache[block] {
            let k = index - block * Self.stride
            return k < rows.count ? rows[k] : []
        }
        let rows: [[String]] = data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> [[String]] in
            ranges(inBlock: block, b).map { CSVScan.fields(b, $0, delimiter: layout.delimiter, latin1: layout.latin1) }
        }
        cache[block] = rows
        cacheOrder.append(block)
        if cacheOrder.count > 256 { cache[cacheOrder.removeFirst()] = nil }
        let k = index - block * Self.stride
        return k < rows.count ? rows[k] : []
    }

    /// The row whose bytes include `offset`.
    func rowContaining(_ offset: Int, _ b: UnsafeRawBufferPointer) -> Int? {
        guard !checkpoints.isEmpty, offset >= checkpoints[0] else { return nil }
        var lo = 0, hi = checkpoints.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if checkpoints[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        for (k, r) in ranges(inBlock: lo, b).enumerated() where offset < r.upperBound || (offset == r.upperBound) {
            if offset >= r.lowerBound { return lo * Self.stride + k }
        }
        return nil
    }

    /// The bytes to look for: lower case ASCII, the file's own encoding.
    private func needle(_ query: String) -> [UInt8]? {
        let q = query.lowercased()
        guard !q.isEmpty else { return nil }
        if layout.latin1 {
            var out: [UInt8] = []
            for u in q.unicodeScalars {
                guard u.value <= 0xFF else { return Array(q.utf8) }
                out.append(UInt8(u.value))
            }
            return out
        }
        return Array(q.utf8)
    }

    @inline(__always)
    private static func lower(_ c: UInt8) -> UInt8 { c >= 65 && c <= 90 ? c + 32 : c }

    /// First match at or after byte `from` (ASCII letters match either case).
    private static func search(_ b: UnsafeRawBufferPointer, _ needle: [UInt8], from: Int, to end: Int) -> Int? {
        guard let first = needle.first, needle.count <= end - from else { return nil }
        let firstUpper: UInt8 = first >= 97 && first <= 122 ? first - 32 : first
        var i = from
        let last = end - needle.count
        while i <= last {
            let c = b[i]
            if c == first || c == firstUpper {
                var k = 1
                while k < needle.count && lower(b[i + k]) == needle[k] { k += 1 }
                if k == needle.count { return i }
            }
            i += 1
        }
        return nil
    }

    /// The next row after `row` (or the first row when nil) containing `query`, wrapping round
    /// to the top. Nil when nothing matches.
    public func find(_ query: String, after row: Int?, backwards: Bool = false) -> Int? {
        guard isIndexed, rowCount > 0, let n = needle(query) else { return nil }
        return data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Int? in
            if backwards {
                let start = row ?? rowCount
                var best: Int?
                var at = layout.start
                // Matches before `start`, keeping the last; else the last match in the file.
                var lastAny: Int?
                while let hit = Self.search(b, n, from: at, to: b.count), let r = rowContaining(hit, b) {
                    if r < start { best = r }
                    lastAny = r
                    guard let next = rowStart(r + 1, b) else { break }
                    at = next
                }
                return best ?? lastAny
            }
            let from = row.map { $0 + 1 } ?? 0
            if from < rowCount, let startByte = rowStart(from, b), let hit = Self.search(b, n, from: startByte, to: b.count),
               let r = rowContaining(hit, b) {
                return r
            }
            if let hit = Self.search(b, n, from: layout.start, to: b.count), let r = rowContaining(hit, b) { return r }
            return nil
        }
    }

    /// Every row containing `query`, in order, up to `limit`. `keepGoing` is asked now and then.
    public func matches(_ query: String, limit: Int = 1_000_000, keepGoing: (Double) -> Bool = { _ in true }) -> [Int] {
        guard isIndexed, let n = needle(query) else { return [] }
        return data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> [Int] in
            var out: [Int] = []
            var at = layout.start
            while out.count < limit, let hit = Self.search(b, n, from: at, to: b.count), let r = rowContaining(hit, b) {
                out.append(r)
                guard let next = rowStart(r + 1, b) else { break }
                at = next
                if out.count % 2_000 == 0 && !keepGoing(Double(at) / Double(max(1, b.count))) { break }
            }
            return out
        }
    }

    private func rowStart(_ index: Int, _ b: UnsafeRawBufferPointer) -> Int? {
        guard index < rowCount else { return nil }
        let block = index / Self.stride
        let list = ranges(inBlock: block, b)
        let k = index - block * Self.stride
        return k < list.count ? list[k].lowerBound : nil
    }

    /// The most fields in any of the first rows, for laying out columns.
    public func columnCount(sample: Int = 1_000) -> Int {
        var widest = 0
        for i in 0..<min(sample, rowCount) { widest = max(widest, row(i).count) }
        return widest
    }
}
