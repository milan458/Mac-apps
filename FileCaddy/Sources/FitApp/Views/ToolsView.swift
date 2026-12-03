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

    /// Every tool in registry order, with HEIC to JPG right after Convert Images.
    @MainActor static var all: [ToolCardItem] {
        var items: [ToolCardItem] = []
        for tool in ToolRegistry.all {
            let d = tool.descriptor
            items.append(ToolCardItem(id: d.id, name: d.name, summary: d.summary, category: d.categories.first ?? .files))
            if d.id == "convert-images", let s = ToolRegistry.shortcuts.first(where: { $0.id == "heic-to-jpg" }) {
                items.append(ToolCardItem(id: s.id, name: s.name, summary: "iPhone photos that open everywhere, with their dates kept.",
                                          category: .images))
            }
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

/// Tools: every tool as an illustrated card, filtered by the sidebar's kinds or search.
struct ToolsView: View {
    @Environment(AppModel.self) private var model

    private var items: [ToolCardItem] {
        let all = ToolCardItem.all
        if !model.searchText.isEmpty {
            let hits = model.search(model.searchText).map(\.id)
            return hits.compactMap { id in all.first { $0.id == id } }
        }
        guard let filter = model.toolFilter else { return all }
        return all.filter { $0.category == filter }
    }

    var body: some View {
        let items = items
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(items.count)
                if items.isEmpty {
                    ContentUnavailableView.search(text: model.searchText)
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 340), spacing: 12)], spacing: 12) {
                        ForEach(items) { ToolCard(item: $0) }
                    }
                }
                if model.searchText.isEmpty && model.toolFilter == nil && !UpcomingTools.next.isEmpty { upcoming }
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Tools")
    }

    private func header(_ count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(model.searchText.isEmpty ? (model.toolFilter.map { "\($0.title) tools" } ?? "All tools") : "Results for “\(model.searchText)”")
                .font(.system(size: 26, weight: .bold))
                .lineLimit(1)
            Text(model.searchText.isEmpty ? "\(count) tools. Drop files on one to start." : "\(count) found")
                .foregroundStyle(.secondary)
            Spacer()
            if model.toolFilter != nil && model.searchText.isEmpty {
                Button("Show all") { model.toolFilter = nil }.buttonStyle(LinkButtonStyle())
            }
        }
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Arriving \(UpcomingTools.dropDate)").font(.system(size: 15, weight: .semibold))
                Text("Included in your licence").foregroundStyle(.secondary)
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
                Text("\(count)").monospacedDigit().foregroundStyle(selected ? AnyShapeStyle(Theme.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
            .foregroundStyle(selected ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
            .padding(.leading, category == nil ? 12 : 6)
            .padding(.trailing, 12)
            .frame(height: 30)
            .background(selected ? Theme.accent : Theme.card, in: Capsule())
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
    /// Home's small version: picture and name only.
    var compact = false
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous)
        let uses = model.history.count(forTool: ToolNames.toolID(for: item.id))
        Button {
            model.open(item.id)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ToolIllustration(id: item.id, category: item.category)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        KindIcon(symbol: ToolIcon.symbol(for: item.id), category: item.category, size: 20)
                        Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        if uses > 0 && !compact {
                            Text(uses == 1 ? "Used once" : "Used \(uses) times").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    if !compact {
                        Text(item.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(2, reservesSpace: true)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(.horizontal, compact ? 11 : 14)
                .padding(.top, 11)
                .padding(.bottom, 13)
            }
            .background(Theme.card)
            .clipShape(shape)
            .overlay(shape.strokeBorder(targeted || hovering ? Theme.accent : .clear, lineWidth: targeted ? 2.5 : 1.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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
