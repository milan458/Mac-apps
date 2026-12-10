import FitCore
import FitTools
import Foundation
import Observation
import SwiftUI

/// One tool's screen state: the files waiting to run and the options being edited.
/// Kept per tool, so switching tools and coming back loses nothing.
@MainActor
@Observable
public final class ToolWorkspace: Identifiable {
    public let tool: AnyTool
    public private(set) var files: [URL] = []
    public let options: OptionsDocument
    /// Files that were dropped here but this tool can't take (shown once, then cleared).
    public var rejectedNotice: String?

    public nonisolated var id: String { tool.id }
    public var descriptor: ToolDescriptor { tool.descriptor }

    init(tool: AnyTool, savedOptions: Data?) {
        self.tool = tool
        let defaults = (try? tool.defaultOptionsJSON()) ?? Data("{}".utf8)
        // Saved options are merged over today's defaults, so options added in an update get their defaults.
        let start = savedOptions.flatMap { try? OptionsCoding.merge(defaults, with: $0) } ?? defaults
        options = OptionsDocument(data: start)
    }

    public var totalBytes: Int64 { files.reduce(0) { $0 + ByteSize.of($1) } }

    /// Adds files this tool accepts; remembers how many were turned away.
    public func add(_ urls: [URL]) {
        var accepted: [URL] = []
        var rejected: [URL] = []
        for url in urls {
            if descriptor.accepts(url) { accepted.append(url) } else { rejected.append(url) }
        }
        let existing = Set(files)
        files += accepted.filter { !existing.contains($0) }
        if rejected.isEmpty {
            rejectedNotice = nil
        } else {
            let kinds = descriptor.accepts.map(\.title).sorted().joined(separator: ", ").lowercased()
            rejectedNotice = rejected.count == 1
                ? "“\(rejected[0].lastPathComponent)” wasn't added: \(descriptor.name) takes \(kinds) files."
                : "\(rejected.count) files weren't added: \(descriptor.name) takes \(kinds) files."
        }
    }

    public func remove(_ url: URL) { files.removeAll { $0 == url } }
    public func removeAll() { files.removeAll() }
    public func move(fromOffsets: IndexSet, toOffset: Int) { files.move(fromOffsets: fromOffsets, toOffset: toOffset) }

    public func applyPreset(_ name: String) {
        guard let data = try? tool.presetJSON(named: name) else { return }
        options.replace(with: data, presetName: name)
    }

    public func resetOptions() {
        if let data = try? tool.defaultOptionsJSON() { options.replace(with: data, presetName: nil) }
    }

    /// Short description of the chosen settings for the results header.
    public var settingsLabel: String? {
        if let p = options.presetName { return p }
        let fit = options.string("fitUnder")
        if !fit.isEmpty, let t = SizeTargets.resolve(fit) { return "Fit under \(t.label)" }
        return nil
    }
}

/// A search hit in the sidebar or launcher: a tool, or a shortcut that opens a tool with a preset.
public struct ToolHit: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let toolID: String
    public let presetName: String?
    public let descriptor: ToolDescriptor
}

/// The app's state: where the user is, what they dropped, and every tool's workspace.
@MainActor
@Observable
public final class AppModel {
    public enum Route: Hashable {
        case home
        case dropped
        case tools
        case files
        case tool(String)
    }

    /// The three places at the top of the sidebar.
    public enum Section: String, CaseIterable, Identifiable {
        case home, tools, files
        public var id: String { rawValue }
        public var title: String { rawValue.capitalized }
    }

    /// Which section the current screen belongs to.
    public var section: Section {
        get {
            switch route {
            case .home, .dropped: return .home
            case .tools, .tool: return .tools
            case .files: return .files
            }
        }
        set {
            switch newValue {
            case .home: route = .home
            case .tools: route = .tools
            case .files: route = .files
            }
        }
    }

