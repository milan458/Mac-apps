import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// What's using the space in a folder (Find Large Files): the biggest files, the biggest folders
/// and the usual space hogs, from one walk of the disk. Read-only: nothing is moved or deleted.
public struct SpaceTally: Sendable {
    public struct Item: Equatable, Sendable {
        public var path: String
        /// Bytes on disk.
        public var size: Int64
        public var files: Int
        /// An app, photo library or other package, counted as one item.
        public var isPackage: Bool

        public init(path: String, size: Int64, files: Int = 1, isPackage: Bool = false) {
            self.path = path
            self.size = size
            self.files = files
            self.isPackage = isPackage
        }
    }

    public let roots: [String]
    public let keep: Int
    public private(set) var files: [Item] = []
    public private(set) var folders: [String: (size: Int64, files: Int)] = [:]
    public private(set) var fileCount = 0
    public private(set) var totalSize: Int64 = 0
    /// Folders that couldn't be read.
    public private(set) var skipped: [String] = []

    public init(roots: [String], keep: Int = 50) {
        self.roots = roots.map { Self.normalised($0) }
        self.keep = max(1, keep)
    }

    public static func normalised(_ path: String) -> String {
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    static func parent(_ path: String) -> String? {
        guard let slash = path.lastIndex(of: "/") else { return nil }
        if slash == path.startIndex { return path == "/" ? nil : "/" }
        return String(path[..<slash])
    }

    /// Counts one file (or package) at `path` towards every folder above it, up to its root.
    public mutating func add(_ item: Item) {
        fileCount += item.files
        totalSize += item.size
        files.append(item)
        if files.count > keep * 4 { trim() }
        // Every folder from the file's own up to the root it was found under.
        guard let root = roots.filter({ item.path.hasPrefix($0 == "/" ? "/" : $0 + "/") }).max(by: { $0.count < $1.count }) else { return }
        var folder = Self.parent(item.path)
        while let f = folder {
            let current = folders[f] ?? (0, 0)
            folders[f] = (current.size + item.size, current.files + item.files)
            if f == root { break }
            folder = Self.parent(f)
        }
    }

    public mutating func addSkipped(_ path: String) { skipped.append(path) }

    mutating func trim() {
        files.sort { $0.size != $1.size ? $0.size > $1.size : $0.path < $1.path }
        files.removeLast(max(0, files.count - keep))
    }

    /// The biggest files and packages, largest first.
    public func biggestFiles(_ n: Int) -> [Item] {
        Array(files.sorted { $0.size != $1.size ? $0.size > $1.size : $0.path < $1.path }.prefix(n))
    }

    /// The biggest folders below the roots, largest first. A folder that is almost all one subfolder
    /// (90% or more) is left out in favour of that subfolder, so the list points at what's big.
    public func biggestFolders(_ n: Int) -> [Item] {
        var biggestChild: [String: Int64] = [:]
        for (path, value) in folders {
            guard let p = Self.parent(path) else { continue }
            biggestChild[p] = max(biggestChild[p] ?? 0, value.size)
        }
        let rootSet = Set(roots)
        let candidates = folders.filter { path, value in
            !rootSet.contains(path) && roots.contains { path.hasPrefix($0 == "/" ? "/" : $0 + "/") }
                && Double(biggestChild[path] ?? 0) < 0.9 * Double(value.size) && value.size > 0
        }
        return candidates.map { Item(path: $0.key, size: $0.value.size, files: $0.value.files) }
            .sorted { $0.size != $1.size ? $0.size > $1.size : $0.path < $1.path }
            .prefix(n).map { $0 }
    }
}

/// Places on a Mac that often hold a lot of forgotten data.
public enum KnownSpaceHogs {
    public struct Spot: Equatable, Sendable {
        public var name: String
        /// Relative to the home folder.
        public var path: String
        public var advice: String
        /// Only files with these extensions count (installers); empty = everything.
        public var extensions: Set<String> = []
        /// List each subfolder on its own (one per iPhone backup).
        public var perSubfolder = false
    }

