import AppKit
import FitCore
import Foundation
import Observation

/// A stop flag shared with background work.
final class LargeCSVCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

/// One open file in Open Large CSV: indexing, the rows on show, search and filtering.
/// "Display rows" are the table's rows; "file rows" count every record in the file from 0.
@MainActor
@Observable
final class LargeCSVViewer {
    enum State: Equatable {
        case loading(Double)
        case ready
        case failed(String)
    }

    struct ScrollRequest: Equatable {
        var row: Int
        var serial: Int
    }

    let url: URL
    private(set) var state: State = .loading(0)
    private(set) var rowCount = 0
    private(set) var columnCount = 0
    private(set) var header: [String] = []
    /// The first row names the columns instead of being shown as data.
    var headerRow = true { didSet { if headerRow != oldValue { refilter() } } }
    var query = ""
    /// Show only rows containing `query`.
    var onlyMatches = false { didSet { if onlyMatches != oldValue { refilter() } } }
    /// File rows shown while `onlyMatches` is on.
    private(set) var filtered: [Int]?
    private(set) var isSearching = false
    private(set) var message: String?
    /// Bumped whenever the table must reload its columns and rows.
    private(set) var generation = 0
    private(set) var scrollRequest: ScrollRequest?
    /// The table's selected row, kept in step by the table.
    var selectedDisplayRow: Int?

    @ObservationIgnored private(set) var file: LargeCSVFile?
    @ObservationIgnored private let loadFlag = LargeCSVCancelFlag()
    @ObservationIgnored private var searchFlag: LargeCSVCancelFlag?

    /// The table shows at most this many columns, so a malformed file can't make it crawl.
    static let maxColumns = 1000

    init(url: URL) {
        self.url = url
    }

    // MARK: Loading

