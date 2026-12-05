import AppKit
import FitCore
import FitTools
import SwiftUI

/// One card on the Tools screen: a tool, or a shortcut such as HEIC to JPG.
struct ToolCardItem: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let category: ToolCategory

    /// Whether the tool can open all of these files. HEIC to JPG only takes iPhone photos.
    @MainActor func takes(_ files: [URL]) -> Bool {
        if id == "heic-to-jpg", !files.allSatisfy({ ["heic", "heif"].contains($0.pathExtension.lowercased()) }) { return false }
        guard let tool = ToolRegistry.tool(id: ToolNames.toolID(for: id)) else { return false }
        return files.allSatisfy { tool.descriptor.accepts($0) }
    }

    /// Every tool in registry order, with HEIC to JPG right after Convert Images and Snip Screen
    /// (an action, not a file tool: clicking it starts a snip) right after Extract Text.
    @MainActor static var all: [ToolCardItem] {
        var items: [ToolCardItem] = []
        for tool in ToolRegistry.all {
            let d = tool.descriptor
            items.append(ToolCardItem(id: d.id, name: d.name, summary: d.summary, category: d.categories.first ?? .files))
            if d.id == "convert-images", let s = ToolRegistry.shortcuts.first(where: { $0.id == "heic-to-jpg" }) {
                items.append(ToolCardItem(id: s.id, name: s.name, summary: "iPhone photos that open everywhere, with their dates kept.",
                                          category: .images))
            }
            if d.id == "extract-text" {
                let snip = SnipCenter.descriptor
                items.append(ToolCardItem(id: snip.id, name: snip.name, summary: snip.summary, category: .images))
            }
        }
        if !items.contains(where: { $0.id == SnipCenter.id }) {
            let snip = SnipCenter.descriptor
            items.append(ToolCardItem(id: snip.id, name: snip.name, summary: snip.summary, category: .images))
        }
        return items
    }
}

/// Tools coming in the next weekly drop (shown faded at the bottom of the Tools screen and on Home).
enum UpcomingTools {
    static let dropDate = "22 December"
    /// Planned tools that aren't in the app yet, so a tool that has shipped drops off by itself.
    @MainActor static var next: [(name: String, category: ToolCategory)] {
        let shipped = Set(ToolRegistry.all.map(\.descriptor.name))
        return planned.filter { !shipped.contains($0.name) }
    }
    private static let planned: [(name: String, category: ToolCategory)] = [
        ("Screen Recording to MP4", .video), ("Burn in Subtitles", .video), ("Merge Videos", .video), ("Change Speed", .video),
        ("Redact PDF", .pdf), ("Fill & Flatten Forms", .pdf), ("Add Page Numbers", .pdf),
    ]
}

/// Tools: every tool as a picture card with a star. Filter by kind, by name, or by dropping a file.
struct ToolsView: View {
    @Environment(AppModel.self) private var model

    private var items: [ToolCardItem] {
        var list = ToolCardItem.all
        if !model.searchText.isEmpty {
            let all = list
            list = model.search(model.searchText).compactMap { hit in all.first { $0.id == hit.id } }
        } else if let filter = model.toolFilter {
            list = list.filter { $0.category == filter }
        }
        return model.toolFilterFiles.isEmpty ? list : list.filter { $0.takes(model.toolFilterFiles) }
    }

    private var title: String {
        if !model.searchText.isEmpty { return "Results for “\(model.searchText)”" }
        return "Tools"
    }

    private func detail(_ count: Int) -> String {
        if !model.searchText.isEmpty { return count == 1 ? "1 tool found" : "\(count) tools found" }
        if !model.toolFilterFiles.isEmpty { return count == 1 ? "1 tool can open this" : "\(count) tools can open this" }
        return "Click a star to keep a tool in Favourites."
    }

    var body: some View {
        let items = items
        Workbench {
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeading(title: title, detail: detail(items.count))
                if model.searchText.isEmpty { kinds }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if items.isEmpty {
                            Group {
                                if model.searchText.isEmpty {
                                    ContentUnavailableView("No tools here", systemImage: "wrench.and.screwdriver",
                                                           description: Text("Nothing in this group opens that file."))
                                } else {
                                    ContentUnavailableView.search(text: model.searchText)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 240)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 176, maximum: 340), spacing: 12)], spacing: 12) {
                                ForEach(items) { ToolCard(item: $0) }
                            }
                        }
                        if model.searchText.isEmpty && model.toolFilter == nil && model.toolFilterFiles.isEmpty && !UpcomingTools.next.isEmpty { upcoming }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, WorkbenchLayout.bottom)
                }
                .scrollIndicators(.never)
                .padding(.bottom, -WorkbenchLayout.bottom)
            }
        } side: {
            SidePanel {
                FavouritesPanel()
                DropFilter()
            }
        }
        .navigationTitle("Tools")
    }

    private var kinds: some View {
        let all = ToolCardItem.all
        return ChipFlowLayout(spacing: 8) {
            pill("All", all.count, model.toolFilter == nil) { model.toolFilter = nil }
            ForEach(ToolCategory.allCases, id: \.self) { kind in
                let count = all.filter { $0.category == kind }.count
                if count > 0 { pill(kind.title, count, model.toolFilter == kind) { model.toolFilter = kind } }
            }
        }
    }

    private func pill(_ title: String, _ count: Int, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).fontWeight(.semibold)
                Text("\(count)").monospacedDigit()
            }
            .font(.system(size: 14))
            .foregroundStyle(on ? Color(hex: 0x1B2428) : .white)
            .padding(.horizontal, 16)
            .frame(height: 38)
            .background(Color.white.opacity(on ? 1 : 0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0 : 0.3)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Arriving \(UpcomingTools.dropDate)").font(.system(size: 15, weight: .semibold))
                Text("Included in your licence").foregroundStyle(.quiet)
            }
            ChipFlowLayout(spacing: 8) {
                ForEach(UpcomingTools.next, id: \.name) { tool in
                    HStack(spacing: 7) {
                        KindIcon(symbol: ToolIcon.symbol(for: tool.category), category: tool.category, size: 20)
                        Text(tool.name)
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 12)
                    .padding(.vertical, 5)
                    .background(Theme.field, in: Capsule())
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pane()
    }
}

