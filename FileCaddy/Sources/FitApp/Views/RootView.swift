import FitCore
import SwiftUI

/// The main window: one sheet of clear glass with the current screen and the nav bar on the right. Files dropped anywhere
/// on the window go to the model, which sends them to the open tool or to the smart picker.
public struct RootView: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        @Bindable var bindable = model
        HStack(spacing: 0) {
            DetailView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) {
                    if model.route == .home || model.route == .tools {
                        // In the logo row on Home, level with the heading on Tools.
                        SearchField()
                            .padding(.top, model.route == .home ? SearchField.homeTop : WorkbenchLayout.top + (ScreenHeading.height - 40) / 2)
                            .padding(.trailing, WorkbenchLayout.sideWidth + WorkbenchLayout.trailing)
                    }
                }
            NavRail()
        }
            // Cards for Watched Folders and Optimise Copied Images open Settings › Automatic.
            .onChange(of: model.settingsRequests) { openSettings() }
            .onChange(of: model.searchRequests) {
                guard model.route != .home, model.route != .tools else { return }
                model.wantsSearch = true
                model.route = .tools
            }
            .onGlass()
            .background(GlassBackdrop(clear: true))
            .background(WindowButtons())
            .background(TranslationHostView())
            .ignoresSafeArea(edges: .top)
            .font(.system(size: 13))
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
            .frame(minWidth: 1080, minHeight: 680)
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
