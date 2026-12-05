import FitCore
import FitTools
import Foundation
import Observation

/// Watched Folders: files dropped straight into a chosen folder run through a chosen tool with
/// saved settings, through the same job pipeline as the window (so they show on Home, notify and
/// land in the Files list). Not a file tool, so it isn't in `ToolRegistry`; it's set up in
/// Settings › Automatic and has a card on the Tools screen, like Snip Screen.
///
/// Each folder is watched with a DispatchSource on the folder itself (an event when an entry is
/// added, removed or renamed) plus a look every second while a file is still arriving, and every
/// 30 seconds otherwise as a backstop. `FolderWatchState` decides when a file has settled.
/// FileCaddy isn't sandboxed (App/FileCaddy.entitlements is empty), so plain paths and bookmarks
/// are enough; no security-scoped bookmarks are needed.
@MainActor
@Observable
public final class WatchCenter {
    public nonisolated static let id = "watched-folders"
    public nonisolated static let descriptor = ToolDescriptor(
        id: id,
        name: "Watched Folders",
        summary: "Run a tool automatically on files dropped into a folder.",
        categories: [.files],
        accepts: [],
        keywords: ["watch folder", "watched folder", "hot folder", "automatic", "automate", "automation", "folder action",
                   "monitor folder", "drop folder"],
        pickerRank: 99
    )

    private let preferences: Preferences
    private let jobs: JobCenter
    private let license: LicenseManager
    /// The last thing each folder did, for Settings ("3 files sent to Compress Images at 14:02").
    public private(set) var status: [UUID: String] = [:]
    @ObservationIgnored private var watchers: [UUID: FolderWatcher] = [:]

    init(preferences: Preferences, jobs: JobCenter, license: LicenseManager) {
        self.preferences = preferences
        self.jobs = jobs
        self.license = license
    }

    /// Tools a folder can run: every file tool except ones that only take web links.
    public static var tools: [AnyTool] {
        ToolRegistry.all.filter { !$0.descriptor.acceptsLinks && !$0.descriptor.accepts.isEmpty }
            .sorted { $0.descriptor.name.localizedStandardCompare($1.descriptor.name) == .orderedAscending }
    }

    // MARK: Folders

    /// Adds a folder. Returns a sentence saying why not, or nil when it was added.
    @discardableResult
    public func add(folder url: URL, toolID: String, presetName: String?) -> String? {
        guard let tool = ToolRegistry.tool(id: toolID) else { return "Choose a tool first." }
        let path = url.standardizedFileURL.path
        if let clash = preferences.watchedFolders.first(where: { $0.path == path }) {
            return "“\(url.lastPathComponent)” is already watched (by \(ToolNames.name(for: clash.toolID)))."
        }
        if path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path || path == "/" {
            return "Choose a folder rather than your whole home folder or disk."
        }
        let defaults = (try? tool.defaultOptionsJSON()) ?? Data("{}".utf8)
        var options = preferences.savedOptions(for: tool.id).flatMap { try? OptionsCoding.merge(defaults, with: $0) } ?? defaults
        if let presetName, let preset = try? tool.presetJSON(named: presetName) { options = preset }
        let folder = WatchedFolder(path: path, bookmark: try? url.bookmarkData(), toolID: tool.id,
                                   options: Preferences.withoutSecrets(options), presetName: presetName)
        preferences.watchedFolders.append(folder)
        return nil
    }

    public func remove(_ id: UUID) {
        preferences.watchedFolders.removeAll { $0.id == id }
        status[id] = nil
    }

    public func setEnabled(_ id: UUID, _ on: Bool) {
        guard let i = preferences.watchedFolders.firstIndex(where: { $0.id == id }) else { return }
        preferences.watchedFolders[i].enabled = on
        // Turning a folder back on doesn't run what was dropped while it was off.
        if on { preferences.watchedFolders[i].since = Date() }
    }

    /// "Compress Images · Web" for the list.
    public func label(for folder: WatchedFolder) -> String {
        let name = ToolNames.name(for: folder.toolID)
        return folder.presetName.map { "\(name) · \($0)" } ?? name
    }

    // MARK: Watching

