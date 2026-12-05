import Foundation

/// Find Duplicate Files: groups files with identical contents, cheapest test first (size, then a
/// hash of the start and end, then a full hash), and decides which copy in each group stays.
/// Hashing is passed in (CryptoKit in FitTools), so this part is plain Foundation.
public enum DuplicateFinder {
    public struct File: Sendable, Hashable {
        public let url: URL
        public let size: Int64
        /// Created date, else modified date.
        public let date: Date
        /// Device and inode: two paths to the same file (a hard link) aren't duplicates.
        public let identity: String?

        public init(url: URL, size: Int64, date: Date, identity: String? = nil) {
            self.url = url
            self.size = size
            self.date = date
            self.identity = identity
        }
    }

    /// Which copy stays.
    public enum Keep: String, Sendable, CaseIterable {
        case oldest, newest, shortestName
    }

    public struct Group: Sendable, Equatable {
        /// The copy that stays first, then the extras.
        public let files: [File]
        public var kept: File { files[0] }
        public var extras: [File] { Array(files.dropFirst()) }
        public var size: Int64 { files[0].size }
        /// Space the extras take up.
        public var wasted: Int64 { size * Int64(files.count - 1) }
    }

    /// Groups of identical files, biggest waste first. Empty files are left out (they're all
    /// "identical" but take no space). `partialHash` should hash the start and end of a file,
    /// `fullHash` all of it; each is only called for files that still might match.
    public static func groups(_ files: [File], keep: Keep = .oldest,
                              partialHash: (URL) throws -> String,
                              fullHash: (URL) throws -> String,
                              progress: (Double) -> Void = { _ in }) throws -> [Group] {
        // Same file reached twice (hard links, or a folder and a file inside it both added).
        var seen = Set<String>()
        let unique = files.filter { f in
            seen.insert(f.identity ?? f.url.standardizedFileURL.path).inserted
        }
        let bySize = Dictionary(grouping: unique.filter { $0.size > 0 }, by: \.size).values.filter { $0.count > 1 }
        let totalBytes = max(1, bySize.reduce(Int64(0)) { $0 + $1.reduce(Int64(0)) { $0 + $1.size } })
        var hashedBytes: Int64 = 0

        var out: [Group] = []
        for sameSize in bySize {
            try Task.checkCancellation()
            var byPartial: [String: [File]] = [:]
            for f in sameSize { byPartial[try partialHash(f.url), default: []].append(f) }
            for candidates in byPartial.values where candidates.count > 1 {
                var byFull: [String: [File]] = [:]
                for f in candidates {
                    try Task.checkCancellation()
                    byFull[try fullHash(f.url), default: []].append(f)
                    hashedBytes += f.size
                    progress(min(0.99, Double(hashedBytes) / Double(totalBytes)))
                }
                for same in byFull.values where same.count > 1 {
                    out.append(Group(files: order(same, keep: keep)))
                }
            }
        }
        return out.sorted { ($0.wasted, $1.kept.url.path) > ($1.wasted, $0.kept.url.path) }
    }

    /// The copy to keep first: by date, or the shortest name (no " copy" or " (1)"), ties broken
    /// by the other rules and then the path, so the choice never depends on the order files came in.
    public static func order(_ files: [File], keep: Keep) -> [File] {
        func nameLength(_ f: File) -> Int { f.url.deletingPathExtension().lastPathComponent.count }
        return files.sorted { a, b in
            switch keep {
            case .oldest:
                if a.date != b.date { return a.date < b.date }
            case .newest:
                if a.date != b.date { return a.date > b.date }
            case .shortestName:
                if nameLength(a) != nameLength(b) { return nameLength(a) < nameLength(b) }
                if a.date != b.date { return a.date < b.date }
            }
            if a.url.pathComponents.count != b.url.pathComponents.count {
                return a.url.pathComponents.count < b.url.pathComponents.count
            }
            return a.url.path.localizedStandardCompare(b.url.path) == .orderedAscending
        }
    }

    /// The result text: each group with the copy kept and the extras, paths shortened to the
    /// folder everything was found in.
    public static func report(_ groups: [Group], root: URL?, moved: Set<URL>, failed: [URL: String], previewOnly: Bool) -> String {
        func show(_ url: URL) -> String {
            guard let root else { return url.path }
            let base = root.standardizedFileURL.path
            let path = url.standardizedFileURL.path
            return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : path
        }
        var lines: [String] = []
        for (i, g) in groups.enumerated() {
            lines.append("\(i + 1). \(g.files.count) copies of \(ByteSize.format(g.size)) each")
            lines.append("   Keep: \(show(g.kept.url))")
            for extra in g.extras {
                let state: String
                if let why = failed[extra.url] { state = "Not moved (\(why))" }
                else if moved.contains(extra.url) { state = "Moved to the Trash" }
                else { state = previewOnly ? "Would move to the Trash" : "Extra" }
                lines.append("   \(state): \(show(extra.url))")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// "3 groups of duplicates, 1.2 GB in extra copies".
    public static func headline(_ groups: [Group]) -> String {
        let wasted = groups.reduce(Int64(0)) { $0 + $1.wasted }
        let extras = groups.reduce(0) { $0 + $1.files.count - 1 }
        return "\(groups.count) set\(groups.count == 1 ? "" : "s") of duplicates: \(extras) extra cop\(extras == 1 ? "y" : "ies") taking \(ByteSize.format(wasted))"
    }

    /// Groups pictures whose feature-print distance is under `threshold` (union-find, so a chain of
    /// near matches is one group). `distance` is only called for pairs, never for a file with itself.
    public static func similarGroups(count: Int, threshold: Float, distance: (Int, Int) throws -> Float?) rethrows -> [[Int]] {
        var parent = Array(0..<count)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        for i in 0..<count {
            for j in (i + 1)..<count {
                guard let d = try distance(i, j), d <= threshold else { continue }
                let (a, b) = (find(i), find(j))
                if a != b { parent[b] = a }
            }
        }
        let groups = Dictionary(grouping: 0..<count, by: find).values.filter { $0.count > 1 }
        return groups.map { $0.sorted() }.sorted { $0[0] < $1[0] }
    }
}
