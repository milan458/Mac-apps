import FitCore
import SwiftUI

/// The main window: the sidebar on the left and the current screen beside it. Files dropped anywhere
/// on the window go to the model, which sends them to the open tool or to the smart picker.
public struct RootView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        @Bindable var bindable = model
        HStack(spacing: Theme.gap) {
            Sidebar()
            DetailView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
            .padding(Theme.gap)
            .background(GlassBackdrop())
            .background(WindowButtons())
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
