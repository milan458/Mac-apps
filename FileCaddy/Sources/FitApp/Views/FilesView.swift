import AppKit
import FitCore
import SwiftUI

/// The periods the Files screen can show.
enum FilesRange: String, CaseIterable, Identifiable {
    case today = "Today", week = "This week", month = "Last 30 days", all = "All time"
    var id: String { rawValue }

    /// Where the period starts; nil for all time.
    func start(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .today: return today
        case .week: return calendar.date(byAdding: .day, value: -6, to: today)
        case .month: return calendar.date(byAdding: .day, value: -29, to: today)
        case .all: return nil
        }
    }

    /// "the day before", "the 7 days before".
    var previousLabel: String {
        switch self {
        case .today: "yesterday"
        case .week: "the 7 days before"
        case .month: "the 30 days before"
        case .all: ""
        }
    }
}

/// Numbers for one period of the Files list.
@MainActor
struct FilesStats {
    let range: FilesRange
    let entries: [HistoryEntry]
    let previous: [HistoryEntry]

    init(history: FileHistory, range: FilesRange, now: Date = Date(), calendar: Calendar = .current) {
        self.range = range
        if let start = range.start(now: now, calendar: calendar) {
            entries = history.entries.filter { $0.date >= start }
            let days = range == .today ? 1 : range == .week ? 7 : 30
            let before = calendar.date(byAdding: .day, value: -days, to: start) ?? start
            previous = history.entries.filter { $0.date >= before && $0.date < start }
        } else {
            entries = history.entries
            previous = []
        }
    }

    var saved: Int64 { entries.reduce(0) { $0 + $1.savedBytes } }
    var previousSaved: Int64 { previous.reduce(0) { $0 + $1.savedBytes } }

    /// "↑ 18% on the 30 days before".
    var savedDetail: String {
        if range == .all {
            guard let first = entries.last?.date else { return "Nothing saved yet" }
            return "Since \(first.formatted(.dateTime.day().month(.abbreviated)))"
        }
        guard previousSaved > 0 else { return saved > 0 ? "0 MB \(range.previousLabel)" : "Nothing saved yet" }
        let change = Int(((Double(saved) / Double(previousSaved) - 1) * 100).rounded())
        if change == 0 { return "Same as \(range.previousLabel)" }
        return "\(change > 0 ? "↑" : "↓") \(abs(change))% on \(range.previousLabel)"
    }

    /// "41 videos, 52 images, 35 other".
    var mixDetail: String {
        guard !entries.isEmpty else { return "Nothing made in this period" }
        var counts: [ToolCategory: Int] = [:]
        for e in entries { counts[e.category, default: 0] += 1 }
        let top = counts.sorted { $0.value > $1.value }
        func noun(_ c: ToolCategory, _ n: Int) -> String {
            switch c {
            case .video: n == 1 ? "1 video" : "\(n) videos"
            case .audio: "\(n) audio"
            case .images: n == 1 ? "1 image" : "\(n) images"
            case .pdf: n == 1 ? "1 PDF" : "\(n) PDFs"
            case .files: n == 1 ? "1 file" : "\(n) files"
            }
        }
        var parts = top.prefix(2).map { noun($0.key, $0.value) }
        let rest = top.dropFirst(2).reduce(0) { $0 + $1.value }
        if rest > 0 { parts.append("\(rest) other") }
        return parts.joined(separator: ", ")
    }

    var average: Double? {
        let fractions = entries.compactMap(\.savedFraction).filter { $0 > 0 }
        guard !fractions.isEmpty else { return nil }
        return fractions.reduce(0, +) / Double(fractions.count)
    }

    var best: HistoryEntry? { entries.filter { ($0.savedFraction ?? 0) > 0 }.max { ($0.savedFraction ?? 0) < ($1.savedFraction ?? 0) } }

    struct Bucket: Identifiable {
        let id: Int
        let start: Date
        let saved: Int64
        let biggest: HistoryEntry?
    }