    public static let spots: [Spot] = [
        Spot(name: "iPhone and iPad backups", path: "Library/Application Support/MobileSync/Backup",
             advice: "Old backups of devices you no longer have can go: Finder > your iPhone > Manage Backups.", perSubfolder: true),
        Spot(name: "Installers in Downloads", path: "Downloads",
             advice: "Disk images and installers are rarely needed after the app is installed.",
             extensions: ["dmg", "pkg", "mpkg", "iso", "xip"]),
        Spot(name: "Xcode build files (DerivedData)", path: "Library/Developer/Xcode/DerivedData",
             advice: "Xcode rebuilds these when needed; safe to clear from Xcode > Settings > Locations."),
        Spot(name: "Xcode device support", path: "Library/Developer/Xcode/iOS DeviceSupport",
             advice: "Files for iOS versions you no longer debug can go."),
        Spot(name: "Xcode archives", path: "Library/Developer/Xcode/Archives",
             advice: "Keep archives of builds you may need to symbolicate; others can go."),
        Spot(name: "Trash", path: ".Trash", advice: "Empty the Trash to get this space back."),
    ]

    public struct Found: Equatable, Sendable {
        public var spot: Spot
        public var size: Int64
        public var items: [SpaceTally.Item]
        public var modified: Date?
    }
}

/// The written report.
public enum SpaceReportText {
    public static func make(roots: [String], tally: SpaceTally, top: Int, hogs: [KnownSpaceHogs.Found],
                            home: String, now: Date = Date()) -> String {
        func show(_ path: String) -> String {
            if path == home { return "~" }
            if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
            return path
        }
        var lines: [String] = []
        let places = roots.map(show).joined(separator: ", ")
        lines.append("\(places): \(ByteSize.format(tally.totalSize)) in \(tally.fileCount) file\(tally.fileCount == 1 ? "" : "s").")
        lines.append("")
        let files = tally.biggestFiles(top)
        if !files.isEmpty {
            lines.append("Largest files")
            for (i, f) in files.enumerated() {
                lines.append("\(i + 1). \(ByteSize.format(f.size))  \(show(f.path))\(f.isPackage ? "  (package, counted as one)" : "")")
            }
            lines.append("")
        }
        let folders = tally.biggestFolders(top)
        if !folders.isEmpty {
            lines.append("Largest folders")
            for (i, f) in folders.enumerated() {
                lines.append("\(i + 1). \(ByteSize.format(f.size))  \(show(f.path))  (\(f.files) file\(f.files == 1 ? "" : "s"))")
            }
            lines.append("")
        }
        let found = hogs.filter { $0.size > 0 }
        if !found.isEmpty {
            lines.append("Usual space users")
            for h in found {
                lines.append("• \(h.spot.name): \(ByteSize.format(h.size))  (\(show(home + "/" + h.spot.path)))")
                if h.spot.perSubfolder || !h.spot.extensions.isEmpty {
                    for item in h.items.prefix(10) {
                        lines.append("    \(ByteSize.format(item.size))  \(show(item.path))")
                    }
                }
                lines.append("  \(h.spot.advice)")
            }
            lines.append("")
        }
        if !tally.skipped.isEmpty {
            let n = tally.skipped.count
            lines.append("Couldn't look inside \(n) folder\(n == 1 ? "" : "s") (macOS protects \(n == 1 ? "it" : "them")):")
            for s in tally.skipped.prefix(15) { lines.append("    \(show(s))") }
            if n > 15 { lines.append("    …and \(n - 15) more") }
            lines.append("To include them, open System Settings > Privacy & Security > Full Disk Access, turn on FileCaddy, then run this again.")
            lines.append("")
        }
        lines.append("This is a report only: nothing was moved or deleted. Check a file before you remove it yourself.")
        return lines.joined(separator: "\n")
    }
}

/// Walks folders with FileManager, counting each file's size on disk.
public enum SpaceScanner {
    static let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .isSymbolicLinkKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]

    /// Size on disk of a file (allocated size where the system reports it, else its length).
    static func size(_ values: URLResourceValues?) -> Int64 {
        if let s = values?.totalFileAllocatedSize { return Int64(s) }
        if let s = values?.fileAllocatedSize { return Int64(s) }
        return Int64(values?.fileSize ?? 0)
    }

