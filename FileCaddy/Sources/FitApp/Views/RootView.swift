import FitCore
import SwiftUI

/// The main window: sidebar + detail. Files dropped anywhere on the window go to the model,
/// which sends them to the open tool or to the smart picker.
public struct RootView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        @Bindable var bindable = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
        } detail: {
            DetailView()
                .background(GlassBackdrop())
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
        .task {
            await model.license.refreshIfNeeded()
        }
        .frame(minWidth: 860, minHeight: 560)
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
        case .tool(let id):
            if let workspace = model.workspace(for: id) {
                ToolScreen(workspace: workspace)
                    .id(id)
            } else {
                HomeView()
            }
        }
    }
}