    /// Hours for Today, days otherwise (from the first file for all time, 14 to 90 days).
    func buckets(now: Date = Date(), calendar: Calendar = .current) -> [Bucket] {
        let today = calendar.startOfDay(for: now)
        var starts: [Date] = []
        var unit = Calendar.Component.day
        switch range {
        case .today:
            unit = .hour
            starts = (0..<24).compactMap { calendar.date(byAdding: .hour, value: $0, to: today) }
        case .week, .month:
            let days = range == .week ? 7 : 30
            starts = (0..<days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        case .all:
            let first = entries.last.map { calendar.startOfDay(for: $0.date) } ?? today
            let span = calendar.dateComponents([.day], from: first, to: today).day ?? 0
            let days = min(90, max(14, span + 1))
            starts = (0..<days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        }
        return starts.enumerated().map { index, start in
            let end = calendar.date(byAdding: unit, value: 1, to: start) ?? start
            let inside = entries.filter { $0.date >= start && $0.date < end }
            return Bucket(id: index, start: start, saved: inside.reduce(0) { $0 + $1.savedBytes },
                          biggest: inside.max { $0.savedBytes < $1.savedBytes })
        }
    }

    /// Bytes saved per kind, largest first.
    var byKind: [(category: ToolCategory, saved: Int64)] {
        var sums: [ToolCategory: Int64] = [:]
        for e in entries where e.savedBytes > 0 { sums[e.category, default: 0] += e.savedBytes }
        return sums.map { ($0.key, $0.value) }.sorted { $0.saved > $1.saved }
    }

    /// The tools run most often, with their run counts.
    var topTools: [(id: String, name: String, runs: Int)] {
        let groups = Dictionary(grouping: entries, by: \.toolID)
        return groups.map { (id: $0.key, name: $0.value.first?.toolName ?? $0.key, runs: $0.value.count) }
            .sorted { ($0.runs, $1.name) > ($1.runs, $0.name) }
    }
}

/// Files: everything FileCaddy made in a period, how much room it gave back, and the files themselves.
struct FilesView: View {
    @Environment(AppModel.self) private var model
    @State private var range: FilesRange = .month
    @State private var kind: ToolCategory?
    @State private var showAll = false

    var body: some View {
        Group {
            if !model.history.isEnabled {
                ScreenColumn {
                    ContentUnavailableView {
                        Label("The Files list is off", systemImage: "clock.badge.xmark")
                    } description: {
                        Text("Turn it on in Settings › Files to see what FileCaddy made, reveal it in Finder, or run it again.")
                    } actions: {
                        Button("Turn On") { model.history.isEnabled = true }.buttonStyle(PrimaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .pane()
                }
            } else {
                let stats = FilesStats(history: model.history, range: range)
                Workbench {
                    VStack(alignment: .leading, spacing: 14) {
                        heading
                        GeometryReader { geo in
                            ScrollViewReader { proxy in
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 16) {
                                        StatTiles(stats: stats)
                                        ChartsRow(stats: stats, width: geo.size.width)
                                        recent(stats, compact: geo.size.width < 780)
                                    }
                                    .padding(.top, 2)
                                    .padding(.bottom, WorkbenchLayout.bottom)
                                    .frame(width: geo.size.width, alignment: .leading)
                                }
                                .scrollIndicators(.never)
                                .onAppear { reveal(proxy) }
                                .onChange(of: model.selectedEntry) { reveal(proxy) }
                            }
                        }
                        .padding(.bottom, -WorkbenchLayout.bottom)
                    }
                } side: {
                    FilesSide(stats: stats)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Files")
    }

    /// Shows the file picked on Home (Latest files), widening the period and list if it has to.
    private func reveal(_ proxy: ScrollViewProxy) {
        guard let id = model.selectedEntry, let entry = model.history.entries.first(where: { $0.id == id }) else { return }
        if let start = range.start(), entry.date < start { range = .all }
        if let kind, entry.category != kind { self.kind = nil }
        showAll = true
        DispatchQueue.main.async { withAnimation { proxy.scrollTo(id, anchor: .center) } }
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Files").font(.system(size: 30, weight: .medium)).lineLimit(1)
                ViewThatFits(in: .horizontal) {
                    Text("Everything FileCaddy made, and how much room it gave back.")
                    Text("What FileCaddy made, and the room it gave back.")
                    Text("What FileCaddy made.")
                }
                .font(.system(size: 14)).foregroundStyle(.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            RangePicker(selection: $range)
        }
        .frame(height: ScreenHeading.height)
    }

    @ViewBuilder
    private func recent(_ stats: FilesStats, compact: Bool) -> some View {
        let kinds = ToolCategory.allCases.filter { c in stats.entries.contains { $0.category == c } }
        let list = stats.entries.filter { kind == nil || $0.category == kind }
        let shown = showAll ? list : Array(list.prefix(6))
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Recent files").font(.system(size: 19, weight: .semibold)).fixedSize()
                if kinds.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            JobChip(title: "All", selected: kind == nil) { kind = nil }
                            ForEach(kinds, id: \.self) { c in JobChip(title: c.title, selected: kind == c) { kind = kind == c ? nil : c } }
                        }
                        .padding(.leading, 6)
                    }
                    .scrollIndicators(.never)
                }
                Spacer(minLength: 8)
                if list.count > 6 {
                    SeeAllButton(title: showAll ? "Show fewer" : "See all \(list.count)") { withAnimation(.smooth) { showAll.toggle() } }
                }
            }
            .frame(minHeight: 30)
            if shown.isEmpty {
                Text(model.history.entries.isEmpty
                     ? "Files you make with FileCaddy show up here for \(model.history.retentionDays) days: names, sizes and places only, kept on this Mac."
                     : "Nothing made in this period.")
                    .foregroundStyle(.quiet)
                    .frame(maxWidth: .infinity, minHeight: 70)
                    .glassRow(radius: 16)
            }
            ForEach(shown) { entry in
                RecentFileRow(entry: entry, compact: compact, selected: entry.id == model.selectedEntry).id(entry.id)
            }
        }
    }
}