    public var route: Route = .home
    /// Files dropped on Home (or the Dock) waiting for the user to pick a tool.
    public private(set) var dropped: [URL] = []
    public var searchText = ""
    /// The kind of tool shown on the Tools screen (nil shows every tool).
    public var toolFilter: ToolCategory?
    /// Goes up each time the search field should take the keyboard (⌘F).
    public var searchRequests = 0
    /// ⌘F was pressed on a screen without the search field, so it takes the keyboard when it appears.
    var wantsSearch = false
    /// Files dropped on the Tools screen: only tools that take all of them stay.
    public var toolFilterFiles: [URL] = []
    /// Presented as a sheet when a tool is run before FileCaddy is activated.
    public var showingPurchase = false
    /// A licence key from a filecaddy://activate link (the website's thank-you page after
    /// buying), waiting for the person to confirm it. Links can come from any web page, so
    /// nothing is activated without that confirmation.
    public var pendingLicenseKey: String?
    /// The outcome of activating from a link, shown once.
    public var licenseNotice: String?

    /// Handles filecaddy:// links. Returns false for anything it doesn't understand.
    @discardableResult
    public func handleLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "filecaddy",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        let action = (parts.host ?? parts.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        guard action == "activate" else { return false }
        // A purchase of several licences can carry several keys, comma-separated; this Mac takes the first.
        let raw = parts.queryItems?.first(where: { $0.name == "key" || $0.name == "license_key" })?.value ?? ""
        let key = raw.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        guard !key.isEmpty, key.count <= 200 else { return false }
        pendingLicenseKey = key
        return true
    }

    /// Activates the key from a link once the person has confirmed it.
    public func activatePendingKey() async {
        guard let key = pendingLicenseKey else { return }
        pendingLicenseKey = nil
        await license.activate(key: key)
        licenseNotice = license.isLicensed
            ? "Thank you for buying FileCaddy. Every tool is unlocked on this Mac."
            : (license.lastError ?? "The licence couldn't be activated. Paste the key in Settings › Licence to try again.")
    }

    public let preferences: Preferences
    public let license: LicenseManager
    public let jobs: JobCenter
    public let history: FileHistory
    /// Snip Screen: an action with no input files, so it lives here rather than in ToolRegistry.
    public let snips: SnipCenter
    /// Open Large CSV: a viewer window, not a file tool, so it lives here too.
    public let largeCSV: LargeCSVCenter
    /// Record Screen: no input files either, so it lives here like Snip Screen.
    public let recorder: RecordCenter
    /// Watched Folders and Optimise Copied Images: set up in Settings › Automatic.
    public let watches: WatchCenter
    public let clipboard: ClipboardOptimiser
    /// The Settings tab to show, and a count that goes up to ask the window to open it.
    public var settingsTab: SettingsTab = .general
    public var settingsRequests = 0
    public let system: SystemIntegration
    /// The entry selected on the Files screen.
    public var selectedEntry: HistoryEntry.ID?

    @ObservationIgnored private var workspaces: [String: ToolWorkspace] = [:]

    public init(preferences: Preferences? = nil, license: LicenseManager? = nil, history: FileHistory? = nil) {
        let prefs = preferences ?? Preferences()
        let system = SystemIntegration()
        self.preferences = prefs
        self.system = system
        let license = license ?? LicenseManager()
        self.license = license
        let history = history ?? FileHistory()
        self.history = history
        let jobs = JobCenter(system: system, preferences: prefs, history: history)
        self.jobs = jobs
        self.snips = SnipCenter(preferences: prefs)
        self.largeCSV = LargeCSVCenter(preferences: prefs)
        self.recorder = RecordCenter(preferences: prefs, jobs: jobs)
        self.watches = WatchCenter(preferences: prefs, jobs: jobs, license: license)
        self.clipboard = ClipboardOptimiser(preferences: prefs)
        // Record Screen's MP4 is made by Screen Recording to MP4: show its progress there.
        recorder.onProcessing = { [weak self] _ in self?.route = .tool(RecordCenter.finishingToolID) }
        #if DEBUG
        // Debug builds only: `-startScreen tools` opens on a screen, for screenshots.
        switch UserDefaults.standard.string(forKey: "startScreen") {
        case "tools": route = .tools
        case "files": route = .files
        default: break
        }
        #endif
    }

