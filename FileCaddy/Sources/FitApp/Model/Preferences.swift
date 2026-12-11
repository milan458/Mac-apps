import FitCore
import Foundation
import Observation

/// Everything the app remembers between launches (UserDefaults). Secrets such as PDF
/// passwords are never stored.
@MainActor
@Observable
public final class Preferences {
    private let defaults: UserDefaults

    public var favourites: [String] { didSet { defaults.set(favourites, forKey: Keys.favourites) } }
    public private(set) var recents: [String] { didSet { defaults.set(recents, forKey: Keys.recents) } }
    public var outputLocation: OutputLocation {
        didSet {
            if let data = try? JSONEncoder().encode(outputLocation) { defaults.set(data, forKey: Keys.output) }
        }
    }
    public var notifyWhenDone: Bool { didSet { defaults.set(notifyWhenDone, forKey: Keys.notify) } }
    public var revealWhenDone: Bool { didSet { defaults.set(revealWhenDone, forKey: Keys.reveal) } }
    /// ⌃⌥Space quick launcher (can be turned off in Settings).
    public var launcherEnabled: Bool { didSet { defaults.set(launcherEnabled, forKey: Keys.launcher) } }
    /// Set when another app already owns ⌃⌥Space, so Settings can say so.
    public var launcherShortcutTaken = false
    public var hasSeenWelcome: Bool { didSet { defaults.set(hasSeenWelcome, forKey: Keys.welcome) } }

    // MARK: Snip Screen

    /// The system-wide Snip Screen shortcut. Off (nil) until the person sets one in Settings.
    public var snipShortcut: SnipShortcut? {
        didSet {
            if let snipShortcut, let data = try? JSONEncoder().encode(snipShortcut) {
                defaults.set(data, forKey: Keys.snipShortcut)
            } else {
                defaults.removeObject(forKey: Keys.snipShortcut)
            }
        }
    }
    /// Set when another app already owns the chosen Snip Screen shortcut.
    public var snipShortcutTaken = false
    /// Where Save puts snips; nil means the Desktop, as macOS does with screenshots.
    public var snipFolder: URL? { didSet { defaults.set(snipFolder?.path, forKey: Keys.snipFolder) } }
    public var snipFormat: SnipFormat { didSet { defaults.set(snipFormat.rawValue, forKey: Keys.snipFormat) } }

    // MARK: Automatic

    /// Folders whose new files run through a tool (Settings › Automatic).
    public var watchedFolders: [WatchedFolder] {
        didSet {
            if let data = try? JSONEncoder().encode(watchedFolders) { defaults.set(data, forKey: Keys.watchedFolders) }
        }
    }
    /// Optimise Copied Images: off until turned on in Settings › Automatic.
    public var optimiseCopiedImages: Bool { didSet { defaults.set(optimiseCopiedImages, forKey: Keys.optimiseCopied) } }
    /// "light", "balanced" or "strong", as in Compress Images.
    public var copiedImageStrength: String { didSet { defaults.set(copiedImageStrength, forKey: Keys.copiedStrength) } }
    /// Longest side in pixels; 0 keeps the size.
    public var copiedImageMaxSide: Int { didSet { defaults.set(copiedImageMaxSide, forKey: Keys.copiedMaxSide) } }

    /// Option keys never written to disk.
    static let secretKeys: Set<String> = ["password"]

    /// Settings JSON with the secret keys taken out.
    static func withoutSecrets(_ data: Data) -> Data {
        guard var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
        for key in secretKeys { object.removeValue(forKey: key) }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? data
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favourites = defaults.stringArray(forKey: Keys.favourites) ?? ["compress-video", "compress-pdf", "heic-to-jpg"]
        recents = defaults.stringArray(forKey: Keys.recents) ?? []
        if let data = defaults.data(forKey: Keys.output), let loc = try? JSONDecoder().decode(OutputLocation.self, from: data) {
            outputLocation = loc
        } else {
            outputLocation = .nextToOriginal
        }
        notifyWhenDone = defaults.object(forKey: Keys.notify) as? Bool ?? true
        revealWhenDone = defaults.object(forKey: Keys.reveal) as? Bool ?? false
        launcherEnabled = defaults.object(forKey: Keys.launcher) as? Bool ?? true
        hasSeenWelcome = defaults.bool(forKey: Keys.welcome)
        snipShortcut = defaults.data(forKey: Keys.snipShortcut).flatMap { try? JSONDecoder().decode(SnipShortcut.self, from: $0) }
        snipFolder = defaults.string(forKey: Keys.snipFolder).map { URL(fileURLWithPath: $0, isDirectory: true) }
        snipFormat = defaults.string(forKey: Keys.snipFormat).flatMap(SnipFormat.init(rawValue:)) ?? .png
        watchedFolders = defaults.data(forKey: Keys.watchedFolders).flatMap { try? JSONDecoder().decode([WatchedFolder].self, from: $0) } ?? []
        optimiseCopiedImages = defaults.bool(forKey: Keys.optimiseCopied)
        copiedImageStrength = defaults.string(forKey: Keys.copiedStrength) ?? "balanced"
        copiedImageMaxSide = defaults.object(forKey: Keys.copiedMaxSide) as? Int ?? 0
    }

    /// The folder Save uses for snips.
    public var snipSaveFolder: URL {
        snipFolder ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    public func isFavourite(_ id: String) -> Bool { favourites.contains(id) }

    public func toggleFavourite(_ id: String) {
        if let i = favourites.firstIndex(of: id) { favourites.remove(at: i) } else { favourites.append(id) }
    }

    /// Most recent first, at most 5.
    public func noteUsed(_ id: String) {
        var r = recents.filter { $0 != id }
        r.insert(id, at: 0)
        recents = Array(r.prefix(5))
    }

    // MARK: Last-used options per tool

    /// The tool's last-used options, or nil to use its defaults.
    public func savedOptions(for toolID: String) -> Data? {
        defaults.data(forKey: Keys.options(toolID))
    }

    public func saveOptions(_ data: Data, for toolID: String) {
        guard var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        for key in Self.secretKeys { object.removeValue(forKey: key) }
        if let clean = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
            defaults.set(clean, forKey: Keys.options(toolID))
        }
    }

    public func forgetOptions(for toolID: String) {
        defaults.removeObject(forKey: Keys.options(toolID))
    }

    enum Keys {
        static let favourites = "favourites"
        static let recents = "recents"
        static let output = "outputLocation"
        static let notify = "notifyWhenDone"
        static let reveal = "revealWhenDone"
        static let launcher = "launcherEnabled"
        static let welcome = "hasSeenWelcome"
        static let snipShortcut = "snipShortcut"
        static let snipFolder = "snipFolder"
        static let snipFormat = "snipFormat"
        static let watchedFolders = "watchedFolders"
        static let optimiseCopied = "optimiseCopiedImages"
        static let copiedStrength = "copiedImageStrength"
        static let copiedMaxSide = "copiedImageMaxSide"
        static func options(_ id: String) -> String { "options.\(id)" }
    }
}