/// Today / This week / Last 30 days / All time.
private struct RangePicker: View {
    @Binding var selection: FilesRange

    var body: some View {
        HStack(spacing: 2) {
            ForEach(FilesRange.allCases) { r in
                let on = r == selection
                Button { selection = r } label: {
                    Text(r.rawValue)
                        .font(.system(size: 13, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color(hex: 0x1B2428) : .white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(on ? Color.white : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.24), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Period")
    }
}

// MARK: - Stat tiles

private struct StatTiles: View {
    let stats: FilesStats

    var body: some View {
        let average = stats.average.map { "\(Int(($0 * 100).rounded()))%" } ?? "0%"
        let best = stats.best.map { "Best: \($0.title), \(Int((($0.savedFraction ?? 0) * 100).rounded()))%" } ?? "No file made smaller yet"
        // Four in a row, or two by two: never three and one.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { tiles(average: average, best: best) }
                .frame(minWidth: 4 * 172 + 36)
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                let views = Array(0..<4)
                ForEach([0, 2], id: \.self) { row in
                    GridRow { ForEach(views[row..<row + 2], id: \.self) { tile(at: $0, average: average, best: best) } }
                }
            }
        }
    }

    @ViewBuilder
    private func tiles(average: String, best: String) -> some View {
        ForEach(0..<4, id: \.self) { tile(at: $0, average: average, best: best) }
    }

    @ViewBuilder
    private func tile(at index: Int, average: String, best: String) -> some View {
        switch index {
        case 0: tile("Space saved", ByteSize.format(stats.saved), stats.savedDetail).tintCard(.files, radius: 20)
        case 1: tile("Files processed", "\(stats.entries.count)", stats.mixDetail).glassRow(radius: 20)
        case 2: tile("Average file", "\(average) smaller", best).glassRow(radius: 20)
        default: tile("Uploaded anywhere", "0 bytes", "Everything stayed on this Mac").glassRow(radius: 20)
        }
    }

    private func tile(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.quiet).lineLimit(1)
            BigNumber(text: value, size: 34)
            Text(detail).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Charts

private struct ChartsRow: View {
    let stats: FilesStats
    let width: CGFloat

    var body: some View {
        if width >= 840 {
            HStack(spacing: 12) {
                SavedChart(stats: stats).frame(maxWidth: .infinity)
                KindDonut(stats: stats).frame(width: (width - 24) * 0.3)
                TopTools(stats: stats).frame(width: (width - 24) * 0.3)
            }
            .frame(height: 234)
        } else {
            VStack(spacing: 12) {
                SavedChart(stats: stats).frame(height: 210)
                HStack(spacing: 12) {
                    KindDonut(stats: stats)
                    TopTools(stats: stats)
                }
                .frame(height: 234)
            }
        }
    }
}

/// A bar per day (per hour for Today). The biggest is yellow and labelled with its biggest file.
private struct SavedChart: View {
    let stats: FilesStats
    @State private var hovered: Int?

    var body: some View {
        let buckets = stats.buckets()
        let best = buckets.max { $0.saved < $1.saved }
        let top = max(1, best?.saved ?? 1)
        let hourly = stats.range == .today
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(hourly ? "Space saved each hour" : "Space saved each day").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 6)
                Text(stats.range.rawValue).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1)
            }
            caption(buckets, best: best, hourly: hourly)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(buckets) { bucket in
                    GeometryReader { geo in
                        let barWidth = max(2, min(12, geo.size.width * 0.6))
                        let height = bucket.saved > 0 ? max(barWidth, geo.size.height * Double(bucket.saved) / Double(top)) : 4
                        let highlight = bucket.id == best?.id && bucket.saved > 0
                        Capsule()
                            .fill(highlight ? Theme.star : Color.white.opacity(bucket.saved > 0 ? 0.55 : 0.14))
                            .frame(width: barWidth, height: height)
                            .opacity(hovered == nil || hovered == bucket.id ? 1 : 0.55)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .contentShape(Rectangle())
                    }
                    .onHover { inside in
                        if inside { hovered = bucket.id } else if hovered == bucket.id { hovered = nil }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                ForEach(axis(buckets, hourly: hourly), id: \.self) { label in
                    Text(label)
                    if label != axis(buckets, hourly: hourly).last { Spacer(minLength: 0) }
                }
            }
            .font(.system(size: 11)).foregroundStyle(.quiet).lineLimit(1)
        }
        .padding(16)
        .frame(maxHeight: .infinity)
        .glassRow(radius: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hourly ? "Space saved each hour today" : "Space saved each day")
        .accessibilityValue(best.map { "Most on \(label($0.start, hourly: hourly)): \(ByteSize.format($0.saved))" } ?? "")
    }

    @ViewBuilder
    private func caption(_ buckets: [FilesStats.Bucket], best: FilesStats.Bucket?, hourly: Bool) -> some View {
        let shown = hovered.flatMap { h in buckets.first { $0.id == h } } ?? best
        HStack(spacing: 6) {
            if let shown, shown.saved > 0 {
                Text(ByteSize.format(shown.saved)).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.star).monospacedDigit()
                Text("\(label(shown.start, hourly: hourly))\(shown.biggest.map { ": \($0.title)" } ?? "")")
                    .font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle)
            } else if let shown, hovered != nil {
                Text("\(label(shown.start, hourly: hourly)): nothing saved").font(.system(size: 12)).foregroundStyle(.quiet)
            } else {
                Text("Nothing saved in this period yet.").font(.system(size: 12)).foregroundStyle(.quiet)
            }
        }
        .frame(height: 16)
    }

    private func label(_ date: Date, hourly: Bool) -> String {
        hourly ? date.formatted(.dateTime.hour()) : date.formatted(.dateTime.day().month(.abbreviated))
    }

    private func axis(_ buckets: [FilesStats.Bucket], hourly: Bool) -> [String] {
        guard buckets.count > 3 else { return [] }
        let n = buckets.count
        var picks = [0, n / 3, (2 * n) / 3].map { label(buckets[$0].start, hourly: hourly) }
        picks.append(hourly ? "Now" : "Today")
        return picks
    }
}