    /// Starts and stops watchers to match Settings. Safe to call often: a folder whose settings
    /// haven't changed keeps its watcher (and what it has already seen).
    public func sync() {
        var wanted: [UUID: WatchedFolder] = [:]
        for var folder in preferences.watchedFolders where folder.enabled {
            if !FileManager.default.fileExists(atPath: folder.path), let moved = Self.resolve(folder.bookmark) {
                folder.path = moved.standardizedFileURL.path
            }
            wanted[folder.id] = folder
        }
        for (id, watcher) in watchers where wanted[id].map({ !watcher.matches($0) }) ?? true {
            watcher.stop()
            watchers[id] = nil
        }
        for (id, folder) in wanted where watchers[id] == nil {
            // Run on the next turn, outside whatever (Settings, observation) started the watcher.
            let watcher = FolderWatcher(folder: folder) { [weak self] files in
                Task { @MainActor in self?.run(id, files: files) }
            }
            watchers[id] = watcher
            watcher.start()
            if let problem = watcher.problem { status[id] = problem }
        }
    }

    public func stopAll() {
        watchers.values.forEach { $0.stop() }
        watchers.removeAll()
    }

    private static func resolve(_ bookmark: Data?) -> URL? {
        guard let bookmark else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    /// Sends settled files to the folder's tool.
    func run(_ id: UUID, files: [URL]) {
        guard let i = preferences.watchedFolders.firstIndex(where: { $0.id == id }) else { return }
        let folder = preferences.watchedFolders[i]
        preferences.watchedFolders[i].since = Date()
        guard let tool = ToolRegistry.tool(id: folder.toolID) else {
            status[id] = "\(folder.toolID) isn't a tool in this version of FileCaddy."
            return
        }
        let accepted = files.filter { tool.descriptor.accepts($0) }
        guard !accepted.isEmpty else { return }
        guard license.canUse(tool.descriptor) else {
            status[id] = "Not run: activate FileCaddy in Settings › Licence to use \(tool.descriptor.name)."
            return
        }
        let results = folder.resultsURL
        do {
            try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
        } catch {
            status[id] = "Couldn't make the results folder “\(results.lastPathComponent)”. Check the folder isn't read-only."
            return
        }
        jobs.start(tool: tool, inputs: accepted, options: folder.options,
                   settingsLabel: "Watched folder: \(folder.url.lastPathComponent)",
                   location: tool.descriptor.changesOriginals ? nil : .folder(results))
        let time = Date().formatted(date: .omitted, time: .shortened)
        status[id] = "\(accepted.count) file\(accepted.count == 1 ? "" : "s") sent to \(tool.descriptor.name) at \(time)."
    }
}

/// Watches one folder's top level and reports files once they've finished arriving.
@MainActor
final class FolderWatcher {
    let folder: WatchedFolder
    private(set) var problem: String?
    private var state = FolderWatchState()
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private let onReady: ([URL]) -> Void

    init(folder: WatchedFolder, onReady: @escaping ([URL]) -> Void) {
        self.folder = folder
        self.onReady = onReady
    }

    /// Same folder, tool and settings (the "since" date moves on by itself).
    func matches(_ other: WatchedFolder) -> Bool {
        var a = folder, b = other
        a.since = .distantPast
        b.since = .distantPast
        return a == b
    }

    func start() {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            problem = "Can't read “\(folder.url.lastPathComponent)”. Check it still exists, then turn it off and on again."
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend],
                                                               queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.look() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        look()
    }

    func stop() {
        source?.cancel()
        source = nil
        timer?.invalidate()
        timer = nil
    }

    private func look() {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey, .creationDateKey]
        guard let items = try? fm.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else {
            problem = "Can't read “\(folder.url.lastPathComponent)” any more."
            return
        }
        problem = nil
        var stamps: [String: FolderWatchState.Stamp] = [:]
        for url in items where FolderWatchState.isCandidate(name: url.lastPathComponent) {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            var identity = url.path
            if let dev = attrs?[.systemNumber] as? NSNumber, let ino = attrs?[.systemFileNumber] as? NSNumber {
                identity = "\(dev.int64Value):\(ino.int64Value)"
            }
            stamps[url.lastPathComponent] = FolderWatchState.Stamp(
                size: Int64(values.fileSize ?? 0), modified: values.contentModificationDate ?? .distantPast,
                identity: identity, added: values.addedToDirectoryDate ?? values.creationDate)
        }
        let ready = state.update(stamps, now: Date(), since: folder.since)
        if !ready.isEmpty { onReady(ready.map { folder.url.appendingPathComponent($0) }) }
        schedule()
    }

    /// Looks again soon while something is arriving (a copy in progress doesn't change the
    /// folder itself), else now and then in case an event was missed (network disks).
    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: state.isWaiting ? 1 : 30, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.look() }
        }
    }
}
