import FitCore
import Foundation
import Observation

/// One file FileCaddy made (or one batch item it left alone because it was already as small as it gets).
/// Only names, sizes, places and the tool are kept; never the files themselves.
public struct HistoryEntry: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    public let toolID: String
    public let toolName: String
    public let category: ToolCategory
    public let inputs: [URL]
    public let outputs: [URL]
    public let inputBytes: Int64
    public let outputBytes: Int64
    /// True when the result wasn't smaller, so the original was kept ("Already optimised").
    public let skipped: Bool
    /// "Fit under Discord · 20 MB", a preset name, or nil.
    public let settingsLabel: String?

    /// Bytes given back, or 0 when nothing was saved.
    public var savedBytes: Int64 {
        guard ToolDescriptor.sizeToolIDs.contains(toolID), !skipped, outputBytes > 0, inputBytes > outputBytes else { return 0 }
        return inputBytes - outputBytes
    }

    /// 0…1 share of the original that was saved, when sizes are comparable.
    public var savedFraction: Double? {
        guard ToolDescriptor.sizeToolIDs.contains(toolID), !skipped, inputBytes > 0, outputBytes > 0 else { return nil }
        return max(0, 1 - Double(outputBytes) / Double(inputBytes))
    }

    /// The file shown for this entry: the result, or the original when it was kept.
    public var primaryURL: URL? { outputs.first ?? inputs.first }

    public var title: String {
        if let out = outputs.first { return outputs.count == 1 ? out.lastPathComponent : "\(out.lastPathComponent) and \(outputs.count - 1) more" }
        if let input = inputs.first { return inputs.count == 1 ? input.lastPathComponent : "\(inputs.count) files" }
        return toolName
    }

    public var kind: FileKind { primaryURL.map(FileKind.of) ?? .other }
}

/// The Files list: what FileCaddy made recently, kept on this Mac for a chosen number of days.
/// Feeds the Files screen and the charts on Home.
@MainActor
@Observable
public final class FileHistory {
    public private(set) var entries: [HistoryEntry] = []

    public var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "history.enabled")
            if !isEnabled { clear() }
        }
    }

    /// How long entries are kept: 7, 30 or 90 days.
    public var retentionDays: Int {
        didSet {
            defaults.set(retentionDays, forKey: "history.retentionDays")
            prune()
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fileURL: URL?

    public init(defaults: UserDefaults = .standard, directory: URL? = nil) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: "history.enabled") as? Bool ?? true
        let days = defaults.integer(forKey: "history.retentionDays")
        retentionDays = [7, 30, 90].contains(days) ? days : 30
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FileCaddy", isDirectory: true)
        fileURL = dir?.appendingPathComponent("files.json")
        load()
        prune()
    }

    // MARK: Recording

    /// Adds every finished item of a batch. Failed and cancelled items aren't listed.
    func record(_ session: JobSession) {
        guard isEnabled else { return }
        let tool = session.tool
        let category = tool.categories.first ?? .files
        var new: [HistoryEntry] = []
        let now = session.finishedAt ?? Date()
        for item in session.items {
            switch item.status {
            case .done(let r):
                new.append(HistoryEntry(id: UUID(), date: now, toolID: tool.id, toolName: tool.name, category: category,
                                        inputs: r.inputs, outputs: r.saved, inputBytes: r.inputBytes, outputBytes: r.outputBytes,
                                        skipped: false, settingsLabel: session.settingsLabel))
            case .skipped:
                let bytes = item.inputs.reduce(Int64(0)) { $0 + ByteSize.of($1) }
                new.append(HistoryEntry(id: UUID(), date: now, toolID: tool.id, toolName: tool.name, category: category,
                                        inputs: item.inputs, outputs: [], inputBytes: bytes, outputBytes: bytes,
                                        skipped: true, settingsLabel: session.settingsLabel))
            default:
                continue
            }
        }
        insert(new)
    }

    /// Adds entries (newest first) and saves.
    func insert(_ new: [HistoryEntry]) {
        guard isEnabled, !new.isEmpty else { return }
        entries.insert(contentsOf: new, at: 0)
        entries.sort { $0.date > $1.date }
        save()
    }

    public func remove(_ id: HistoryEntry.ID) {
        entries.removeAll { $0.id == id }
        save()
    }

    public func clear() {
        entries = []
        save()
    }

    // MARK: Numbers for Home

    public func entries(since date: Date) -> [HistoryEntry] { entries.filter { $0.date >= date } }

    public func savedBytes(since date: Date) -> Int64 { entries(since: date).reduce(0) { $0 + $1.savedBytes } }

    /// Average share saved across entries that shrank something.
    public func averageSaving(since date: Date) -> Double? {
        let fractions = entries(since: date).compactMap(\.savedFraction).filter { $0 > 0 }
        guard !fractions.isEmpty else { return nil }
        return fractions.reduce(0, +) / Double(fractions.count)
    }

    public func count(forTool id: String) -> Int { entries.filter { $0.toolID == id }.count }

    public struct Week: Identifiable, Sendable {
        public let start: Date
        public let savedBytes: Int64
        public let files: Int
        public var id: Date { start }
    }

    /// The last `count` weeks, oldest first, the current week last.
    public func weeks(_ count: Int = 12, calendar: Calendar = .current, now: Date = Date()) -> [Week] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<count).reversed().compactMap { back -> Week? in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            let inWeek = entries.filter { $0.date >= start && $0.date < end }
            return Week(start: start, savedBytes: inWeek.reduce(0) { $0 + $1.savedBytes }, files: inWeek.count)
        }
    }

    public struct Day: Identifiable, Sendable {
        public let start: Date
        public let savedBytes: Int64
        public let files: Int
        public var id: Date { start }
    }

    /// Every day of the month `now` is in, first to last, days to come included.
    public func daysOfMonth(calendar: Calendar = .current, now: Date = Date()) -> [Day] {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return [] }
        let byDay = Dictionary(grouping: entries.filter { $0.date >= month.start && $0.date < month.end }) { calendar.startOfDay(for: $0.date) }
        return (0..<(calendar.range(of: .day, in: .month, for: now)?.count ?? 0)).compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: month.start) else { return nil }
            let start = calendar.startOfDay(for: date)
            let made = byDay[start] ?? []
            return Day(start: start, savedBytes: made.reduce(0) { $0 + $1.savedBytes }, files: made.count)
        }
    }

    /// Files made per kind since a date, largest first.
    public func mix(since date: Date) -> [(category: ToolCategory, count: Int)] {
        var counts: [ToolCategory: Int] = [:]
        for e in entries(since: date) { counts[e.category, default: 0] += 1 }
        return ToolCategory.allCases.compactMap { c in counts[c].map { (c, $0) } }.sorted { $0.count > $1.count }
    }

    // MARK: Storage

    private func prune() {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -retentionDays, to: Date()) else { return }
        let before = entries.count
        entries.removeAll { $0.date < cutoff }
        if entries.count != before { save() }
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