/// Savings by kind of file, in each kind's colour, with the total in the middle.
private struct KindDonut: View {
    let stats: FilesStats

    var body: some View {
        let parts = stats.byKind
        let total = max(1, parts.reduce(0) { $0 + $1.saved })
        let totalText = ByteSize.format(stats.saved).split(separator: " ", maxSplits: 1).map(String.init)
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved by kind").font(.system(size: 15, weight: .semibold))
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 20)
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        let start = parts.prefix(index).reduce(0) { $0 + Double($1.saved) } / Double(total)
                        Circle()
                            .trim(from: start, to: start + Double(part.saved) / Double(total))
                            .stroke(KindStyle.color(part.category), style: StrokeStyle(lineWidth: 20))
                            .rotationEffect(.degrees(-90))
                    }
                    VStack(spacing: 0) {
                        Text(totalText.first ?? "0").font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                            .minimumScaleFactor(0.6).lineLimit(1)
                        Text("\(totalText.count > 1 ? totalText[1] : "MB") saved").font(.system(size: 10.5)).foregroundStyle(.quiet)
                    }
                    .padding(.horizontal, 22)
                }
                .frame(width: 118, height: 118)
                VStack(alignment: .leading, spacing: 7) {
                    if parts.isEmpty {
                        Text("Compress something and its kind shows here.").font(.system(size: 12)).foregroundStyle(.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(parts.prefix(5), id: \.category) { part in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            RoundedRectangle(cornerRadius: 3).fill(KindStyle.color(part.category)).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(part.category.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                                Text(ByteSize.format(part.saved)).font(.system(size: 12)).foregroundStyle(.quiet).monospacedDigit().lineLimit(1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassRow(radius: 20)
        .accessibilityElement(children: .combine)
    }
}

/// The tools run most in the period, with a bar each.
private struct TopTools: View {
    @Environment(AppModel.self) private var model
    let stats: FilesStats

    var body: some View {
        let tools = Array(stats.topTools.prefix(4))
        let most = max(1, tools.first?.runs ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("Most used tools").font(.system(size: 15, weight: .semibold))
            if tools.isEmpty {
                Text("The tools you run show up here.").font(.system(size: 12)).foregroundStyle(.quiet)
            }
            ForEach(tools, id: \.id) { tool in
                Button { model.open(tool.id) } label: {
                    HStack(spacing: 10) {
                        ToolArt(toolID: tool.id, size: 32)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(tool.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                                Spacer(minLength: 4)
                                Text(tool.runs == 1 ? "1 run" : "\(tool.runs) runs").font(.system(size: 11.5)).foregroundStyle(.quiet)
                                    .monospacedDigit().fixedSize()
                            }
                            GeometryReader { geo in
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule().fill(KindStyle.color(KindStyle.category(forTool: tool.id)))
                                    .frame(width: max(5, geo.size.width * Double(tool.runs) / Double(most)))
                            }
                            .frame(height: 5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(tool.name)")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassRow(radius: 20)
    }
}

// MARK: - Recent files

private struct RecentFileRow: View {
    @Environment(AppModel.self) private var model
    let entry: HistoryEntry
    let compact: Bool
    let selected: Bool

    private var existingInputs: [URL] { entry.inputs.filter { FileManager.default.fileExists(atPath: $0.path) } }
    private var existingOutputs: [URL] { entry.outputs.filter { FileManager.default.fileExists(atPath: $0.path) } }

    var body: some View {
        let outputs = existingOutputs
        let reveal = outputs.isEmpty ? existingInputs : outputs
        HStack(spacing: 14) {
            if let url = entry.primaryURL {
                FileThumbnail(url: url, size: CGSize(width: 52, height: 38))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .help(entry.title)
                if compact {
                    Text(entry.toolName).font(.system(size: 11.5)).foregroundStyle(.quiet).lineLimit(1)
                }
            }
            .frame(minWidth: 90, maxWidth: .infinity, alignment: .leading)
            if !compact {
                HStack(spacing: 7) {
                    ToolArt(toolID: entry.toolID, size: 24)
                    Text(entry.toolName).font(.system(size: 12.5)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.85)
                }
                .frame(width: 150, alignment: .leading)
            }
            sizes.frame(width: compact ? 128 : 150)
            Text(entry.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                .font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 76, alignment: .leading)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(reveal) }
                .buttonStyle(SmallWhiteButtonStyle())
                .disabled(reveal.isEmpty)
            if let url = outputs.first ?? existingInputs.first {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.16), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Share")
            } else {
                Color.clear.frame(width: 28, height: 28)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .glassRow(radius: 16, highlighted: selected)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(reveal) }.disabled(reveal.isEmpty)
            Button("Run Again") { model.open(entry.toolID, files: existingInputs) }.disabled(existingInputs.isEmpty)
            Button("Use Another Tool…") { model.receive(outputs) }.disabled(outputs.isEmpty)
            Divider()
            Button("Remove from List") { model.history.remove(entry.id) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(entry.title), \(entry.toolName), \(SizeText.change(entry))")
    }

    /// "412 MB → 19.2 MB" over a bar showing how much of the original is left.
    private var sizes: some View {
        let fraction = entry.inputBytes > 0 ? min(1, Double(entry.outputBytes) / Double(entry.inputBytes)) : 1
        return VStack(alignment: .leading, spacing: 5) {
            Group {
                if entry.skipped {
                    Text("Already optimised")
                } else if entry.inputBytes > 0 && entry.outputBytes > 0 {
                    Text("\(ByteSize.format(entry.inputBytes)) → \(ByteSize.format(entry.outputBytes))")
                } else {
                    Text(ByteSize.format(max(entry.inputBytes, entry.outputBytes)))
                }
            }
            .font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            GeometryReader { geo in
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(entry.savedBytes > 0 ? Theme.stageGreen : Color.white.opacity(0.4))
                    .frame(width: max(5, geo.size.width * fraction))
            }
            .frame(height: 5)
        }
    }
}

/// A small white capsule button on the glass: "Show in Finder".
struct SmallWhiteButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color(hex: 0x1B2428))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(.white.opacity(isEnabled ? 0.95 : 0.4), in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - Right column

private struct FilesSide: View {
    @Environment(AppModel.self) private var model
    let stats: FilesStats

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Saved to").font(.system(size: 18, weight: .semibold))
                savedTo
                cleanUp
                Text("Streak").font(.system(size: 18, weight: .semibold)).padding(.top, 4)
                StreakGrid(entries: model.history.entries)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollIndicators(.never)
    }

    private var savedTo: some View {
        let entries = model.history.entries
        let outputs = entries.flatMap(\.outputs)
        let bytes = entries.reduce(Int64(0)) { $0 + ($1.skipped ? 0 : $1.outputBytes) }
        let folder: URL? = {
            if case .folder(let url) = model.preferences.outputLocation { return url }
            return nil
        }()
        let latest = outputs.first { FileManager.default.fileExists(atPath: $0.path) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                CategoryArt(category: .files, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(folder?.lastPathComponent ?? "Next to the originals").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "Each new file sits beside the one it came from")
                        .font(.system(size: 11.5)).foregroundStyle(.quiet).lineLimit(2).truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Text(outputs.count == 1 ? "1 file" : "\(outputs.count) files")
                Spacer()
                Text(ByteSize.format(bytes)).monospacedDigit()
            }
            .font(.system(size: 12.5)).foregroundStyle(.quiet)
            Button {
                if let folder { NSWorkspace.shared.open(folder) } else if let latest { NSWorkspace.shared.activateFileViewerSelecting([latest]) }
            } label: {
                Label(folder == nil ? "Show Latest in Finder" : "Open in Finder", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(WideWhiteButtonStyle())
            .disabled(folder == nil && latest == nil)
        }
        .padding(16)
        .pane(radius: 20)
    }

    /// Originals that now have a smaller copy. Review only reveals them: nothing is deleted here.
    @ViewBuilder
    private var cleanUp: some View {
        let fm = FileManager.default
        let pairs = model.history.entries.filter { $0.savedBytes > 0 && $0.outputs.contains { fm.fileExists(atPath: $0.path) } }
        let originals = Array(Set(pairs.flatMap(\.inputs))).filter { fm.fileExists(atPath: $0.path) }
        if !originals.isEmpty {
            let bytes = originals.reduce(Int64(0)) { $0 + ByteSize.of($1) }
            VStack(alignment: .leading, spacing: 6) {
                Text("Clean up").font(.system(size: 13, weight: .semibold)).foregroundStyle(.quiet)
                BigNumber(text: ByteSize.format(bytes), size: 32)
                Text("\(originals.count == 1 ? "1 original now has" : "\(originals.count) originals now have") smaller copies. Move them to the Trash?")
                    .font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                Button("Review Originals") { NSWorkspace.shared.activateFileViewerSelecting(originals) }
                    .buttonStyle(DarkButtonStyle())
                    .help("Shows the originals in Finder. FileCaddy never deletes them.")
                    .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tintCard(.audio, radius: 20)
        }
    }
}

/// White button that fills its width, for cards on the glass.
struct WideWhiteButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(hex: 0x1B2428))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(.white.opacity(isEnabled ? 0.92 : 0.4), in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

/// The last 28 days, a square each, greener on busier days.
private struct StreakGrid: View {
    let entries: [HistoryEntry]

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let counts = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }.mapValues(\.count)
        let days = (0..<28).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let active = days.filter { (counts[$0] ?? 0) > 0 }.count
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(days, id: \.self) { day in
                    let n = counts[day] ?? 0
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(n == 0 ? Color.white.opacity(0.12) : Theme.stageGreen.opacity(n >= 4 ? 1 : n >= 2 ? 0.72 : 0.45))
                        .aspectRatio(1, contentMode: .fit)
                        .help("\(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))): \(n == 1 ? "1 file" : "\(n) files")")
                }
            }
            Text("Active \(active) of the last 28 days").font(.system(size: 12.5)).foregroundStyle(.quiet)
        }
        .padding(16)
        .pane(radius: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Active \(active) of the last 28 days")
    }
}
