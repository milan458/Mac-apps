import AppKit
import FitCore
import QuickLookThumbnailing
import SwiftUI

/// Files: everything FileCaddy made recently. A before/after panel for the selected file,
/// then cards grouped by day. Filters by kind and two smart lists.
struct FilesView: View {
    @Environment(AppModel.self) private var model
    @State private var kind: ToolCategory?
    @State private var smart: Smart?

    enum Smart: String, CaseIterable, Identifiable {
        case bigWins = "Saved over 100 MB"
        case kept = "Already optimised"
        var id: String { rawValue }
    }

    private var filtered: [HistoryEntry] {
        model.history.entries.filter { e in
            if let kind, e.category != kind { return false }
            switch smart {
            case .bigWins: return e.savedBytes >= 100 * ByteSize.mb
            case .kept: return e.skipped
            case nil: return true
            }
        }
    }

    private var selected: HistoryEntry? {
        let list = filtered
        if let id = model.selectedEntry, let e = list.first(where: { $0.id == id }) { return e }
        return list.first
    }

    var body: some View {
        Group {
            if !model.history.isEnabled {
                ContentUnavailableView {
                    Label("The Files list is off", systemImage: "clock.badge.xmark")
                } description: {
                    Text("Turn it on in Settings › Files to see what FileCaddy made, reveal it in Finder, or run it again.")
                } actions: {
                    Button("Turn On") { model.history.isEnabled = true }
                }
            } else if model.history.entries.isEmpty {
                ContentUnavailableView {
                    Label("No files yet", systemImage: "clock")
                } description: {
                    Text("Files you make with FileCaddy show up here for \(model.history.retentionDays) days: names, sizes and places only, kept on this Mac.")
                } actions: {
                    Button("Browse Tools") { model.route = .tools }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        filters
                        if let entry = selected {
                            SelectedFilePanel(entry: entry)
                        }
                        let groups = DayGroup.group(filtered)
                        if groups.isEmpty {
                            Text("Nothing matches these filters.").foregroundStyle(.secondary).padding(.top, 20)
                        }
                        ForEach(groups) { group in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(group.title).font(.system(size: 14, weight: .bold))
                                Text(group.meta).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                            }
                            .padding(.top, 4)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 14)], spacing: 14) {
                                ForEach(group.entries) { entry in
                                    FileCard(entry: entry, selected: entry.id == selected?.id) {
                                        model.selectedEntry = entry.id
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 1500, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle("Files")
    }

    private var filters: some View {
        let entries = model.history.entries
        return HStack(spacing: 4) {
            CategoryTab(title: "All", count: entries.count, category: nil, selected: kind == nil) { kind = nil }
            ForEach([ToolCategory.video, .images, .pdf, .audio], id: \.self) { c in
                let n = entries.filter { $0.category == c }.count
                if n > 0 { CategoryTab(title: c.title, count: n, category: c, selected: kind == c) { kind = c } }
            }
            Divider().frame(height: 18).padding(.horizontal, 8)
            ForEach(Smart.allCases) { s in
                Button {
                    smart = smart == s ? nil : s
                } label: {
                    Text(s.rawValue)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 4)
                        .background(smart == s ? AnyShapeStyle(Theme.mint) : AnyShapeStyle(Color.clear), in: Capsule())
                        .overlay(Capsule().strokeBorder(smart == s ? Theme.accent : Theme.hairline))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }
}

/// Entries grouped under Today, Yesterday, or a date.
struct DayGroup: Identifiable {
    let id: Date
    let title: String
    let entries: [HistoryEntry]

    var meta: String {
        let saved = entries.reduce(Int64(0)) { $0 + $1.savedBytes }
        let files = entries.count == 1 ? "1 file" : "\(entries.count) files"
        return saved > 0 ? "\(files) · \(ByteSize.format(saved)) saved" : files
    }

    static func group(_ entries: [HistoryEntry], calendar: Calendar = .current) -> [DayGroup] {
        let byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { day in
            let title: String
            if calendar.isDateInToday(day) { title = "Today" }
            else if calendar.isDateInYesterday(day) { title = "Yesterday" }
            else { title = day.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
            return DayGroup(id: day, title: title, entries: byDay[day] ?? [])
        }
    }
}

/// A file card: thumbnail on its kind's colour, name, tool and time, before/after bars.
struct FileCard: View {
    let entry: HistoryEntry
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    KindStyle.soft(entry.category)
                    if let url = entry.primaryURL {
                        QuickLookImage(url: url, size: CGSize(width: 160, height: 92))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(12)
                    }
                    Text((entry.primaryURL?.pathExtension ?? "").uppercased())
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(KindStyle.gradient(entry.category), in: RoundedRectangle(cornerRadius: 5))
                        .padding(8)
                }
                .frame(height: 116)
                .clipped()
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        Text("\(entry.toolName) · \(entry.date.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    SizeBars(entry: entry)
                }
                .padding(.horizontal, 13)
                .padding(.top, 11)
                .padding(.bottom, 13)
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.title), \(entry.toolName)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Two thin bars (before full, after to scale) and the sizes underneath.
struct SizeBars: View {
    let entry: HistoryEntry

    var body: some View {
        let fraction = entry.inputBytes > 0 ? min(1, Double(entry.outputBytes) / Double(entry.inputBytes)) : 1
        VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 3) {
                Capsule().fill(Color.primary.opacity(0.1)).frame(height: 5)
                GeometryReader { geo in
                    Capsule()
                        .fill(entry.skipped ? AnyShapeStyle(Color.secondary.opacity(0.5)) : AnyShapeStyle(Theme.accentGradient))
                        .frame(width: max(5, geo.size.width * fraction), height: 5)
                }
                .frame(height: 5)
            }
            HStack {
                Text(ByteSize.format(entry.inputBytes)).foregroundStyle(.secondary)
                Spacer()
                if entry.skipped {
                    Text("Already optimised").foregroundStyle(.secondary)
                } else {
                    Text(ByteSize.format(entry.outputBytes)).fontWeight(.bold).foregroundStyle(Theme.accent)
                }
            }
            .font(.caption)
            .monospacedDigit()
        }
    }
}

/// The selected file: a before/after comparison on the left, numbers and actions on the right.
struct SelectedFilePanel: View {
    @Environment(AppModel.self) private var model
    let entry: HistoryEntry

    private var existingInputs: [URL] { entry.inputs.filter { FileManager.default.fileExists(atPath: $0.path) } }
    private var existingOutputs: [URL] { entry.outputs.filter { FileManager.default.fileExists(atPath: $0.path) } }

    var body: some View {
        HStack(spacing: 0) {
            preview
                .frame(width: 520, height: 270)
                .clipped()
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    KindIcon(symbol: ToolIcon.symbol(for: entry.kind), category: entry.category, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.title).font(.system(size: 16, weight: .bold)).lineLimit(1).truncationMode(.middle)
                        Text([entry.primaryURL.map { abbreviate($0.deletingLastPathComponent()) }, entry.toolName, entry.settingsLabel]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                HStack(spacing: 10) {
                    stat("Saved", entry.savedFraction.map { $0 > 0 ? "−\(Int(($0 * 100).rounded()))%" : "0%" } ?? "—", accent: true)
                    stat(entry.skipped ? "Size" : "Now", ByteSize.format(entry.outputBytes), accent: false)
                    stat("Was", ByteSize.format(entry.inputBytes), accent: false)
                }
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting(existingOutputs.isEmpty ? existingInputs : existingOutputs)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(existingOutputs.isEmpty && existingInputs.isEmpty)
                    Button("Run Again") { model.open(entry.toolID, files: existingInputs) }
                        .disabled(existingInputs.isEmpty)
                        .help("Opens \(entry.toolName) with the original files")
                    Button("Use Another Tool…") { model.receive(existingOutputs) }
                        .disabled(existingOutputs.isEmpty)
                    Spacer()
                    Button("Remove from List") { model.history.remove(entry.id) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.02))
        }
        .frame(height: 270)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
    }

    @ViewBuilder
    private var preview: some View {
        if entry.kind == .image, let before = existingInputs.first, let after = existingOutputs.first {
            CompareSlider(before: before, after: after, beforeLabel: "Before · \(ByteSize.format(entry.inputBytes))",
                          afterLabel: "After · \(ByteSize.format(entry.outputBytes))")
        } else {
            ZStack {
                KindStyle.soft(entry.category)
                if let url = existingOutputs.first ?? existingInputs.first {
                    QuickLookImage(url: url, size: CGSize(width: 440, height: 230))
                        .padding(20)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "questionmark.folder").font(.largeTitle).foregroundStyle(.secondary)
                        Text("This file was moved or deleted.").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var note: String {
        if entry.skipped { return "This file was already as small as it gets, so FileCaddy kept the original and made nothing new." }
        guard let input = entry.inputs.first else { return "" }
        return FileManager.default.fileExists(atPath: input.path)
            ? "The original is still in \(abbreviate(input.deletingLastPathComponent())), untouched."
            : "The original has since been moved or deleted."
    }

    private func stat(_ title: String, _ value: String, accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent ? Theme.accent : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
    }

    private func abbreviate(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}

/// Before on the left, after on the right; drag the handle to compare.
struct CompareSlider: View {
    let before: URL
    let after: URL
    let beforeLabel: String
    let afterLabel: String
    @State private var split: CGFloat = 0.5
    @State private var beforeImage: NSImage?
    @State private var afterImage: NSImage?

    var body: some View {
        GeometryReader { geo in
            let x = geo.size.width * split
            ZStack(alignment: .topLeading) {
                image(afterImage, geo.size)
                image(beforeImage, geo.size)
                    .mask(alignment: .leading) { Rectangle().frame(width: x) }
                Rectangle().fill(.white).frame(width: 2).offset(x: x - 1).shadow(radius: 1)
                Circle()
                    .fill(.white)
                    .frame(width: 34, height: 34)
                    .overlay(Image(systemName: "arrow.left.and.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent))
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                    .offset(x: x - 17, y: geo.size.height / 2 - 17)
                label(beforeLabel, filled: false).padding(12)
                label(afterLabel, filled: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                split = min(1, max(0, value.location.x / geo.size.width))
            })
        }
        .task(id: before) { beforeImage = await load(before) }
        .task(id: after) { afterImage = await load(after) }
        .accessibilityElement()
        .accessibilityLabel("Before and after comparison")
        .accessibilityValue("\(Int(split * 100)) percent before")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: split = min(1, split + 0.1)
            case .decrement: split = max(0, split - 0.1)
            @unknown default: break
            }
        }
    }

    private func image(_ image: NSImage?, _ size: CGSize) -> some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.primary.opacity(0.05)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func label(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(filled ? .white : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(filled ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(.regularMaterial), in: Capsule())
    }

    private func load(_ url: URL) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 1040, height: 540), scale: 1, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}

/// A QuickLook thumbnail that keeps its aspect ratio (unlike FileThumbnail, which fills).
struct QuickLookImage: View {
    let url: URL
    let size: CGSize
    @State private var image: NSImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            } else {
                Image(systemName: ToolIcon.symbol(for: FileKind.of(url)))
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityHidden(true)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: size, scale: displayScale, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                image = rep.nsImage
            }
        }
    }
}
