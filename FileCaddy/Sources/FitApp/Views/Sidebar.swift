import FitCore
import FitTools
import SwiftUI

/// The left pane: the Home · Tools · Files switch, search, kinds of tools, shortcuts to tools,
/// what's running and the latest files.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searching: Bool

    var body: some View {
        @Bindable var bindable = model
        VStack(alignment: .leading, spacing: 12) {
            header
            PillPicker(label: "Section",
                       items: AppModel.Section.allCases.map { ($0, $0.title) },
                       selection: Binding(get: { model.section }, set: { show($0) }))
            search($bindable.searchText)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    categories
                    toolLinks
                }
            }
            .scrollIndicators(.never)
            footer
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(width: 240)
        .frame(maxHeight: .infinity, alignment: .top)
        .pane()
        .onChange(of: model.searchText) { _, text in
            if !text.isEmpty, model.route != .tools { model.route = .tools }
        }
        .onChange(of: model.searchRequests) { searching = true }
    }

    private func show(_ section: AppModel.Section) {
        model.searchText = ""
        model.toolFilter = nil
        model.section = section
    }

    // MARK: Top

    /// Sits in the title bar row, to the right of the window's close, minimise and zoom buttons.
    private var header: some View {
        HStack(spacing: 0) {
            Spacer()
            if ThemeStore.shared.showsThemeButton { ThemeButton() }
            SettingsLink { Label("Settings", systemImage: "gearshape") }
                .buttonStyle(IconButtonStyle())
                .help("Settings (⌘,)")
            Button {
                let urls = OpenPanel.chooseFiles()
                if !urls.isEmpty { model.receive(urls) }
            } label: {
                Label("Open Files", systemImage: "plus")
            }
            .buttonStyle(IconButtonStyle())
            .help("Choose files or a folder (⌘O)")
        }
        .frame(height: 44)
        .padding(.trailing, -6)
        .padding(.bottom, -6)
    }

    private func search(_ text: Binding<String>) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search tools", text: text, prompt: Text("Search \(ToolCardItem.all.count) tools"))
                .textFieldStyle(.plain)
                .focused($searching)
                .onExitCommand { text.wrappedValue = "" }
                .onSubmit { if let first = model.search(model.searchText).first { openHit(first) } }
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(searching ? Theme.accent : .clear, lineWidth: 1.5))
        .help("Search tools (⌘F)")
    }

    private func openHit(_ hit: ToolHit) {
        model.searchText = ""
        model.open(hit)
    }

    // MARK: Kinds and tools

    /// The kind that is highlighted: the open tool's, or the one filtering the Tools screen.
    private var currentCategory: ToolCategory? {
        switch model.route {
        case .tool(let id): return KindStyle.category(forTool: id)
        case .tools: return model.searchText.isEmpty ? model.toolFilter : nil
        default: return nil
        }
    }

    private var categories: some View {
        let all = ToolCardItem.all
        return VStack(spacing: 2) {
            ForEach(ToolCategory.allCases, id: \.self) { category in
                let count = all.filter { $0.category == category }.count
                if count > 0 {
                    SidebarRow(selected: currentCategory == category) {
                        model.searchText = ""
                        model.toolFilter = category
                        model.route = .tools
                    } label: {
                        KindIcon(symbol: ToolIcon.symbol(for: category), category: category, size: 22)
                        Text(category.title)
                        Spacer()
                        Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .accessibilityLabel("\(category.title) tools, \(count)")
                }
            }
        }
    }

    /// On a tool: its neighbours. Elsewhere: what's used most recently, then favourites.
    private var links: (title: String, ids: [String]) {
        if case .tool(let id) = model.route {
            let category = KindStyle.category(forTool: id)
            return ("\(category == .images ? "Image" : category == .files ? "File" : category.title) tools", ToolCardItem.all.filter { $0.category == category }.map(\.id))
        }
        var seen = Set<String>()
        let ids = (model.preferences.recents + model.preferences.favourites)
            .filter { ToolRegistry.tool(id: ToolNames.toolID(for: $0)) != nil && seen.insert($0).inserted }
        return (model.preferences.recents.isEmpty ? "Favourites" : "Often used", Array(ids.prefix(6)))
    }

    @ViewBuilder
    private var toolLinks: some View {
        let list = links
        if !list.ids.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(list.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.bottom, 4)
                ForEach(list.ids, id: \.self) { id in
                    let selected = model.route == .tool(id)
                    SidebarRow(selected: selected) { model.open(id) } label: {
                        Text(ToolNames.name(for: id)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    // MARK: Bottom

    @ViewBuilder
    private var footer: some View {
        let active = model.jobs.activeItems
        if let first = active.first {
            Button { model.route = .tool(first.session.tool.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(active.count == 1 ? "Working on 1 file" : "Working on \(active.count) files").fontWeight(.semibold)
                        Spacer()
                        Text("\(Int(first.session.overallProgress * 100))%").monospacedDigit()
                    }
                    ProgressView(value: first.session.overallProgress).tint(Theme.accent)
                    Text(first.session.tool.name).font(.caption).foregroundStyle(.secondary)
                }
                .tile(padding: 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show this job")
        }
        let recent = Array(model.history.entries.prefix(2))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Recent files").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 4)
                ForEach(recent) { entry in
                    Button {
                        model.selectedEntry = entry.id
                        model.route = .files
                    } label: {
                        HStack(spacing: 10) {
                            if let url = entry.primaryURL { FileThumbnail(url: url, size: CGSize(width: 42, height: 30)) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                Text(SizeText.change(entry)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// "33.8 MB to 9.3 MB", or why there's only one size.
enum SizeText {
    static func change(_ entry: HistoryEntry) -> String {
        if entry.skipped { return "Already optimised" }
        if entry.inputBytes > 0 && entry.outputBytes > 0 {
            return "\(ByteSize.format(entry.inputBytes)) to \(ByteSize.format(entry.outputBytes))"
        }
        return entry.toolName
    }
}

private struct SidebarRow<Label: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) { label }
                .fontWeight(selected ? .semibold : .regular)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(selected ? Theme.mint : Color.primary.opacity(hovering ? 0.05 : 0),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