/// "Video 5" filter with the kind's icon; "All 23" without.
struct CategoryTab: View {
    let title: String
    let count: Int
    let category: ToolCategory?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let category {
                    KindIcon(symbol: ToolIcon.symbol(for: category), category: category, size: 20)
                }
                Text(title).fontWeight(.medium)
                Text("\(count)").monospacedDigit().foregroundStyle(selected ? AnyShapeStyle(Theme.onAccent.opacity(0.8)) : AnyShapeStyle(.quiet))
            }
            .foregroundStyle(selected ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
            .padding(.leading, category == nil ? 12 : 6)
            .padding(.trailing, 12)
            .frame(height: 30)
            .background(selected ? Theme.accent : Theme.field, in: Capsule())
            .glassRim(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The scrolling right side of Home and Tools, with the newest files at the bottom.
struct SidePanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content
                    Spacer(minLength: 4)
                    LatestFilesList()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
            }
            .scrollIndicators(.never)
        }
    }
}

/// Drop a file here and only the tools that can open it stay. Opening one brings the file along.
private struct DropFilter: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    var body: some View {
        let files = model.toolFilterFiles
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(files.isEmpty ? "Drop files to filter" : "Showing tools for").font(.system(size: 16, weight: .semibold))
                Spacer()
                if !files.isEmpty { Button("Clear") { model.toolFilterFiles = [] }.buttonStyle(LinkButtonStyle()) }
            }
            Text(files.isEmpty ? "Drop a file here and only the tools that can open it stay." : files.count == 1 ? files[0].lastPathComponent : FileSummary.describe(files))
                .foregroundStyle(.quiet)
                .lineLimit(files.isEmpty ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                let urls = OpenPanel.chooseFiles()
                if !urls.isEmpty { take(urls) }
            } label: {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 24, weight: .light))
                    .frame(maxWidth: .infinity, minHeight: 74)
                    .background(Color.white.opacity(targeted ? 0.25 : 0), in: shape)
                    .overlay(shape.strokeBorder(.white.opacity(targeted ? 1 : 0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose files to filter the tools")
        }
        .padding(14)
        .pane(radius: 20)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            take(urls)
            return true
        } isTargeted: { targeted = $0 }
    }

    private func take(_ urls: [URL]) {
        model.searchText = ""
        model.toolFilter = nil
        model.toolFilterFiles = FileIntake.expand(urls)
    }
}

/// A tool's picture, name and star. Click to open the tool; drop files on it to open it with them.
struct ToolCard: View {
    @Environment(AppModel.self) private var model
    let item: ToolCardItem
    @State private var hovering = false
    @State private var targeted = false

    static let labelHeight: CGFloat = 40

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button {
            model.open(item.id, files: model.route == .tools ? model.toolFilterFiles : [])
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ToolIllustration(id: item.id, category: item.category)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(item.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.68)
                    .padding(.leading, 6)
                    .padding(.trailing, 32)
                    .frame(maxWidth: .infinity, minHeight: Self.labelHeight - 6, alignment: .leading)
            }
            .padding([.horizontal, .top], 7)
            .padding(.bottom, 6)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            StarButton(id: item.id, name: item.name).padding(.trailing, 7).padding(.bottom, 8)
        }
        .card()
        .overlay(shape.strokeBorder(targeted || hovering ? Theme.accent : .clear, lineWidth: targeted ? 2.5 : 1.5).allowsHitTesting(false))
        .onHover { hovering = $0 }
        .help(item.summary)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty, item.id != SnipCenter.id else { return false }
            model.open(item.id, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button(model.preferences.isFavourite(item.id) ? "Remove from Favourites" : "Add to Favourites") {
                model.preferences.toggleFavourite(item.id)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(item.name). \(item.summary)")
    }
}

/// The drawn picture for a tool (light and dark versions in the asset catalog), or a big icon if there isn't one.
struct ToolIllustration: View {
    let id: String
    let category: ToolCategory

    var body: some View {
        Group {
            if Bundle.module.image(forResource: "tool-\(id)") != nil {
                Image("tool-\(id)", bundle: .module)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(260.0 / 140.0, contentMode: .fit)
            } else {
                ZStack {
                    KindStyle.soft(category)
                    KindIcon(symbol: ToolIcon.symbol(for: id), category: category, size: 56)
                }
                .aspectRatio(260.0 / 140.0, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
    }
}
