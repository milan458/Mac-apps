import FitCore
import FitTools
import SwiftUI

/// The bar down the right edge: Home, Tools and Files at the top; opening files, the theme and
/// Settings at the bottom.
struct NavRail: View {
    static let width: CGFloat = 90
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            ForEach(AppModel.Section.allCases) { section in
                let on = model.section == section
                Button { show(section) } label: { RailLabel(title: section.title, symbol: section.symbol, selected: on) }
                    .modifier(RailHover(selected: on))
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
            RunningBadge()
            Button {
                let urls = OpenPanel.chooseFiles()
                if !urls.isEmpty { model.receive(urls) }
            } label: { RailLabel(title: "Open", symbol: "plus") }
                .modifier(RailHover())
                .help("Choose files or a folder (⌘O)")
            if ThemeStore.shared.showsThemeButton { ThemeButton() }
            SettingsLink { RailLabel(title: "Settings", symbol: "gearshape") }
                .modifier(RailHover())
                .help("Settings (⌘,)")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 18)
        .frame(width: NavRail.width)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(0.26))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Main navigation")
    }

    private func show(_ section: AppModel.Section) {
        model.searchText = ""
        model.toolFilter = nil
        model.section = section
    }
}

extension AppModel.Section {
    var symbol: String {
        switch self {
        case .home: "house"
        case .tools: "square.grid.2x2"
        case .files: "clock"
        }
    }
}

struct RailLabel: View {
    let title: String
    let symbol: String
    var selected = false

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(height: 22).accessibilityHidden(true)
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(selected ? Color(hex: 0x1B2428) : .white)
        .frame(width: 70, height: 60)
        .contentShape(Rectangle())
    }
}

/// The nav bar's selected and hover fill. Outside the button, so it never gets in the way of clicks.
struct RailHover: ViewModifier {
    var selected = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(selected ? 1 : hovering ? 0.14 : 0))
                    .allowsHitTesting(false)
            }
            .onHover { hovering = $0 }
    }
}

/// How far the running job is. Click it to see the job.
private struct RunningBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let active = model.jobs.activeItems
        if let first = active.first {
            let progress = first.session.overallProgress
            Button { model.route = .tool(first.session.tool.id) } label: {
                VStack(spacing: 5) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 3)
                        Circle().trim(from: 0, to: progress).stroke(Theme.stageGreen, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 22, height: 22)
                    Text("\(Int(progress * 100))%").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
                .frame(width: 70, height: 60)
                .contentShape(Rectangle())
            }
            .help("Working on \(active.count == 1 ? "1 file" : "\(active.count) files"). Show this job")
            .accessibilityLabel("Working, \(Int(progress * 100)) percent. Show this job")
        }
    }
}

/// The logo and the app's name, level with the window's own buttons, on every screen.
struct TitleRow<Accessory: View>: View {
    @ViewBuilder var accessory: Accessory
    @State private var fullScreen = false

    var body: some View {
        HStack(spacing: 9) {
            Image("app-logo", bundle: .module).resizable().interpolation(.high).frame(width: 32, height: 32).accessibilityHidden(true)
            Text("FileCaddy").font(.system(size: 17, weight: .semibold)).lineLimit(1).fixedSize()
            Spacer(minLength: 0)
            accessory
        }
        // Room for close, minimise and zoom, which are gone in full screen.
        .padding(.leading, fullScreen ? 0 : 68)
        .frame(height: WindowButtons.rowHeight)
        .padding(.top, Theme.gap)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in fullScreen = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in fullScreen = false }
    }
}

/// A screen's name and one line about it. Leaves room for the search field on Home and Tools.
struct ScreenHeading: View {
    static let height: CGFloat = 58
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 30, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
            Text(detail).font(.system(size: 14)).foregroundStyle(.quiet).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
        .padding(.trailing, SearchField.width + 16)
    }
}

/// One field shared by Home and Tools, so typing on Home carries on over in Tools.
struct SearchField: View {
    static let width: CGFloat = 260
    /// Home puts the field in the logo row.
    static let homeTop = Theme.gap + (WindowButtons.rowHeight - 40) / 2
    @Environment(AppModel.self) private var model
    @FocusState private var searching: Bool

    var body: some View {
        @Bindable var bindable = model
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.quiet).accessibilityHidden(true)
            TextField("Search tools", text: $bindable.searchText, prompt: Text("Search \(ToolCardItem.all.count) tools").foregroundStyle(.white.opacity(0.8)))
                .textFieldStyle(.plain)
                .focused($searching)
                .onExitCommand { model.searchText = "" }
                .onSubmit {
                    guard let first = model.search(model.searchText).first, !model.searchText.isEmpty else { return }
                    model.searchText = ""
                    model.open(first)
                }
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.quiet)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(width: Self.width, height: 40)
        .background(Color.black.opacity(0.28), in: Capsule())
        .overlay(Capsule().strokeBorder(searching ? Theme.accent : .clear, lineWidth: 1.5))
        .help("Search tools (⌘F)")
        .onChange(of: model.searchText) { _, text in
            if !text.isEmpty, model.route != .tools { model.route = .tools }
        }
        .onChange(of: model.searchRequests) { searching = true }
        .onAppear {
            if model.wantsSearch { model.wantsSearch = false; searching = true }
        }
    }
}

// MARK: Side panel parts

/// The starred tools. Click one to open it, drop files on it, or click its star to take it out.
struct FavouritesPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let all = ToolCardItem.all
        let items = model.preferences.favourites.compactMap { id in all.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: "star.fill").foregroundStyle(Theme.star).accessibilityHidden(true)
                Text("Favourites").font(.system(size: 16, weight: .semibold))
            }
            .padding(.bottom, 4)
            if items.isEmpty {
                Text("Click the star on a tool to keep it here.").foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(items) { FavouriteRow(item: $0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .pane(radius: 20)
    }
}

private struct FavouriteRow: View {
    @Environment(AppModel.self) private var model
    let item: ToolCardItem
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 4) {
            Button { model.open(item.id) } label: {
                HStack(spacing: 10) {
                    ToolArt(toolID: item.id, size: 32)
                    Text(item.name).fontWeight(.medium).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(height: 42)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            StarButton(id: item.id, name: item.name)
        }
        .padding(.horizontal, 6)
        .background(Color.white.opacity(targeted ? 0.25 : hovering ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, -6)
        .onHover { hovering = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty, !AppFeatures.contains(item.id) else { return false }
            model.open(item.id, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
    }
}

/// Adds a tool to Favourites, or takes it out.
struct StarButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let id: String
    let name: String

    var body: some View {
        let on = model.preferences.isFavourite(id)
        Button { model.preferences.toggleFavourite(id) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(on ? AnyShapeStyle(scheme == .dark ? Theme.star : Theme.starOnCard) : AnyShapeStyle(.quiet))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Remove from Favourites" : "Add to Favourites")
        .accessibilityLabel(on ? "Remove \(name) from Favourites" : "Add \(name) to Favourites")
    }
}

/// The two newest files, at the bottom of the side panel.
struct LatestFilesList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recent = Array(model.history.entries.prefix(2))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Latest files").font(.system(size: 14, weight: .semibold)).padding(.bottom, 2)
                ForEach(recent) { entry in
                    Button {
                        model.selectedEntry = entry.id
                        model.route = .files
                    } label: {
                        HStack(spacing: 10) {
                            if let url = entry.primaryURL { FileThumbnail(url: url, size: CGSize(width: 46, height: 34)) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Text(SizeText.change(entry)).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 42)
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