    func load() {
        let url = self.url
        let flag = loadFlag
        state = .loading(0)
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let file = try LargeCSVFile(url: url)
                try file.buildIndex { p in
                    Task { @MainActor [weak self] in self?.setProgress(p) }
                    return !flag.isSet
                }
                let columns = file.columnCount()
                await self?.finish(file, columns: columns)
            } catch is CancellationError {
                return
            } catch let failure as ToolFailure {
                await self?.fail(failure.description)
            } catch {
                await self?.fail("Couldn't read “\(url.lastPathComponent)”.")
            }
        }
    }

    /// Stops any work still running for a closed window.
    func close() {
        loadFlag.set()
        searchFlag?.set()
    }

    private func setProgress(_ p: Double) {
        if case .loading = state { state = .loading(min(1, max(0, p))) }
    }

    private func finish(_ file: LargeCSVFile, columns: Int) {
        self.file = file
        rowCount = file.rowCount
        columnCount = min(columns, Self.maxColumns)
        header = file.row(0)
        state = .ready
        if rowCount == 0 { message = "This file is empty." }
        if columns > Self.maxColumns { message = "Showing the first \(Self.maxColumns.formatted()) of \(columns.formatted()) columns." }
        generation += 1
    }

    private func fail(_ text: String) {
        state = .failed(text)
    }

    // MARK: Rows

    var firstDataRow: Int { headerRow && rowCount > 0 ? 1 : 0 }

    var displayCount: Int { filtered?.count ?? max(0, rowCount - firstDataRow) }

    func fileRow(_ display: Int) -> Int { filtered.map { display < $0.count ? $0[display] : -1 } ?? display + firstDataRow }

    func displayRow(forFileRow row: Int) -> Int? {
        if let filtered {
            var lo = 0, hi = filtered.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if filtered[mid] < row { lo = mid + 1 } else { hi = mid }
            }
            return lo < filtered.count && filtered[lo] == row ? lo : nil
        }
        let d = row - firstDataRow
        return d >= 0 && d < displayCount ? d : nil
    }

    /// The row number people see: the first data row is 1.
    func rowNumber(_ display: Int) -> Int { fileRow(display) - firstDataRow + 1 }

    func cells(_ display: Int) -> [String] {
        guard let file else { return [] }
        return file.row(fileRow(display))
    }

    func columnTitle(_ i: Int) -> String {
        if headerRow, i < header.count {
            let name = header[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return XLSXWorkbook.columnName(i)
    }

    var statusText: String {
        guard let file, state == .ready else { return "" }
        let rows = max(0, rowCount - firstDataRow)
        var parts = ["\(rows.formatted()) row\(rows == 1 ? "" : "s")", "\(columnCount.formatted()) column\(columnCount == 1 ? "" : "s")",
                     ByteCountFormatter.string(fromByteCount: Int64(file.byteCount), countStyle: .file),
                     file.layout.latin1 ? "Windows Latin 1" : "UTF-8"]
        switch file.layout.delimiter {
        case UInt8(ascii: ","): parts.append("Commas")
        case UInt8(ascii: ";"): parts.append("Semicolons")
        case UInt8(ascii: "\t"): parts.append("Tabs")
        case UInt8(ascii: "|"): parts.append("Pipes")
        default: break
        }
        if let filtered { parts.insert("\(filtered.count.formatted()) matching", at: 0) }
        return parts.joined(separator: " · ")
    }

    // MARK: Search

    /// Return in the search field: filter again, or find the next match.
    func submit() {
        if onlyMatches { refilter() } else { find() }
    }

    /// Selects the next (or previous) row containing the search text, wrapping round.
    func find(backwards: Bool = false) {
        guard let file, state == .ready else { return }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        if let filtered {
            // Every shown row matches: just step through them.
            guard !filtered.isEmpty else { return }
            let current = selectedDisplayRow ?? (backwards ? 0 : -1)
            let next = backwards ? (current - 1 + filtered.count) % filtered.count : (current + 1) % filtered.count
            reveal(next)
            return
        }
        let current = selectedDisplayRow.map(fileRow)
        let skipHeader = firstDataRow == 1
        let flag = LargeCSVCancelFlag()
        searchFlag?.set()
        searchFlag = flag
        isSearching = true
        message = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            var hit = file.find(q, after: current, backwards: backwards)
            if skipHeader, hit == 0 {
                hit = file.find(q, after: 0, backwards: backwards)
                if hit == 0 { hit = nil }
            }
            let found = hit
            await self?.found(found, query: q, flag: flag)
        }
    }

    private func found(_ row: Int?, query q: String, flag: LargeCSVCancelFlag) {
        guard !flag.isSet else { return }
        isSearching = false
        guard let row, let display = displayRow(forFileRow: row) else {
            message = "No rows contain “\(q)”."
            return
        }
        reveal(display)
    }

    private func refilter() {
        searchFlag?.set()
        searchFlag = nil
        isSearching = false
        let q = query.trimmingCharacters(in: .whitespaces)
        guard onlyMatches, let file, !q.isEmpty else {
            if filtered != nil { filtered = nil }
            message = nil
            generation += 1
            return
        }
        let skip = firstDataRow
        let flag = LargeCSVCancelFlag()
        searchFlag = flag
        isSearching = true
        message = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let rows = file.matches(q, keepGoing: { _ in !flag.isSet }).filter { $0 >= skip }
            await self?.setFiltered(rows, query: q, flag: flag)
        }
    }

    private func setFiltered(_ rows: [Int], query q: String, flag: LargeCSVCancelFlag) {
        guard !flag.isSet else { return }
        isSearching = false
        filtered = rows
        selectedDisplayRow = nil
        if rows.isEmpty { message = "No rows contain “\(q)”." }
        generation += 1
    }

    /// Scrolls to a row number as shown in the # column.
    func go(toRow number: Int) {
        guard state == .ready else { return }
        let row = number - 1 + firstDataRow
        guard number >= 1, row < rowCount else {
            message = "There are \(max(0, rowCount - firstDataRow).formatted()) rows."
            return
        }
        guard let display = displayRow(forFileRow: row) else {
            message = "Row \(number.formatted()) doesn't contain “\(query)”."
            return
        }
        message = nil
        reveal(display)
    }

    private func reveal(_ display: Int) {
        selectedDisplayRow = display
        scrollRequest = ScrollRequest(row: display, serial: (scrollRequest?.serial ?? 0) + 1)
    }

    /// The given rows as tab-separated text, ready to paste into a spreadsheet.
    func text(forDisplayRows rows: [Int]) -> String {
        CSV.format(rows.map { cells($0) }, delimiter: "\t", lineEnding: "\n")
    }

    func copy(displayRows rows: [Int]) {
        guard !rows.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text(forDisplayRows: rows), forType: .string)
    }
}