    // MARK: Tools

    public var tools: [AnyTool] { ToolRegistry.all }

    public func tool(_ id: String) -> AnyTool? { ToolRegistry.tool(id: id) }

    public func workspace(for toolID: String) -> ToolWorkspace? {
        guard let tool = ToolRegistry.all.first(where: { $0.id == toolID }) else { return nil }
        if let w = workspaces[toolID] { return w }
        let w = ToolWorkspace(tool: tool, savedOptions: preferences.savedOptions(for: toolID))
        workspaces[toolID] = w
        return w
    }

    public var currentWorkspace: ToolWorkspace? {
        if case .tool(let id) = route { return workspace(for: id) }
        return nil
    }

    /// Every tool and shortcut, for search and the launcher.
    public var allHits: [ToolHit] {
        let tools = ToolRegistry.all.map { ToolHit(id: $0.id, name: $0.descriptor.name, toolID: $0.id, presetName: nil, descriptor: $0.descriptor) }
        let shortcuts = ToolRegistry.shortcuts.compactMap { s -> ToolHit? in
            guard let t = ToolRegistry.all.first(where: { $0.id == s.toolID }) else { return nil }
            return ToolHit(id: s.id, name: s.name, toolID: s.toolID, presetName: s.presetName, descriptor: t.descriptor)
        }
        let features = AppFeatures.descriptors.map { ToolHit(id: $0.id, name: $0.name, toolID: $0.id, presetName: nil, descriptor: $0) }
        return tools + shortcuts + features
    }

    public func search(_ query: String) -> [ToolHit] {
        let shortcuts = Dictionary(uniqueKeysWithValues: ToolRegistry.shortcuts.map { ($0.id, $0) })
        return allHits.compactMap { hit -> (ToolHit, Int)? in
            let keywords = shortcuts[hit.id]?.keywords ?? hit.descriptor.keywords
            guard let score = ToolSearch.score(query, name: hit.name, keywords: keywords) else { return nil }
            return (hit, score)
        }
        .sorted { ($1.1, $0.0.name) < ($0.1, $1.0.name) }
        .map(\.0)
    }

    // MARK: Navigation

    /// Opens a tool (or a shortcut id like "heic-to-jpg"), optionally adding files and a preset.
    public func open(_ id: String, files: [URL] = [], preset: String? = nil) {
        // Snip Screen has no screen of its own: opening it starts a snip.
        if id == SnipCenter.id {
            snips.capture(.region)
            return
        }
        // Record Screen opens its setup window (or stops a recording that's running).
        if id == RecordCenter.id {
            recorder.start()
            return
        }
        // Open Large CSV opens its own window for each file (asking for one when none is given).
        if id == LargeCSVCenter.id {
            largeCSV.open(files)
            return
        }
        // Watched Folders and Optimise Copied Images are set up in Settings.
        if id == WatchCenter.id || id == ClipboardOptimiser.id {
            preferences.noteUsed(id)
            openSettings(.automatic)
            return
        }
        var toolID = id
        var presetName = preset
        if let s = ToolRegistry.shortcuts.first(where: { $0.id == id }) {
            toolID = s.toolID
            presetName = presetName ?? s.presetName
        }
        guard let w = workspace(for: toolID) else { return }
        if let presetName { w.applyPreset(presetName) }
        if !files.isEmpty { w.add(files) }
        toolFilterFiles = []
        route = .tool(toolID)
    }

    /// Asks the window to open Settings at a tab.
    public func openSettings(_ tab: SettingsTab) {
        settingsTab = tab
        settingsRequests += 1
    }

    public func open(_ hit: ToolHit) {
        open(hit.toolID, preset: hit.presetName)
    }

