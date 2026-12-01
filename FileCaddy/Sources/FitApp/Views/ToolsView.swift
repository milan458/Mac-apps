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
    let isFree: Bool

    /// Every tool in registry order, with HEIC to JPG right after Convert Images.
    @MainActor static var all: [ToolCardItem] {
        var items: [ToolCardItem] = []
        for tool in ToolRegistry.all {
            let d = tool.descriptor
            items.append(ToolCardItem(id: d.id, name: d.name, summary: d.summary, category: d.categories.first ?? .files, isFree: d.isFree))
            if d.id == "convert-images", let s = ToolRegistry.shortcuts.first(where: { $0.id == "heic-to-jpg" }) {
                items.append(ToolCardItem(id: s.id, name: s.name, summary: "iPhone photos that open everywhere, with their dates kept.",
                                          category: .images, isFree: d.isFree))
            }
        }
        return items
    }
}

/// Tools coming in the next weekly drop (shown faded at the bottom of the Tools screen and on Home).
enum UpcomingTools {
    static let dropDate = "22 December"
    static let next: [(name: String, category: ToolCategory)] = [
        ("Screen Recording to MP4", .video), ("Burn in Subtitles", .video), ("Merge Videos", .video), ("Change Speed", .video),
        ("Redact PDF", .pdf), ("Fill & Flatten Forms", .pdf), ("Add Page Numbers", .pdf),
    ]
}

/// Tools: category tabs, recently used tools, and every tool as an illustrated card.
struct ToolsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: ToolCategory?

    private var items: [ToolCardItem] {
        let all = ToolCardItem.all
        if !model.searchText.isEmpty {
            let hits = model.search(model.searchText).map(\.id)
            return hits.compactMap { id in all.first { $0.id == id } }
        }
        guard let filter else { return all }
        return all.filter { $0.category == filter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                tabs
                header
                if items.isEmpty {
                    ContentUnavailableView.search(text: model.searchText)
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 232, maximum: 340), spacing: 14)], spacing: 14) {
                        ForEach(items) { item in
                            ToolCard(item: item, uses: model.history.count(forTool: ToolNames.toolID(for: item.id)))
                        }
                    }
                }
                if model.searchText.isEmpty && filter == nil { upcoming }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: 1500, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Tools")
    }

    private var tabs: some View {
        let all = ToolCardItem.all
        return HStack(spacing: 4) {
            CategoryTab(title: "All", count: all.count, category: nil, selected: filter == nil) { filter = nil }
            ForEach(ToolCategory.allCases, id: \.self) { c in
                let n = all.filter { $0.category == c }.count
                if n > 0 {
                    CategoryTab(title: c.title, count: n, category: c, selected: filter == c) { filter = c }
                }
            }
            Spacer(minLength: 12)
            let recents = model.preferences.recents.filter { ToolRegistry.tool(id: ToolNames.toolID(for: $0)) != nil }.prefix(3)
            if !recents.isEmpty {
                Text("Recent").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(recents), id: \.self) { id in
                    Button {
                        model.open(id)
                    } label: {
                        HStack(spacing: 6) {
                            KindIcon(symbol: ToolIcon.symbol(for: id), category: KindStyle.category(forTool: id), size: 18)
                            Text(ToolNames.name(for: id)).font(.caption)
                        }
                        .padding(.leading, 3)
                        .padding(.trailing, 10)
                        .padding(.vertical, 3)
                        .background(Theme.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.hairline))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(model.searchText.isEmpty ? (filter?.title ?? "All tools") : "Results for “\(model.searchText)”")
                .font(.system(size: 22, weight: .bold))
            Text(model.searchText.isEmpty
                 ? "\(ToolCardItem.all.count) tools today, 6–7 more every week, included. Drop files on a tool to start."
                 : "\(items.count) found")
                .foregroundStyle(.secondary)
        }
    }

    private var upcoming: some View {
        HStack(spacing: 10) {
            Text("Arriving \(UpcomingTools.dropDate)").fontWeight(.semibold)
            Text("· included").foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(UpcomingTools.next, id: \.name) { tool in
                        HStack(spacing: 6) {
                            KindIcon(symbol: ToolIcon.symbol(for: tool.category), category: tool.category, size: 18)
                            Text(tool.name).font(.caption)
                        }
                        .padding(.leading, 3)
                        .padding(.trailing, 10)
                        .padding(.vertical, 3)
                        .background(Theme.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.hairline))
                        .opacity(0.85)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// "Video 5" tab with the kind's icon; "All 23" without.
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
                Text("\(count)").monospacedDigit().foregroundStyle(selected ? .white.opacity(0.75) : .secondary)
            }
            .foregroundStyle(selected ? .white : .primary)
            .padding(.leading, category == nil || selected ? 12 : 5)
            .padding(.trailing, 12)
            .padding(.vertical, 5)
            .background(selected ? AnyShapeStyle(Color.primary.opacity(0.85)) : AnyShapeStyle(Color.clear), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// An illustrated tool card. Click to open the tool; drop files on it to open the tool with them.
struct ToolCard: View {
    @Environment(AppModel.self) private var model
    let item: ToolCardItem
    let uses: Int
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        Button {
            model.open(item.id)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    ToolIllustration(id: item.id, category: item.category)
                    if uses > 0 {
                        Text("\(uses)× used")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.regularMaterial, in: Capsule())
                            .padding(9)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        KindIcon(symbol: ToolIcon.symbol(for: item.id), category: item.category, size: 18)
                        Text(item.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        if item.isFree {
                            Text("Free").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.accent)
                        }
                    }
                    Text(item.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 14)
                .padding(.top, 11)
                .padding(.bottom, 13)
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(targeted || hovering ? Theme.accent : Theme.hairline, lineWidth: targeted ? 2.5 : (hovering ? 1.5 : 1))
            )
            .shadow(color: .black.opacity(hovering ? 0.08 : 0), radius: 10, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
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
