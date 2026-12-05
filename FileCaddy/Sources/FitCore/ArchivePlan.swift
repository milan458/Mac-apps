import Foundation

/// Zip & Unzip's decisions that need no archive library: which files are archives, how
/// multi-part archives group, what a new archive is called, the paths inside it, and which
/// paths in an archive are safe to unpack.
public enum ArchivePlan {
    /// Extensions Unzip opens (libarchive reads them all; RAR is read-only).
    public static let archiveExtensions: Set<String> = [
        "zip", "7z", "rar", "tar", "tgz", "tbz", "tbz2", "txz", "tlz", "gz", "bz2", "xz", "lzma", "zst",
        "cab", "iso", "cpio", "xar", "lha", "lzh", "cpgz",
    ]
    /// Single compressed files rather than archives: "notes.txt.gz" unpacks to "notes.txt".
    public static let compressedFileExtensions: Set<String> = ["gz", "bz2", "xz", "lzma", "zst"]

    /// An archive, or one part of a split or multi-volume one.
    public static func isArchive(_ url: URL) -> Bool {
        volume(of: url.lastPathComponent) != nil
    }

    // MARK: Volumes

    /// Where one file sits in an archive: the name of the whole archive, and this file's place.
    public struct Volume: Sendable, Equatable {
        public enum Style: Sendable, Equatable {
            /// A complete archive in one file.
            case single
            /// "photos.zip.001", "photos.zip.002": byte-split parts (7-Zip, Split & Join Files).
            case numbered(digits: Int)
            /// "film.part1.rar", "film.part2.rar".
            case rarParts(digits: Int)
            /// "film.rar", "film.r00", "film.r01": older RAR volumes (the .rar comes first).
            case rarOld
        }

        /// The archive's own name, as if it were one file ("photos.zip", "film.rar").
        public let archiveName: String
        /// 1 for the first (or only) file.
        public let number: Int
        public let style: Style
    }

    public static func volume(of fileName: String) -> Volume? {
        let lower = fileName.lowercased()
        let ext = (lower as NSString).pathExtension
        if let part = FileParts.parse(fileName) {
            let inner = (part.base.lowercased() as NSString).pathExtension
            guard archiveExtensions.contains(inner) else { return nil }
            return Volume(archiveName: part.base, number: part.number, style: .numbered(digits: part.digits))
        }
        if ext == "rar" {
            let stem = (fileName as NSString).deletingPathExtension
            if let r = stem.range(of: #"\.part([0-9]+)$"#, options: [.regularExpression, .caseInsensitive]) {
                let digits = stem[r].dropFirst(5)
                let base = String(stem[..<r.lowerBound])
                return Volume(archiveName: base + ".rar", number: Int(digits) ?? 1, style: .rarParts(digits: digits.count))
            }
            return Volume(archiveName: fileName, number: 1, style: .single)
        }
        if ext.count == 3, ext.hasPrefix("r"), let n = Int(ext.dropFirst()), ext.dropFirst().allSatisfy(\.isNumber) {
            let base = (fileName as NSString).deletingPathExtension
            return Volume(archiveName: base + ".rar", number: n + 2, style: .rarOld)
        }
        guard archiveExtensions.contains(ext) else { return nil }
        return Volume(archiveName: fileName, number: 1, style: .single)
    }

