import Foundation

/// Organize Files into Folders: plans and makes moves of files into subfolders (by kind, date or
/// extension) inside the folder they're in. Plain Foundation, so it is tested on Linux too.
///
/// Safety rules: files only move down into a subfolder of their own folder; nothing is ever
/// overwritten (a clash gets a Finder-style "name 2.ext"); files already in the right folder
/// stay put; and if any move fails, every move already made is undone.
public enum FileOrganizer {
    public struct Move: Sendable, Equatable {
        public let source: URL
        public let destination: URL
        /// The subfolder it goes into, relative to its folder ("Images", "2024/05").
        public let folder: String
    }

    public struct Plan: Sendable, Equatable {
        public let moves: [Move]
        /// Already in the folder they would go to.
        public let alreadyInPlace: [URL]
        /// In deeper subfolders of a dropped folder; left where they are.
        public let leftInSubfolders: [URL]
    }

    // MARK: Folder names

    public static let documentExtensions: Set<String> = [
        "pdf", "doc", "docx", "pages", "txt", "rtf", "rtfd", "md", "odt", "xls", "xlsx", "numbers", "csv", "tsv",
        "ods", "ppt", "pptx", "key", "odp", "epub", "html", "htm", "json", "xml",
    ]
    public static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "dmg", "iso", "pkg", "sit", "cab",
    ]

    /// Images, Videos, Audio, Documents, Archives or Other.
    public static func kindFolder(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        switch FileKind.of(url) {
        case .image: return "Images"
        case .video: return "Videos"
        case .audio: return "Audio"
        case .pdf: return "Documents"
        case .other:
            if documentExtensions.contains(ext) { return "Documents" }
            if archiveExtensions.contains(ext) { return "Archives" }
            return "Other"
        }
    }

    /// "JPG", "PDF", or "No extension".
    public static func extensionFolder(for url: URL) -> String {
        let ext = url.pathExtension
        return ext.isEmpty ? "No extension" : ext.uppercased()
    }

    /// "2024/05" (style "yearMonth"), "2024-05" ("yearMonthFlat") or "2024" ("year").
    public static func dateFolder(for date: Date, style: String, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month], from: date)
        let year = String(c.year ?? 1970)
        let m = c.month ?? 1
        let month = m < 10 ? "0\(m)" : "\(m)"
        switch style {
        case "year": return year
        case "yearMonthFlat": return "\(year)-\(month)"
        default: return "\(year)/\(month)"
        }
    }

    // MARK: Planning

    /// Plans the moves. When some files sit directly in the folder they all share (a dropped
    /// folder), only those are organized and files in deeper subfolders are left alone, so a
    /// second run doesn't reshuffle folders it made. Otherwise each file is organized inside
    /// its own folder.
    public static func plan(_ files: [URL], folderFor: (URL) -> String,
                            exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> Plan {
        let visible = files.map(\.standardizedFileURL).filter { !$0.lastPathComponent.hasPrefix(".") }
        let root = commonAncestor(visible.map { $0.deletingLastPathComponent() })
        let atRoot = visible.filter { root != nil && $0.deletingLastPathComponent().pathComponents == root!.pathComponents }
        let targets = atRoot.isEmpty ? visible : atRoot
        let left = atRoot.isEmpty ? [] : visible.filter { !atRoot.contains($0) }

        var moves: [Move] = []
        var inPlace: [URL] = []
        var taken = Set<String>()
        for file in targets {
            let rel = folderFor(file).split(separator: "/").map { OutputNaming.sanitize(String($0)) }
            guard !rel.isEmpty else { continue }
            let parent = file.deletingLastPathComponent()
            let parentParts = parent.pathComponents.map { $0.lowercased() }
            if parentParts.count >= rel.count && Array(parentParts.suffix(rel.count)) == rel.map({ $0.lowercased() }) {
                inPlace.append(file)
                continue
            }
            let dir = rel.reduce(parent) { $0.appendingPathComponent($1, isDirectory: true) }
            let dest = uniqueDestination(in: dir, name: file.lastPathComponent, taken: taken, exists: exists)
            taken.insert(dest.path.lowercased())
            moves.append(Move(source: file, destination: dest, folder: rel.joined(separator: "/")))
        }
        return Plan(moves: moves, alreadyInPlace: inPlace, leftInSubfolders: left)
    }

    /// "name.ext", then "name 2.ext", "name 3.ext"… Names are compared ignoring case, as the
    /// Mac's disks do, so "Photo.jpg" and "photo.jpg" never land on each other.
    static func uniqueDestination(in dir: URL, name: String, taken: Set<String>, exists: (URL) -> Bool) -> URL {
        let first = dir.appendingPathComponent(name, isDirectory: false)
        if !exists(first) && !taken.contains(first.path.lowercased()) { return first }
        let ns = name as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        var n = 2
        while true {
            let candidate = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)", isDirectory: false)
            if !exists(candidate) && !taken.contains(candidate.path.lowercased()) { return candidate }
            n += 1
        }
    }

    static func commonAncestor(_ dirs: [URL]) -> URL? {
        guard var common = dirs.first?.pathComponents else { return nil }
        for d in dirs.dropFirst() {
            let parts = d.pathComponents
            var i = 0
            while i < common.count && i < parts.count && common[i] == parts[i] { i += 1 }
            common = Array(common.prefix(i))
        }
        guard !common.isEmpty else { return nil }
        let path = common.count == 1 ? common[0] : "/" + common.dropFirst().joined(separator: "/")
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    // MARK: Moving

    /// Makes the moves. Folders are created as needed; a move never replaces a file. If anything
    /// fails, the moves already made are undone and new empty folders removed, then this throws.
    @discardableResult
    public static func apply(_ plan: Plan) throws -> [Move] {
        let fm = FileManager.default
        var done: [Move] = []
        var created: [URL] = []
        do {
            for move in plan.moves {
                let dir = move.destination.deletingLastPathComponent()
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: dir.path, isDirectory: &isDir) {
                    guard isDir.boolValue else {
                        throw ToolFailure("“\(dir.lastPathComponent)” is a file, so a folder with that name can't be made.")
                    }
                } else {
                    var missing: [URL] = []
                    var walk = dir
                    while !fm.fileExists(atPath: walk.path) && walk.pathComponents.count > 1 {
                        missing.append(walk)
                        walk = walk.deletingLastPathComponent()
                    }
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    created.append(contentsOf: missing.reversed())
                }
                guard !fm.fileExists(atPath: move.destination.path) else {
                    throw ToolFailure("“\(move.destination.lastPathComponent)” appeared in \(move.folder) while organizing.")
                }
                try fm.moveItem(at: move.source, to: move.destination)
                done.append(move)
            }
        } catch {
            for move in done.reversed() { try? fm.moveItem(at: move.destination, to: move.source) }
            for dir in created.reversed() where ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? ["?"]).isEmpty {
                try? fm.removeItem(at: dir)
            }
            let reason = (error as? ToolFailure)?.message ?? error.localizedDescription
            throw ToolFailure("Organizing stopped and every file was put back where it was.", suggestion: reason)
        }
        return done
    }

    /// "photo.jpg → Images/photo.jpg" for each move, for the result text.
    public static func describe(_ moves: [Move]) -> [String] {
        moves.map { "\($0.source.lastPathComponent) → \($0.folder)/\($0.destination.lastPathComponent)" }
    }
}
