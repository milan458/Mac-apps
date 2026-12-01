import FitCore
import FitTools
import SwiftUI

/// What a sidebar row stands for. Favourites and Recent rows get their own cases so the row
/// the user clicked stays highlighted, even though it opens the same tool as its category row.
enum SidebarItem: Hashable {
    case home
    case favourite(String)
    case recent(String)
    case tool(String)
    case search(String)

    var toolID: String? {
        switch self {
        case .home: return nil
        case .favourite(let id), .recent(let id), .tool(let id), .search(let id): return id
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var searchFocused: Bool
    @State private var expanded: Set<ToolCategory> = [.video]
    @State private var lastClicked: SidebarItem?

    var body: some View {
        @Bindable var bindable = model
        List(selection: selection) {
            if model.searchText.isEmpty {
                browseSections
            } else {
                searchSection
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            TextField("Search tools", text: $bindable.searchText, prompt: Text("Search tools"))
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onSubmit(openFirstResult)
                .onExitCommand { model.searchText = "" }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .accessibilityLabel("Search tools")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LicenseBox()
                .padding(10)
        }
        .task {
            searchFocused = true
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var browseSections: some View {
        Label("Home", systemImage: "house")
            .tag(SidebarItem.home)

        let favourites = model.preferences.favourites.filter { ToolRegistry.tool(id: $0) != nil }
        if !favourites.isEmpty {
            Section("Favourites") {
                ForEach(favourites, id: \.self) { id in
                    row(id: id).tag(SidebarItem.favourite(id))
                }
            }
        }

        let recents = model.preferences.recents.filter { ToolRegistry.tool(id: $0) != nil }
        if !recents.isEmpty {
            Section("Recent") {
                ForEach(recents, id: \.self) { id in
                    row(id: id).tag(SidebarItem.recent(id))
                }
            }
        }

        ForEach(ToolCategory.allCases, id: \.self) { category in
            let tools = ToolRegistry.tools(in: category)
            if !tools.isEmpty {
                Section(isExpanded: expandedBinding(category)) {
                    ForEach(tools) { tool in
                        row(id: tool.id).tag(SidebarItem.tool(tool.id))
                    }
                } header: {
                    Label(category.title, systemImage: ToolIcon.symbol(for: category))
                }
            }
        }
    }

    @ViewBuilder
    private var searchSection: some View {
        let hits = model.search(model.searchText)
        Section("Results") {
            if hits.isEmpty {
                Text("No tool matches “\(model.searchText)”")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(hits) { hit in
                    row(id: hit.id).tag(SidebarItem.search(hit.id))
                }
            }
        }
    }

    private func row(id: String) -> some View {
        HStack(spacing: 6) {
            Label(ToolNames.name(for: id), systemImage: ToolIcon.symbol(for: id))
            Spacer(minLength: 4)
            if ToolNames.isFree(id) { FreeBadge() }
        }
        .contextMenu {
            if model.preferences.isFavourite(id) {
                Button("Remove from Favourites") { model.preferences.toggleFavourite(id) }
            } else {
                Button("Add to Favourites") { model.preferences.toggleFavourite(id) }
            }
        }
    }

    // MARK: Selection ↔ route

    private var selection: Binding<SidebarItem?> {
        Binding(
            get: {
                if let last = lastClicked, route(for: last) == model.route { return last }
                switch model.route {
                case .home: return .home
                case .tool(let id): return .tool(id)
                case .dropped: return nil
                }
            },
            set: { item in
                lastClicked = item
                guard let item else { return }
                navigate(to: item)
            }
        )
    }

    private func route(for item: SidebarItem) -> AppModel.Route {
        guard let id = item.toolID else { return .home }
        return .tool(ToolNames.toolID(for: id))
    }

    private func navigate(to item: SidebarItem) {
        guard let id = item.toolID else {
            model.route = .home
            return
        }
        // Only re-open (and re-apply a shortcut's preset) when it's a different screen.
        if model.route != route(for: item) || ToolRegistry.shortcuts.contains(where: { $0.id == id }) {
            model.open(id)
        }
        if case .tool(let toolID) = route(for: item),
           let category = ToolRegistry.tool(id: toolID)?.descriptor.categories.first {
            expanded.insert(category)
        }
        if case .search = item { model.searchText = "" }
    }

    private func expandedBinding(_ category: ToolCategory) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(category) },
            set: { open in
                if open { expanded.insert(category) } else { expanded.remove(category) }
            }
        )
    }

    private func openFirstResult() {
        guard let first = model.search(model.searchText).first else { return }
        model.open(first)
        model.searchText = ""
        lastClicked = nil
    }
}

/// Trial or licence status at the bottom of the sidebar. Never modal.
struct LicenseBox: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch model.license.state {
        case .licensed:
            EmptyView()
        case .trial(let daysLeft):
            box(title: "Free trial · \(daysLeft) day\(daysLeft == 1 ? "" : "s") left",
                text: "Every tool is unlocked. Five stay free forever after.")
        case .trialEnded:
            box(title: "Trial ended",
                text: "The five free tools keep working. Unlock the rest once, no subscription.")
        }
    }

    private func box(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold))
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Buy FileCaddy · $19 once") { openURL(Links.buy) }
                .buttonStyle(.link)
                .font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
    }
}
