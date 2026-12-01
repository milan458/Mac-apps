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

    /// Option keys never written to disk.
    static let secretKeys: Set<String> = ["password"]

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
        static func options(_ id: String) -> String { "options.\(id)" }
    }
}
