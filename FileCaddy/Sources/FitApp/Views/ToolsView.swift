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
        if id == "word-to-pdf", !files.allSatisfy({ ["docx", "doc", "docm", "dotx"].contains($0.pathExtension.lowercased()) }) { return false }
        if id == LargeCSVCenter.id {
            return !files.isEmpty && files.allSatisfy { LargeCSVCenter.extensions.contains($0.pathExtension.lowercased()) }
        }
        guard let tool = ToolRegistry.tool(id: ToolNames.toolID(for: id)) else { return false }
        return files.allSatisfy { tool.descriptor.accepts($0) }
    }

    /// Every tool in registry order, with HEIC to JPG right after Convert Images, Snip Screen
    /// (an action, not a file tool: clicking it starts a snip) and Optimise Copied Images right
    /// after Extract Text, Watched Folders after Zip & Unzip (the last two open Settings), and Open
    /// Large CSV (a viewer window) right after Split CSV.
    @MainActor static var all: [ToolCardItem] {
        var items: [ToolCardItem] = []
        for tool in ToolRegistry.all {
            let d = tool.descriptor
            items.append(ToolCardItem(id: d.id, name: d.name, summary: d.summary, category: d.categories.first ?? .files))
            if d.id == "convert-images", let s = ToolRegistry.shortcuts.first(where: { $0.id == "heic-to-jpg" }) {
                items.append(ToolCardItem(id: s.id, name: s.name, summary: "iPhone photos that open everywhere, with their dates kept.",
                                          category: .images))
            }
            if d.id == "convert-documents", let s = ToolRegistry.shortcuts.first(where: { $0.id == "word-to-pdf" }) {
                items.append(ToolCardItem(id: s.id, name: s.name, summary: "Word files (.docx and old .doc) as PDFs that look the same everywhere.",
                                          category: .pdf))
            }
            if d.id == "extract-text" {
                for feature in [SnipCenter.descriptor, ClipboardOptimiser.descriptor] {
                    items.append(ToolCardItem(id: feature.id, name: feature.name, summary: feature.summary, category: .images))
                }
            }
            if d.id == "screen-recording-to-mp4" {
                let record = RecordCenter.descriptor
                items.append(ToolCardItem(id: record.id, name: record.name, summary: record.summary, category: .video))
            }
            if d.id == "zip-unzip" {
                let watch = WatchCenter.descriptor
                items.append(ToolCardItem(id: watch.id, name: watch.name, summary: watch.summary, category: .files))
            }
            if d.id == "split-csv" {
                let viewer = LargeCSVCenter.descriptor
                items.append(ToolCardItem(id: viewer.id, name: viewer.name, summary: viewer.summary, category: .files))
            }
        }
        for feature in AppFeatures.descriptors where !items.contains(where: { $0.id == feature.id }) {
            items.append(ToolCardItem(id: feature.id, name: feature.name, summary: feature.summary, category: feature.categories.first ?? .files))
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

/// How the Tools screen orders tools.
enum ToolSort: String, CaseIterable, Identifiable {
    case mostUsed = "Most used", newest = "New", name = "A to Z"
    var id: String { rawValue }
}

/// Tools: kinds and jobs to filter by, two featured tools, then every tool in sections per kind,
/// each a row with its icon, a plain-words job, its formats and a star.
struct ToolsView: View {
    @Environment(AppModel.self) private var model
    @State private var sort: ToolSort = .mostUsed
    @State private var job: ToolJob?

    private var searching: Bool { !model.searchText.isEmpty }

    /// Every tool the current search, file filter and job chip allow.
    private var items: [ToolCardItem] {
        var list = ToolCardItem.all
        if searching {
            let all = list
            list = model.search(model.searchText).compactMap { hit in all.first { $0.id == hit.id } }
        } else if let job {
            list = list.filter { ToolCatalog.entry($0.id).jobs.contains(job) }
        }
        return model.toolFilterFiles.isEmpty ? list : list.filter { $0.takes(model.toolFilterFiles) }
    }

    private var title: String { searching ? "Results for “\(model.searchText)”" : "Tools" }

    private func detail(_ count: Int) -> String {
        if searching { return count == 1 ? "1 tool found" : "\(count) tools found" }
        if !model.toolFilterFiles.isEmpty { return count == 1 ? "1 tool can open this" : "\(count) tools can open this" }
        return "\(ToolCardItem.all.count) tools, every one runs on your Mac"
    }

    private func sorted(_ list: [ToolCardItem]) -> [ToolCardItem] {
        switch sort {
        case .name:
            return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .newest:
            let registry = ToolCardItem.all.map(\.id)
            func rank(_ id: String) -> (Int, Int) {
                (ToolCatalog.newest.firstIndex(of: id) ?? ToolCatalog.newest.count, -(registry.firstIndex(of: id) ?? 0))
            }
            return list.sorted { rank($0.id) < rank($1.id) }
        case .mostUsed:
            let runs = Dictionary(grouping: model.history.entries, by: \.toolID).mapValues(\.count)
            func runCount(_ id: String) -> Int { runs[ToolNames.toolID(for: id)] ?? 0 }
            return list.sorted { (runCount($1.id), ToolCatalog.popularityRank($0.id)) < (runCount($0.id), ToolCatalog.popularityRank($1.id)) }
        }
    }

    var body: some View {
        let items = items
        let browsing = !searching && job == nil && model.toolFilterFiles.isEmpty
        Workbench {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeading(title: title, detail: detail(items.count))
                if !searching { filters }
                GeometryReader { geo in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            if items.isEmpty {
                                empty
                            } else if searching {
                                grid(items)
                            } else {
                                if browsing && model.toolFilter == nil { banners(geo.size.width) }
                                sections(items, browsing: browsing)
                            }
                            if browsing && model.toolFilter == nil && !UpcomingTools.next.isEmpty { upcoming }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, WorkbenchLayout.bottom)
                        .frame(width: geo.size.width, alignment: .leading)
                    }
                    .scrollIndicators(.never)
                }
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

    // MARK: Filters

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    HStack(spacing: 6) { kindTabs }
                    Spacer(minLength: 0)
                    sortPicker
                }
                VStack(alignment: .leading, spacing: 10) {
                    ChipFlowLayout(spacing: 8) { kindTabs }
                    sortPicker
                }
            }
            ChipFlowLayout(spacing: 7) {
                ForEach(ToolJob.allCases) { j in
                    JobChip(title: j.rawValue, selected: job == j) { job = job == j ? nil : j }
                }
            }
        }
    }

    @ViewBuilder
    private var kindTabs: some View {
        let all = ToolCardItem.all
        KindPill(title: "All", count: all.count, category: nil, selected: model.toolFilter == nil) { model.toolFilter = nil }
        ForEach(ToolCategory.allCases, id: \.self) { kind in
            let count = all.filter { $0.category == kind }.count
            if count > 0 {
                KindPill(title: kind.title, count: count, category: kind, selected: model.toolFilter == kind) { model.toolFilter = kind }
            }
        }
    }

    private var sortPicker: some View {
        HStack(spacing: 2) {
            ForEach(ToolSort.allCases) { s in
                let on = s == sort
                Button { sort = s } label: {
                    Text(s.rawValue)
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
        .accessibilityLabel("Sort tools")
    }

    // MARK: Content

    private func banners(_ width: CGFloat) -> some View {
        let first = FeatureBanner(toolID: "fix-file-dates", headline: "Put photos back in the right order",
                                  pitch: "Uses the date each photo was taken.", file: "IMG_0412.JPG", change: "Jan 1 → Aug 14, 2024", done: "Fixed")
        let second = FeatureBanner(toolID: "extract-text", headline: "Copy text out of any screenshot",
                                   pitch: "Works offline, nothing is uploaded.", file: "Receipt.png", change: "214 words found", done: "Copied")
        return Group {
            if width >= 700 {
                HStack(spacing: 14) { first; second }
            } else {
                VStack(spacing: 14) { first; second }
            }
        }
    }

    @ViewBuilder
    private func sections(_ items: [ToolCardItem], browsing: Bool) -> some View {
        let kinds = model.toolFilter.map { [$0] } ?? ToolCategory.allCases
        ForEach(kinds, id: \.self) { kind in
            let tools = sorted(items.filter { $0.category == kind })
            if !tools.isEmpty {
                let limited = browsing && model.toolFilter == nil && tools.count > 6
                VStack(alignment: .leading, spacing: 12) {
                    ShelfTitle(title: kind.title, detail: sectionDetail(kind, count: tools.count), dot: KindStyle.color(kind)) {
                        if limited { SeeAllButton(title: "See all \(tools.count)") { model.toolFilter = kind } }
                    }
                    grid(limited ? Array(tools.prefix(6)) : tools)
                }
            }
        }
    }

    private func sectionDetail(_ kind: ToolCategory, count: Int) -> String {
        let words: String
        switch kind {
        case .video: words = "compress, convert, cut"
        case .audio: words = "convert, transcribe"
        case .images: words = "convert, clean up, cut out"
        case .pdf: words = "shrink, merge, sign"
        case .files: words = "rename, sort, check"
        }
        return "\(count == 1 ? "1 tool" : "\(count) tools") · \(words)"
    }

    private func grid(_ tools: [ToolCardItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
            ForEach(tools) { ToolRow(item: $0) }
        }
    }

    private var empty: some View {
        Group {
            if searching {
                ContentUnavailableView.search(text: model.searchText)
            } else {
                ContentUnavailableView("No tools here", systemImage: "wrench.and.screwdriver",
                                       description: Text(model.toolFilterFiles.isEmpty ? "No tool does this job for this kind of file." : "Nothing in this group opens that file."))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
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
                        CategoryArt(category: tool.category, size: 22)
                        Text(tool.name)
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 12)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.1), in: Capsule())
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassRow(radius: 20)
    }
}

/// "Video 12" with the kind's small icon; "All 51" without.
private struct KindPill: View {
    let title: String
    let count: Int
    let category: ToolCategory?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let category { CategoryArt(category: category, size: 24) }
                Text(title).fontWeight(.semibold)
                Text("\(count)").monospacedDigit().opacity(0.7)
            }
            .font(.system(size: 14))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(selected ? Color(hex: 0x1B2428) : .white)
            .padding(.leading, category == nil ? 14 : 7)
            .padding(.trailing, 12)
            .frame(height: 38)
            .background(Color.white.opacity(selected ? 1 : 0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.28)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// An outlined chip for a job: "Make it smaller".
struct JobChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(selected ? Color(hex: 0x1B2428) : .white)
                .padding(.horizontal, 13)
                .frame(height: 30)
                .background(Color.white.opacity(selected ? 1 : 0.06), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.34)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A featured tool on a tinted banner: big tilted icon off the corner and a little result window.
private struct FeatureBanner: View {
    @Environment(AppModel.self) private var model
    let toolID: String
    let headline: String
    let pitch: String
    let file: String
    let change: String
    let done: String
    @State private var targeted = false

    var body: some View {
        let category = KindStyle.category(forTool: toolID)
        GeometryReader { geo in
            let roomy = geo.size.width >= 420
            ZStack(alignment: .topLeading) {
                ToolArt(toolID: toolID, size: 150)
                    .rotationEffect(.degrees(-14))
                    .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                    .offset(x: 40, y: 46)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                if roomy {
                    ResultWindow(file: file, change: change, done: done)
                        .offset(x: geo.size.width - 178 - 14, y: 14)
                }
                VStack(alignment: .leading, spacing: 0) {
                    // The badge only when the whole name still fits beside it.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            toolName
                            if let badge = ToolCatalog.badge(toolID) { BadgePill(badge: badge, small: true) }
                        }
                        toolName
                    }
                    Text(headline).font(.system(size: 22, weight: .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                    Text(pitch).font(.system(size: 13)).foregroundStyle(.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 5)
                    Spacer(minLength: 10)
                    Button("Open tool") { model.open(toolID) }.buttonStyle(DarkButtonStyle())
                }
                .frame(width: roomy ? geo.size.width - 178 - 54 : geo.size.width * 0.62, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .padding(20)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .tintCard(category, radius: 22)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.95 : 0), lineWidth: 2.5))
        }
        .frame(height: 184)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(toolID, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
    }
}

extension FeatureBanner {
    fileprivate var toolName: some View {
        Text(ToolNames.name(for: toolID)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.quiet).lineLimit(1).fixedSize()
    }
}

/// One tool as a row on glass: icon (with its badge), name, what it does, formats, and a star.
/// Click to open; drop files on it to open it with them.
struct ToolRow: View {
    @Environment(AppModel.self) private var model
    let item: ToolCardItem
    @State private var hovering = false
    @State private var targeted = false
    @State private var textWidth: CGFloat = 0

    var body: some View {
        let entry = ToolCatalog.entry(item.id)
        Button {
            model.open(item.id, files: model.route == .tools ? model.toolFilterFiles : [])
        } label: {
            HStack(alignment: .center, spacing: 12) {
                ToolArt(toolID: item.id, size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    let name = Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                    let place = badgePlace(entry)
                    if let badge = entry.badge, place == .name {
                        HStack(spacing: 6) { name; BadgePill(badge: badge, small: true) }
                    } else {
                        name
                    }
                    Text(entry.job).font(.system(size: 12.5)).foregroundStyle(.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if !entry.formats.isEmpty {
                        let formats = Text(entry.formats).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        if let badge = entry.badge, place == .formats {
                            HStack(spacing: 6) { formats; BadgePill(badge: badge, small: true) }
                        } else {
                            formats
                        }
                    }
                }
                .padding(.trailing, 26)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 - 26 }
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(height: 92)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            StarButton(id: item.id, name: item.name).padding(.trailing, 4).padding(.top, 4)
        }
        .glassRow(radius: 18, highlighted: hovering || targeted)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.95 : 0), lineWidth: 2).allowsHitTesting(false))
        .onHover { hovering = $0 }
        .help(item.summary)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(item.id, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
        .contextMenu {
            Button(model.preferences.isFavourite(item.id) ? "Remove from Favourites" : "Add to Favourites") {
                model.preferences.toggleFavourite(item.id)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(item.name). \(entry.job)")
    }

    private enum BadgePlace { case name, formats, none }

    /// Beside the name when both fit, else after the formats, else left out, so no line gets cut short.
    private func badgePlace(_ entry: ToolCatalog.Entry) -> BadgePlace {
        guard let badge = entry.badge, textWidth > 0 else { return .name }
        func width(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width
        }
        let pill = width(badge.rawValue, 10, .bold) + 12 + 6
        if width(item.name, 14, .semibold) + pill <= textWidth { return .name }
        if !entry.formats.isEmpty, width(entry.formats, 11.5, .regular) + pill <= textWidth { return .formats }
        return .none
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
            guard !urls.isEmpty, !AppFeatures.contains(item.id) else { return false }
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
