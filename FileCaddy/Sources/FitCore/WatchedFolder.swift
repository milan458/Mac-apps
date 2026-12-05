import Foundation

/// One folder FileCaddy watches: files dropped into it run through a tool with saved settings.
/// Saved in the app's preferences (passwords are never part of the saved settings).
public struct WatchedFolder: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var path: String
    /// Finds the folder again if it's renamed or moved.
    public var bookmark: Data?
    public var toolID: String
    /// The tool's settings as JSON, fixed when the folder was added.
    public var options: Data
    /// The preset those settings came from, for the list ("Compress Images · Web").
    public var presetName: String?
    public var enabled: Bool
    /// Where results go; nil means a "FileCaddy" folder inside the watched folder.
    public var resultsPath: String?
    /// Files added after this are new, including ones added while FileCaddy was closed.
    public var since: Date

    public init(id: UUID = UUID(), path: String, bookmark: Data? = nil, toolID: String, options: Data,
                presetName: String? = nil, enabled: Bool = true, resultsPath: String? = nil, since: Date = Date()) {
        self.id = id
        self.path = path
        self.bookmark = bookmark
        self.toolID = toolID
        self.options = options
        self.presetName = presetName
        self.enabled = enabled
        self.resultsPath = resultsPath
        self.since = since
    }

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    public static let resultsFolderName = "FileCaddy"

    public var resultsURL: URL {
        resultsPath.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? url.appendingPathComponent(Self.resultsFolderName, isDirectory: true)
    }
}

/// Decides when files in a watched folder are new and finished arriving. A file counts once its
/// size and date have stayed the same for `settle` seconds (a copy or download in progress keeps
/// changing). Only files directly in the folder count, so results saved in a subfolder never
/// set it off again; a file that's been handled is remembered by its identity (device and inode),
/// so renaming it in place doesn't either.
public struct FolderWatchState: Sendable {
    /// What a file looked like at one look.
    public struct Stamp: Sendable, Equatable {
        public let size: Int64
        public let modified: Date
        /// Device and inode, so a renamed file is recognised.
        public let identity: String
        /// When it was put in the folder (Finder's Date Added), else created.
        public let added: Date?

        public init(size: Int64, modified: Date, identity: String, added: Date?) {
            self.size = size
            self.modified = modified
            self.identity = identity
            self.added = added
        }
    }

    /// Files that are still arriving or partly downloaded.
    public static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "tmp", "icloud", "opdownload", "filepart"]

    public static func isCandidate(name: String) -> Bool {
        guard !name.hasPrefix("."), !name.hasPrefix("~$") else { return false }
        return !partialExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    public let settle: TimeInterval
    /// Identities already handled (or there before watching began).
    public private(set) var handled = Set<String>()
    private var pending: [String: (stamp: Stamp, since: Date)] = [:]
    private var started = false

    public init(settle: TimeInterval = 2) {
        self.settle = settle
    }

    /// Takes a look at the folder (file name → stamp) and returns the files that are ready, in
    /// name order. The first look counts everything already there as handled, except files added
    /// after `since` (dropped in while FileCaddy was closed).
    public mutating func update(_ files: [String: Stamp], now: Date, since: Date) -> [String] {
        if !started {
            started = true
            for (_, stamp) in files where (stamp.added ?? stamp.modified) <= since {
                handled.insert(stamp.identity)
            }
        }
        var ready: [String] = []
        for (name, stamp) in files where !handled.contains(stamp.identity) {
            if let seen = pending[name], seen.stamp == stamp {
                if now.timeIntervalSince(seen.since) >= settle { ready.append(name) }
            } else {
                pending[name] = (stamp, now)
            }
        }
        // Forget files that went away before they settled.
        for name in pending.keys where files[name] == nil { pending[name] = nil }
        for name in ready {
            if let stamp = files[name] { handled.insert(stamp.identity) }
            pending[name] = nil
        }
        return ready.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Marks files as handled without running them (results that landed in the folder).
    public mutating func markHandled(_ identities: [String]) {
        handled.formUnion(identities)
    }

    /// Whether anything is still waiting to settle, so the watcher should look again soon.
    public var isWaiting: Bool { !pending.isEmpty }
}
