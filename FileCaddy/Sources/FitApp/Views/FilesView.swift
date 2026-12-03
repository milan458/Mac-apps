import AppKit
import FitCore
import QuickLookThumbnailing
import SwiftUI

/// Files: everything FileCaddy made recently. The selected file is large in the centre with its
/// details on the right; cards grouped by day sit below. Filters by kind and two smart lists.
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
                    Button("Turn On") { model.history.isEnabled = true }.buttonStyle(PrimaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pane()
            } else if model.history.entries.isEmpty {
                ContentUnavailableView {
                    Label("No files yet", systemImage: "clock")
                } description: {
                    Text("Files you make with FileCaddy show up here for \(model.history.retentionDays) days: names, sizes and places only, kept on this Mac.")
                } actions: {
                    Button("Browse Tools") { model.route = .tools }.buttonStyle(PrimaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pane()
            } else {
                let entry = selected
                Workbench {
                    VStack(alignment: .leading, spacing: 12) {
                        if let entry {
                            FilePreview(entry: entry)
                                .id(entry.id)
                                .frame(minHeight: 200, idealHeight: 340, maxHeight: 380)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous))
                        }
                        filters
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                let groups = DayGroup.group(filtered)
                                if groups.isEmpty {
                                    Text("Nothing matches these filters.").foregroundStyle(.secondary).padding(.top, 20)
                                }
                                ForEach(groups) { group in
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        Text(group.title).font(.system(size: 15, weight: .semibold))
                                        Text(group.meta).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                    .padding(.horizontal, 6)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 280), spacing: 10)], spacing: 10) {
                                        ForEach(group.entries) { e in
                                            FileCard(entry: e, selected: e.id == entry?.id) { model.selectedEntry = e.id }
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(2)
                        }
                    }
                } side: {
                    if let entry {
                        FileDetails(entry: entry)
                    } else {
                        Text("Choose a file to see its details.").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Files")
    }

    private var filters: some View {
        let entries = model.history.entries
        return ChipFlowLayout(spacing: 6) {
            CategoryTab(title: "All", count: entries.count, category: nil, selected: kind == nil) { kind = nil }
            ForEach(ToolCategory.allCases, id: \.self) { c in
                let n = entries.filter { $0.category == c }.count
                if n > 0 { CategoryTab(title: c.title, count: n, category: c, selected: kind == c) { kind = c } }
            }
            ForEach(Smart.allCases) { s in
                Button {
                    smart = smart == s ? nil : s
                } label: {
                    Text(s.rawValue)
                        .fontWeight(smart == s ? .semibold : .regular)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(smart == s ? Theme.mint : .clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(smart == s ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.2))))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(smart == s ? .isSelected : [])
            }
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
        return saved > 0 ? "\(files), \(ByteSize.format(saved)) saved" : files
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
                .frame(height: 104)
                .clipped()
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        Text("\(entry.toolName), \(entry.date.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    SizeBars(entry: entry)
                }
                .padding(.horizontal, 13)
                .padding(.top, 11)
                .padding(.bottom, 13)
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 2)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous))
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

/// The selected file, large: a before/after comparison for images, a preview for everything else.
private struct FilePreview: View {
    let entry: HistoryEntry

    var body: some View {
        let before = entry.inputs.first { FileManager.default.fileExists(atPath: $0.path) }
        let after = entry.outputs.first { FileManager.default.fileExists(atPath: $0.path) }
        if entry.kind == .image, let before, let after {
            CompareSlider(before: before, after: after, beforeLabel: "Before, \(ByteSize.format(entry.inputBytes))",
                          afterLabel: "After, \(ByteSize.format(entry.outputBytes))")
        } else if let url = after ?? before {
            StageBackground(url: url)
        } else {
            ZStack {
                Rectangle().fill(Theme.stage)
                VStack(spacing: 8) {
                    Image(systemName: "questionmark.folder").font(.system(size: 36, weight: .light))
                    Text("This file was moved or deleted.")
                }
                .foregroundStyle(.white)
            }
        }
    }
}

/// The right pane: what happened to the selected file and what to do with it next.
private struct FileDetails: View {
    @Environment(AppModel.self) private var model
    let entry: HistoryEntry

    private var existingInputs: [URL] { entry.inputs.filter { FileManager.default.fileExists(atPath: $0.path) } }
    private var existingOutputs: [URL] { entry.outputs.filter { FileManager.default.fileExists(atPath: $0.path) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        KindIcon(symbol: ToolIcon.symbol(for: entry.kind), category: entry.category, size: 30)
                        Text(entry.title).font(.system(size: 16, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.skipped || entry.outputBytes == 0 ? "Size" : "Now").foregroundStyle(.secondary)
                        BigNumber(text: ByteSize.format(entry.outputBytes > 0 ? entry.outputBytes : entry.inputBytes), size: 46)
                    }
                    if let fraction = entry.savedFraction, fraction > 0 {
                        HStack(alignment: .top, spacing: 26) {
                            stat("Was", ByteSize.format(entry.inputBytes))
                            stat("Smaller by", "\(Int((fraction * 100).rounded()))%")
                        }
                    }
                    VStack(spacing: 10) {
                        Divider()
                        row("Tool", entry.toolName)
                        if let label = entry.settingsLabel { row("Settings", label.plainText) }
                        row("Made", entry.date.formatted(date: .abbreviated, time: .shortened))
                        if let url = entry.primaryURL { row("Folder", (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath) }
                    }
                    Text(note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
            }
            Divider().padding(.horizontal, 18)
            VStack(alignment: .leading, spacing: 10) {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(existingOutputs.isEmpty ? existingInputs : existingOutputs)
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .disabled(existingOutputs.isEmpty && existingInputs.isEmpty)
                HStack {
                    Button("Run Again") { model.open(entry.toolID, files: existingInputs) }
                        .disabled(existingInputs.isEmpty)
                        .help("Opens \(entry.toolName) with the original files")
                    Button("Use Another Tool…") { model.receive(existingOutputs) }
                        .disabled(existingOutputs.isEmpty)
                }
                .controlSize(.large)
                Button("Remove from List") { model.history.remove(entry.id) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Only removes it from this list. The file stays where it is.")
            }
            .padding(18)
        }
    }

    private var note: String {
        if entry.skipped { return "This file was already as small as it gets, so FileCaddy kept the original and made nothing new." }
        guard let input = entry.inputs.first else { return "" }
        let start = existingOutputs.isEmpty ? "The new file was moved or deleted. " : ""
        return FileManager.default.fileExists(atPath: input.path)
            ? start + "The original is still there, untouched."
            : start + "The original has since been moved or deleted."
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(2).multilineTextAlignment(.trailing).truncationMode(.middle)
        }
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
            .foregroundStyle(filled ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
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
