import Foundation
import FitCore

/// Find Large Files: a read-only report of what's filling a folder (or the whole home folder):
/// the biggest files and folders by space on disk, plus the usual space users (old iPhone
/// backups, installers left in Downloads, Xcode build files, the Trash). Folders macOS won't let
/// FileCaddy read are listed with how to grant access. Nothing is moved or deleted; moving to the
/// Trash after review isn't in this version.
public struct FindLargeFilesTool: FileTool {
    public struct Options: ToolOptions {
        /// How many files and folders to list.
        public var top: Int = 25
        /// Look inside apps, photo libraries and other packages instead of counting each as one item.
        public var insidePackages: Bool = false
        /// Also check iPhone backups, installers in Downloads, Xcode files and the Trash.
        public var knownPlaces: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var long = Options(); long.top = 100
            var inside = Options(); inside.insidePackages = true
            var plain = Options(); plain.knownPlaces = false
            return [
                ToolPreset("What's using space", detail: "Top 25 files and folders, plus the usual space users", Options()),
                ToolPreset("Top 100", detail: "A longer list", long),
                ToolPreset("Look inside apps and libraries", detail: "List files inside packages too", inside),
                ToolPreset("Just this folder", detail: "Skip backups, installers and Xcode files", plain),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "find-large-files",
        name: "Find Large Files",
        summary: "See which files and folders are filling your Mac, plus old iPhone backups, installers and Xcode files. A report only.",
        categories: [.files],
        accepts: Set(FileKind.allCases),
        mode: .combine,
        keywords: ["find large files", "large files", "big files", "disk space", "free up space", "storage", "what is using space",
                   "disk usage", "space hog", "iphone backup", "derived data", "clean up mac", "full disk"],
        pickerRank: 96,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let top = min(max(o.top, 5), 500)
        let fm = FileManager.default
        var folders: [URL] = []
        var files: [URL] = []
        for url in job.inputs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue && !(Self.isPackage(url) && !o.insidePackages) { folders.append(url.standardizedFileURL) } else { files.append(url.standardizedFileURL) }
        }
        var notes: [String] = []
        // Files dropped from an opened folder (the app or command line expands folders): report on
        // the folder they share instead.
        if folders.isEmpty, files.count > 1, let common = Self.commonFolder(files) {
            folders = [common]
            files = []
            notes.append("Looked at the whole of “\(common.lastPathComponent)”, the folder those files are in.")
        }
        guard !folders.isEmpty || !files.isEmpty else { throw ToolSkip("Choose a folder to look in, or your home folder.") }

        let roots = folders.map { SpaceTally.normalised($0.path) }
        var tally = SpaceTally(roots: roots, keep: top)
        for (i, folder) in folders.enumerated() {
            job.status("Looking in \(folder.lastPathComponent)…")
            let base: Double = Double(i) / Double(folders.count)
            let share: Double = 0.9 / Double(folders.count)
            let report: (Int) -> Void = { count in
                job.status("Looked at \(count.formatted()) files…")
                // Grows towards the folder's share without knowing how many files there are.
                let seen: Double = Double(count) / 20_000
                let fraction: Double = 1 - 1 / (1 + seen)
                job.progress(min(0.9, base + share * fraction))
            }
            try SpaceScanner.scan(folder, into: &tally, insidePackages: o.insidePackages, isCancelled: { Task.isCancelled }, progress: report)
        }
        for file in files {
            let size = ByteSize.ofItem(file)
            tally.add(SpaceTally.Item(path: SpaceTally.normalised(file.path), size: size))
        }
        try Task.checkCancellation()

        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL
        var hogs: [KnownSpaceHogs.Found] = []
        if o.knownPlaces {
            job.status("Checking backups, installers and Xcode files…")
            let found = SpaceScanner.hogs(home: home, isCancelled: { Task.isCancelled })
            hogs = found.found
            for s in found.skipped where !tally.skipped.contains(s) { tally.addSkipped(s) }
        }
        job.progress(0.97)
        let report = SpaceReportText.make(roots: roots.isEmpty ? files.map(\.path) : roots, tally: tally, top: top, hogs: hogs,
                                          home: SpaceTally.normalised(home.path))
        notes.insert("\(ByteSize.format(tally.totalSize)) in \(tally.fileCount.formatted()) files.", at: 0)
        if let biggest = tally.biggestFiles(1).first {
            notes.append("Largest: “\((biggest.path as NSString).lastPathComponent)”, \(ByteSize.format(biggest.size)).")
        }
        let hogTotal = hogs.reduce(Int64(0)) { $0 + $1.size }
        if hogTotal > 0 { notes.append("\(ByteSize.format(hogTotal)) in backups, installers, Xcode files and the Trash.") }
        if !tally.skipped.isEmpty {
            notes.append("\(tally.skipped.count) folder\(tally.skipped.count == 1 ? "" : "s") couldn't be read; Full Disk Access lets FileCaddy include \(tally.skipped.count == 1 ? "it" : "them").")
        }
        notes.append("A report only: nothing was moved or deleted.")
        job.progress(1)
        return ToolProduct(notes: notes, text: report, detail: "\(ByteSize.format(tally.totalSize)) · read only")
    }

    static func isPackage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }

    /// The deepest folder holding all these files.
    static func commonFolder(_ files: [URL]) -> URL? {
        var common = files[0].deletingLastPathComponent().standardizedFileURL.pathComponents
        for f in files.dropFirst() {
            let parts = f.deletingLastPathComponent().standardizedFileURL.pathComponents
            var n = 0
            while n < min(common.count, parts.count) && common[n] == parts[n] { n += 1 }
            common = Array(common.prefix(n))
        }
        guard common.count > 1 else { return nil }
        return URL(fileURLWithPath: NSString.path(withComponents: common), isDirectory: true)
    }
}