    /// Files arriving from a drop anywhere, the Dock icon, Open With or ⌘O.
    /// On a tool screen they join that tool; elsewhere they go to the smart picker.
    public func receive(_ urls: [URL]) {
        let files = FileIntake.expand(urls)
        guard !files.isEmpty else { return }
        if case .tool(let id) = route, let w = workspace(for: id) {
            w.add(files)
            return
        }
        dropped = files
        route = .dropped
    }

    /// Files dropped on a "Fit under" card on Home: each kind goes to its compress tool with that target.
    public func fitUnder(_ target: SizeTarget, files urls: [URL]) {
        let files = FileIntake.expand(urls)
        let groups: [(FileKind, String)] = [(.video, "compress-video"), (.pdf, "compress-pdf"), (.image, "compress-images")]
        var firstTool: String?
        for (kind, toolID) in groups {
            let matching = files.filter { FileKind.of($0) == kind }
            guard !matching.isEmpty, let w = workspace(for: toolID) else { continue }
            w.add(matching)
            w.options.set("fitUnder", .string(target.id == "custom" ? ByteSize.format(target.bytes) : target.id))
            firstTool = firstTool ?? toolID
        }
        if let firstTool { route = .tool(firstTool) }
    }

    /// Opens the right compress tool for a "Fit under" card that was clicked rather than dropped on.
    public func openFitUnder(_ target: SizeTarget, toolID: String) {
        guard let w = workspace(for: toolID) else { return }
        w.options.set("fitUnder", .string(target.id))
        route = .tool(toolID)
    }

    public func clearDropped() {
        dropped = []
        route = .home
    }

    /// Smart picker suggestions for the dropped files.
    public var suggestions: [AnyTool] { ToolRegistry.suggestions(for: dropped) }

    // MARK: Running

    public func canRun(_ w: ToolWorkspace) -> Bool { license.canUse(w.descriptor) }

    /// Runs the workspace's files. Returns nil (and asks to buy) when the tool is locked.
    @discardableResult
    public func run(_ w: ToolWorkspace) -> JobSession? {
        guard !w.files.isEmpty else { return nil }
        guard canRun(w) else {
            showingPurchase = true
            return nil
        }
        guard let data = try? w.options.data() else { return nil }
        preferences.saveOptions(data, for: w.id)
        preferences.noteUsed(w.id)
        let session = jobs.start(tool: w.tool, inputs: w.files, options: data, settingsLabel: w.settingsLabel)
        w.removeAll()
        return session
    }
}

/// The Settings window's tabs.
public enum SettingsTab: String, Hashable, CaseIterable {
    case general, themes, snip, automatic, files, licence, privacy, aiApps
}

/// Things with a card on the Tools screen that aren't file tools in `ToolRegistry`: Snip Screen,
/// Watched Folders and Optimise Copied Images. They take no files, so nothing can be dropped on them.
public enum AppFeatures {
    public static var descriptors: [ToolDescriptor] {
        [SnipCenter.descriptor, WatchCenter.descriptor, ClipboardOptimiser.descriptor, LargeCSVCenter.descriptor, RecordCenter.descriptor]
    }

    /// Whether the id is a feature that takes no dropped files. Open Large CSV takes them, so it's left out.
    public static func contains(_ id: String) -> Bool {
        id == SnipCenter.id || id == WatchCenter.id || id == ClipboardOptimiser.id || id == RecordCenter.id
    }

    public static func descriptor(_ id: String) -> ToolDescriptor? {
        descriptors.first { $0.id == id }
    }
}

/// Turns dropped items into a flat list of files: folders are expanded (hidden files skipped),
/// duplicates removed, order kept.
public enum FileIntake {
    public static func expand(_ urls: [URL]) -> [URL] {
        let fm = FileManager.default
        var out: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted { out.append(url.standardizedFileURL) }
        }
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue && url.pathExtension.lowercased() != "app" && !IWorkExport.isDocumentPackage(url) {
                let items = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])?
                    .compactMap { $0 as? URL }
                    .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true || IWorkExport.isDocumentPackage($0) }
                    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } ?? []
                items.forEach(add)
            } else {
                add(url)
            }
        }
        return out
    }
}