    /// Adds every file under `root` to `tally`. Packages (apps, photo libraries) count as one item
    /// unless `insidePackages`. Folders that can't be read are recorded as skipped.
    public static func scan(_ root: URL, into tally: inout SpaceTally, insidePackages: Bool = false,
                            isCancelled: () -> Bool = { false }, progress: (Int) -> Void = { _ in }) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir) else {
            throw ToolFailure("“\(root.lastPathComponent)” isn't there any more.")
        }
        if !isDir.boolValue {
            let values = try? root.resourceValues(forKeys: Set(keys))
            tally.add(SpaceTally.Item(path: SpaceTally.normalised(root.path), size: size(values)))
            return
        }
        // The walker may report real paths ("/private/var/…" for "/var/…"): give them back under the
        // root as it was named, so folder totals line up with the roots.
        let rootPath = SpaceTally.normalised(root.path)
        let realRoot = realPath(root.path).map(SpaceTally.normalised)
        func rebase(_ path: String) -> String {
            let p = SpaceTally.normalised(path)
            if p == rootPath || p.hasPrefix(rootPath + "/") { return p }
            if let realRoot, realRoot != rootPath, p == realRoot || p.hasPrefix(realRoot + "/") {
                return rootPath + p.dropFirst(realRoot.count)
            }
            return p
        }
        final class Errors: @unchecked Sendable { var paths: [String] = [] }
        let errors = Errors()
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { url, _ in
            errors.paths.append(url.path)
            return true
        }) else {
            tally.addSkipped(root.path)
            return
        }
        var count = 0
        while let item = walker.nextObject() as? URL {
            count += 1
            if count % 2_000 == 0 {
                if isCancelled() { throw CancellationError() }
                progress(count)
            }
            let values = try? item.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { continue }
            if values?.isDirectory == true {
                if values?.isPackage == true && !insidePackages {
                    walker.skipDescendants()
                    let (bytes, files) = packageSize(item)
                    tally.add(SpaceTally.Item(path: rebase(item.path), size: bytes, files: files, isPackage: true))
                }
                continue
            }
            tally.add(SpaceTally.Item(path: rebase(item.path), size: size(values)))
        }
        // An unreadable folder shows up as an error for that folder; the walk carries on.
        for path in Set(errors.paths).sorted() {
            tally.addSkipped(rebase(path))
        }
    }

    /// The path with every symbolic link resolved, nil if it can't be.
    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func packageSize(_ url: URL) -> (Int64, Int) {
        var total: Int64 = 0
        var files = 0
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        while let item = walker?.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory != true, values?.isSymbolicLink != true else { continue }
            total += size(values)
            files += 1
        }
        return (total, max(files, 1))
    }

    /// Measures the known space hogs below `home`.
    public static func hogs(home: URL, isCancelled: () -> Bool = { false }) -> (found: [KnownSpaceHogs.Found], skipped: [String]) {
        var found: [KnownSpaceHogs.Found] = []
        var skipped: [String] = []
        let fm = FileManager.default
        for spot in KnownSpaceHogs.spots {
            if isCancelled() { break }
            let url = home.appendingPathComponent(spot.path, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard (try? fm.contentsOfDirectory(atPath: url.path)) != nil else {
                skipped.append(url.path)
                continue
            }
            var items: [SpaceTally.Item] = []
            if spot.perSubfolder {
                let subfolders = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
                for sub in subfolders {
                    let (bytes, files) = packageSize(sub)
                    items.append(SpaceTally.Item(path: SpaceTally.normalised(sub.path), size: bytes, files: files))
                }
            } else if !spot.extensions.isEmpty {
                let walker = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { _, _ in true })
                while let item = walker?.nextObject() as? URL {
                    let values = try? item.resourceValues(forKeys: Set(keys))
                    guard spot.extensions.contains(item.pathExtension.lowercased()) else { continue }
                    if values?.isDirectory == true {
                        walker?.skipDescendants()
                        let (bytes, files) = packageSize(item)
                        items.append(SpaceTally.Item(path: SpaceTally.normalised(item.path), size: bytes, files: files, isPackage: true))
                    } else {
                        items.append(SpaceTally.Item(path: SpaceTally.normalised(item.path), size: size(values)))
                    }
                }
            } else {
                let (bytes, files) = packageSize(url)
                items.append(SpaceTally.Item(path: SpaceTally.normalised(url.path), size: bytes, files: files))
            }
            items.sort { $0.size > $1.size }
            let total = items.reduce(Int64(0)) { $0 + $1.size }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            found.append(KnownSpaceHogs.Found(spot: spot, size: total, items: items, modified: modified))
        }
        return (found, skipped)
    }
}
