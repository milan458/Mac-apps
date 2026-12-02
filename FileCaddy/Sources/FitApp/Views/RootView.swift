import FitCore
import SwiftUI

/// The main window: Home, Tools and Files in the top bar, with search, the theme picker,
/// Settings and Open Files on the right. Files dropped anywhere on the window go to the model,
/// which sends them to the open tool or to the smart picker.
public struct RootView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        @Bindable var bindable = model
        DetailView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
            .toolbar { MainToolbar(model: model) }
            .searchable(text: $bindable.searchText, placement: .toolbar, prompt: "Search tools")
            .onChange(of: model.searchText) { _, text in
                if !text.isEmpty, model.route != .tools { model.route = .tools }
            }
            .tint(Theme.accent)
            .environment(model)
            .dropDestination(for: URL.self) { urls, _ in
                guard !urls.isEmpty else { return false }
                model.receive(urls)
                return true
            }
            .sheet(isPresented: $bindable.showingPurchase) {
                PurchaseSheet()
                    .environment(model)
                    .tint(Theme.accent)
            }
            .sheet(isPresented: Binding(get: { !model.preferences.hasSeenWelcome },
                                        set: { if !$0 { model.preferences.hasSeenWelcome = true } })) {
                WelcomeSheet()
                    .environment(model)
                    .tint(Theme.accent)
            }
            .alert("Activate FileCaddy on this Mac?",
                   isPresented: Binding(get: { model.pendingLicenseKey != nil }, set: { if !$0 { model.pendingLicenseKey = nil } })) {
                Button("Activate") { Task { await model.activatePendingKey() } }
                Button("Cancel", role: .cancel) { model.pendingLicenseKey = nil }
            } message: {
                Text("This uses the licence key ending \(String((model.pendingLicenseKey ?? "").suffix(4))) from your purchase.")
            }
            .alert(model.license.isLicensed ? "FileCaddy is activated" : "Couldn't activate",
                   isPresented: Binding(get: { model.licenseNotice != nil }, set: { if !$0 { model.licenseNotice = nil } })) {
                Button("OK") { model.licenseNotice = nil }
            } message: {
                Text(model.licenseNotice ?? "")
            }
            .task {
                ThemeStore.shared.applyAppearance()
                await model.license.refreshIfNeeded()
            }
            .frame(minWidth: 980, minHeight: 640)
    }
}

/// Top bar: back to all tools (on a tool screen), the Home · Tools · Files switch, and the actions.
struct MainToolbar: ToolbarContent {
    let model: AppModel

    var body: some ToolbarContent {
        if case .tool = model.route {
            ToolbarItem(placement: .navigation) {
                Button {
                    model.route = .tools
                } label: {
                    Label("All Tools", systemImage: "chevron.left")
                }
                .help("Back to all tools")
            }
        }
        ToolbarItem(placement: .principal) {
            Picker("Section", selection: Binding(get: { model.section }, set: { model.section = $0 })) {
                ForEach(AppModel.Section.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Home ⇧⌘H · Tools ⇧⌘T · Files ⇧⌘F")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if ThemeStore.shared.showsThemeButton {
                ThemeToolbarButton()
            }
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .help("Settings (⌘,)")
            Button {
                let urls = OpenPanel.chooseFiles()
                if !urls.isEmpty { model.receive(urls) }
            } label: {
                Text("Open Files…")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .help("Choose files or a folder (⌘O)")
        }
    }
}

/// Picks the screen for the current route.
struct DetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.route {
        case .home:
            HomeView()
        case .dropped:
            DroppedView()
        case .tools:
            ToolsView()
        case .files:
            FilesView()
        case .tool(let id):
            if let workspace = model.workspace(for: id) {
                ToolScreen(workspace: workspace)
                    .id(id)
            } else {
                ToolsView()
            }
        }
    }
}