    /// The files of one archive, in reading order, found next to `first`: parts from 1 up to the
    /// first gap. A single-file archive is just itself.
    public static func volumeFiles(for url: URL,
                                   exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> [URL] {
        guard let v = volume(of: url.lastPathComponent) else { return [url] }
        let dir = url.deletingLastPathComponent()
        switch v.style {
        case .single:
            guard url.pathExtension.lowercased() == "rar" else { return [url] }
            // An old-style first volume with .r00 next to it.
            let base = (v.archiveName as NSString).deletingPathExtension
            var out = [url]
            var n = 0
            while n < 1000 {
                let next = dir.appendingPathComponent(base + ".r" + String(format: "%02d", n))
                guard exists(next) else { break }
                out.append(next)
                n += 1
            }
            return out
        case .numbered(let digits):
            return FileParts.siblings(of: v.archiveName, digits: digits, in: dir, exists: exists)
        case .rarParts(let digits):
            let base = (v.archiveName as NSString).deletingPathExtension
            var out: [URL] = []
            var n = 1
            while n < 10_000 {
                let num = String(n)
                let name = "\(base).part\(String(repeating: "0", count: max(0, digits - num.count)) + num).rar"
                let next = dir.appendingPathComponent(name)
                guard exists(next) else { break }
                out.append(next)
                n += 1
            }
            return out
        case .rarOld:
            let first = dir.appendingPathComponent(v.archiveName)
            return volumeFiles(for: first, exists: exists)
        }
    }

    /// Groups dropped files into archives: parts of one archive become one entry (keyed by its
    /// first file), however many of its parts were dropped. Order follows the first appearance.
    public static func archives(in urls: [URL]) -> [(name: String, first: URL)] {
        var out: [(name: String, first: URL)] = []
        var seen = Set<String>()
        for url in urls {
            guard let v = volume(of: url.lastPathComponent) else { continue }
            let dir = url.deletingLastPathComponent()
            let key = dir.appendingPathComponent(v.archiveName).standardizedFileURL.path.lowercased()
            guard seen.insert(key).inserted else { continue }
            let first: URL
            switch v.style {
            case .single, .rarOld: first = dir.appendingPathComponent(v.archiveName)
            case .numbered(let digits): first = dir.appendingPathComponent(FileParts.name(base: v.archiveName, number: 1, digits: digits))
            case .rarParts(let digits):
                let base = (v.archiveName as NSString).deletingPathExtension
                first = dir.appendingPathComponent("\(base).part\(String(repeating: "0", count: max(0, digits - 1)))1.rar")
            }
            out.append((v.archiveName, first))
        }
        return out
    }

    /// The folder (or file) name for an unpacked archive: "photos.tar.gz" → "photos".
    public static func unpackedName(for archiveName: String) -> String {
        var name = archiveName
        let lower = name.lowercased()
        for double in [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lzma"] where lower.hasSuffix(double) {
            return String(name.dropLast(double.count))
        }
        let ext = (name as NSString).pathExtension
        if !ext.isEmpty { name = (name as NSString).deletingPathExtension }
        return name.isEmpty ? "Unzipped" : name
    }

    // MARK: Zipping

    /// The folder every input is inside, and each input's path relative to it ("Trip/day1.jpg").
    /// A single file is stored by its name alone.
    public static func entryNames(for files: [URL]) -> (root: URL, names: [String]) {
        let paths = files.map { $0.standardizedFileURL.pathComponents }
        guard let firstParent = paths.first?.dropLast() else { return (URL(fileURLWithPath: "/"), []) }
        var common = Array(firstParent)
        for p in paths.dropFirst() {
            let parent = p.dropLast()
            var n = 0
            while n < common.count && n < parent.count && common[n] == parent[n] { n += 1 }
            common = Array(common.prefix(n))
        }
        let root = URL(fileURLWithPath: NSString.path(withComponents: common.isEmpty ? ["/"] : common), isDirectory: true)
        let names = paths.map { $0.dropFirst(common.count).joined(separator: "/") }
        return (root, names)
    }

    /// A new archive's name without its extension: the file's name for one file, else the name
    /// of the folder they're all in ("Trip"), else "Archive".
    public static func archiveBaseName(for files: [URL], root: URL, chosen: String = "") -> String {
        var typed = chosen.trimmingCharacters(in: .whitespacesAndNewlines)
        for ext in [".zip", ".7z"] where typed.lowercased().hasSuffix(ext) { typed = String(typed.dropLast(ext.count)) }
        if !typed.isEmpty { return OutputNaming.sanitize(typed) }
        if files.count == 1, let only = files.first {
            let base = only.deletingPathExtension().lastPathComponent
            return OutputNaming.sanitize(base.isEmpty ? only.lastPathComponent : base)
        }
        let folder = root.lastPathComponent
        return folder.isEmpty || folder == "/" ? "Archive" : OutputNaming.sanitize(folder)
    }

    // MARK: Unzipping safely

    /// The path components to unpack an entry to, or nil to skip it. Absolute paths and "..",
    /// which could write outside the destination, are dropped; so are macOS's "__MACOSX"
    /// resource-fork copies and "._name" files.
    public static func safeComponents(_ entryPath: String) -> [String]? {
        let unified = entryPath.replacingOccurrences(of: "\\", with: "/")
        var out: [String] = []
        for part in unified.split(separator: "/", omittingEmptySubsequences: true) {
            let s = String(part)
            if s == "." || s == ".." { continue }
            out.append(s.replacingOccurrences(of: ":", with: "-"))
        }
        guard let last = out.last else { return nil }
        if out.first == "__MACOSX" || last.hasPrefix("._") || last == ".DS_Store" { return nil }
        return out
    }

    /// Whether a link stored at `entry` (components below the destination) pointing at `target`
    /// stays inside the destination. Absolute targets never do. ".." is only allowed at the start,
    /// where it climbs the link's own (real) folders: after a name it would climb from wherever
    /// that name leads, which another link could make somewhere else. Unzip makes links last,
    /// once every real folder exists, so a target of names after the climb can't lead outside.
    public static func linkStaysInside(entry: [String], target: String) -> Bool {
        guard !target.hasPrefix("/"), !target.isEmpty else { return false }
        var depth = entry.count - 1
        var climbing = true
        for part in target.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..":
                guard climbing, depth > 0 else { return false }
                depth -= 1
            default: climbing = false
            }
        }
        return true
    }

    /// Plain-language name of what was found inside, for the result line.
    public static func countText(files: Int, folders: Int) -> String {
        var parts = ["\(files) file\(files == 1 ? "" : "s")"]
        if folders > 0 { parts.append("\(folders) folder\(folders == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }
}
