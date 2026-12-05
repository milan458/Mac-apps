import CryptoKit
import Foundation
import FitCore
import Vision

/// Find Duplicate Files: finds files with identical contents among the files and folders given
/// (same size, then a SHA-256 of the first and last 64 KB, then a full SHA-256 with CryptoKit),
/// keeps one copy of each (the oldest by default) and, unless List only is on, moves the extras
/// to the Trash, never deleting anything. Optionally lists similar photos too (Vision feature
/// prints), which are never moved.
public struct FindDuplicateFilesTool: FileTool {
    public struct Options: ToolOptions {
        /// List the duplicates without moving anything.
        public var previewOnly: Bool = true
        /// "oldest", "newest" or "shortestName": which copy stays.
        public var keep: String = "oldest"
        /// Also list photos that look alike (resized, re-saved, bursts). They're never moved.
        public var similarPhotos: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var trash = Options(); trash.previewOnly = false
            var photos = Options(); photos.similarPhotos = true
            return [
                ToolPreset("List duplicates", detail: "Moves nothing", Options()),
                ToolPreset("Move extras to the Trash", detail: "Keeps the oldest copy", trash),
                ToolPreset("Similar photos too", detail: "Lists look-alike photos", photos),
            ]
        }
    }

    /// Feature-print distance under which two photos count as similar (revision 2 prints).
    /// Measured on macOS 15: a photo re-saved in another format is about 0.1 from the original,
    /// a smaller, rougher JPG of it about 0.5, and unrelated pictures 0.85 or more.
    static let similarThreshold: Float = 0.6
    /// Comparing photos is pairwise, so very large sets are cut down.
    static let maxPhotos = 2_000

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "find-duplicate-files", name: "Find Duplicate Files",
                       summary: "Find identical files by their contents and move the extra copies to the Trash.",
                       categories: [.files], accepts: Set(FileKind.allCases), mode: .combine,
                       keywords: ["duplicate", "duplicates", "dupes", "identical", "same files", "copies", "free up space",
                                  "clean up", "trash", "similar photos", "doubles"],
                       pickerRank: 95, changesOriginals: true)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard let keep = DuplicateFinder.Keep(rawValue: o.keep) else {
            throw ToolFailure("“\(o.keep)” isn't a choice for which copy to keep.", suggestion: "Use oldest, newest or shortestName.")
        }
        let files = job.inputs.map(Self.describe)
        let totalBytes = files.reduce(Int64(0)) { $0 + $1.size }
        let root = files.count > 1 ? ArchivePlan.entryNames(for: job.inputs).root : nil
        job.status("Comparing \(files.count) files…")

        let groups = try DuplicateFinder.groups(files, keep: keep, partialHash: Self.partialHash, fullHash: Self.fullHash) {
            job.progress($0 * (o.similarPhotos ? 0.5 : 0.95))
        }

        var moved = Set<URL>()
        var failed: [URL: String] = [:]
        if !o.previewOnly {
            for extra in groups.flatMap(\.extras) {
                try Task.checkCancellation()
                guard ByteSize.of(extra.url) == extra.size else {
                    failed[extra.url] = "it changed while checking"
                    continue
                }
                do {
                    try FileManager.default.trashItem(at: extra.url, resultingItemURL: nil)
                    moved.insert(extra.url)
                } catch {
                    failed[extra.url] = "this disk has no Trash, or the file is locked"
                }
            }
        }

        var similar: [[URL]] = []
        var comparedNone = false
        var notes: [String] = []
        if o.similarPhotos {
            job.status("Comparing photos…")
            let extras = Set(groups.flatMap(\.extras).map(\.url))
            var photos = job.inputs.filter { FileKind.of($0) == .image && !extras.contains($0) }
            if photos.count > Self.maxPhotos {
                notes.append("Compared the first \(Self.maxPhotos) of \(photos.count) photos for look-alikes.")
                photos = Array(photos.prefix(Self.maxPhotos))
            }
            let compared = try Self.similarPhotos(photos) { job.progress(0.5 + $0 * 0.45) }
            similar = compared.groups
            if compared.unreadable > 0 {
                notes.append("Couldn't compare \(compared.unreadable) of \(photos.count) photos for look-alikes (macOS couldn't analyse them).")
            }
            if compared.unreadable == photos.count && photos.count > 1 { comparedNone = true }
        }

        var lines: [String] = []
        let summary = groups.isEmpty
            ? "No duplicates among \(files.count) file\(files.count == 1 ? "" : "s") (\(ByteSize.format(totalBytes)))."
            : DuplicateFinder.headline(groups) + "."
        lines.append(summary)
        notes.insert(summary, at: 0)
        if !groups.isEmpty {
            if o.previewOnly {
                notes.append("Nothing was moved. Turn off List only to move the extra copies to the Trash.")
            } else {
                notes.append("Moved \(moved.count) extra cop\(moved.count == 1 ? "y" : "ies") to the Trash. Put Back in the Trash restores them.")
                if !failed.isEmpty { notes.append("\(failed.count) couldn't be moved; see the list.") }
            }
            lines.append("")
            lines.append(DuplicateFinder.report(groups, root: root, moved: moved, failed: failed, previewOnly: o.previewOnly))
        }
        if o.similarPhotos {
            lines.append("")
            if comparedNone {
                lines.append("Couldn't compare the photos for look-alikes on this Mac.")
            } else if similar.isEmpty {
                lines.append("No look-alike photos.")
            } else {
                lines.append("Photos that look alike (not identical, so nothing was moved; check them yourself):")
                for (i, group) in similar.enumerated() {
                    lines.append("\(i + 1). " + group.map { Self.show($0, root: root) }.joined(separator: ", "))
                }
                notes.append("\(similar.count) set\(similar.count == 1 ? "" : "s") of look-alike photos listed; they're never moved.")
            }
        }
        job.progress(1)
        let wasted = groups.reduce(Int64(0)) { $0 + $1.wasted }
        let detail = groups.isEmpty ? "No duplicates" : "\(groups.count) set\(groups.count == 1 ? "" : "s") · \(ByteSize.format(wasted)) in extra copies"
        return ToolProduct(notes: notes, text: lines.joined(separator: "\n"), detail: detail)
    }

    static func describe(_ url: URL) -> DuplicateFinder.File {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let date = (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date) ?? .distantPast
        var identity: String?
        if let dev = attrs?[.systemNumber] as? NSNumber, let ino = attrs?[.systemFileNumber] as? NSNumber {
            identity = "\(dev.int64Value):\(ino.int64Value)"
        }
        return DuplicateFinder.File(url: url, size: size, date: date, identity: identity)
    }

    static func show(_ url: URL, root: URL?) -> String {
        guard let root else { return url.lastPathComponent }
        let base = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : path
    }

    // MARK: Hashing

    static let edgeBytes = 64 * 1024

    /// SHA-256 of the first and last 64 KB (the whole file when it's smaller than that).
    static func partialHash(_ url: URL) throws -> String {
        guard let handle = FileHandle(forReadingAtPath: url.path) else { throw ToolFailure.unreadable(url) }
        defer { try? handle.close() }
        var hasher = SHA256()
        let size = ByteSize.of(url)
        if let head = try handle.read(upToCount: edgeBytes) { hasher.update(data: head) }
        if size > Int64(edgeBytes * 2) {
            try handle.seek(toOffset: UInt64(size - Int64(edgeBytes)))
            if let tail = try handle.read(upToCount: edgeBytes) { hasher.update(data: tail) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func fullHash(_ url: URL) throws -> String {
        try FileHasher.hash(url, algorithms: [.sha256])[.sha256] ?? ""
    }

    // MARK: Similar photos

    /// Groups of look-alike photos, and how many photos Vision couldn't analyse.
    static func similarPhotos(_ urls: [URL], progress: (Double) -> Void) throws -> (groups: [[URL]], unreadable: Int) {
        guard urls.count > 1 else { return ([], 0) }
        var prints: [VNFeaturePrintObservation?] = []
        for (i, url) in urls.enumerated() {
            try Task.checkCancellation()
            prints.append(try? featurePrint(url))
            progress(Double(i + 1) / Double(urls.count) * 0.8)
        }
        let groups = DuplicateFinder.similarGroups(count: urls.count, threshold: similarThreshold) { i, j -> Float? in
            guard let a = prints[i], let b = prints[j] else { return nil }
            var d: Float = 0
            do { try a.computeDistance(&d, to: b) } catch { return nil }
            return d
        }
        progress(1)
        return (groups.map { $0.map { urls[$0] } }, prints.filter { $0 == nil }.count)
    }

    /// Vision's feature print of a photo, from a small copy (fast, and size doesn't matter to it).
    static func featurePrint(_ url: URL) throws -> VNFeaturePrintObservation? {
        let loaded = try ImageIOSupport.load(url, maxPixelSize: 512)
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        let handler = VNImageRequestHandler(cgImage: loaded.image, options: [:])
        try handler.perform([request])
        return request.results?.first
    }
}
