import Foundation
import FitCore

/// Split & Join Files: splits any file into numbered parts no bigger than a size you pick
/// (`name.ext.001`, `.002`…, the format `cat` and 7-Zip understand), with a small
/// `name.ext.sha256` file recording the original's size, part count and SHA-256. Joining takes
/// the parts (any of them; the rest are found next to it) and rebuilds the original, checking
/// the size and checksum when that file is there. Originals and parts are only read.
public struct SplitJoinFilesTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (numbered parts are joined, other files split), "split" or "join".
        public var mode: String = "auto"
        /// "10mb", "25mb", "100mb", "custom", or a size like "8 MB".
        public var partSize: String = "25mb"
        /// Used when partSize is "custom".
        public var customSizeMB: Int = 50
        /// Save `name.ext.sha256` with the parts, so a join can be checked.
        public var writeChecksum: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func parts(_ size: String) -> Options { var o = Options(); o.partSize = size; return o }
            var join = Options(); join.mode = "join"
            return [
                ToolPreset("Email", detail: "25 MB parts", parts("25mb")),
                ToolPreset("10 MB parts", detail: "Small upload limits", parts("10mb")),
                ToolPreset("100 MB parts", detail: "Cloud and USB transfers", parts("100mb")),
                ToolPreset("Join parts", detail: "Rebuild from .001, .002…", join),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "split-join-files", name: "Split & Join Files",
                       summary: "Split any file into parts under a size you pick, and join them back.",
                       categories: [.files], accepts: Set(FileKind.allCases), mode: .combine,
                       keywords: ["split", "join", "chunks", "parts", "large file", "001", "size limit", "rejoin", "combine parts"],
                       pickerRank: 94)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let mode = o.mode.lowercased()
        guard ["auto", "split", "join"].contains(mode) else {
            throw ToolFailure("“\(o.mode)” isn't a mode.", suggestion: "Use auto, split or join.")
        }
        let fm = FileManager.default
        let inputNames = Set(job.inputs.map { $0.standardizedFileURL.path })

        // Sort the inputs into files to split and groups of parts to join.
        var toSplit: [URL] = []
        var groups: [String: (dir: URL, part: FileParts.PartName, given: [Int])] = [:]
        var groupOrder: [String] = []
        var notParts: [URL] = []
        for url in job.inputs {
            let name = url.lastPathComponent
            let dir = url.deletingLastPathComponent()
            if mode != "split" && url.pathExtension.lowercased() == "sha256" {
                // The checksum file of a split: used by the join, not a file to split.
                let base = String(name.dropLast(".sha256".count))
                let first = dir.appendingPathComponent(FileParts.name(base: base, number: 1, digits: 3)).standardizedFileURL.path
                if fm.fileExists(atPath: first) || inputNames.contains(first) { continue }
            }
            if mode != "split", let part = FileParts.parse(name) {
                let key = dir.appendingPathComponent(part.base).path + "#\(part.digits)"
                if groups[key] == nil {
                    groups[key] = (dir, part, [])
                    groupOrder.append(key)
                }
                groups[key]?.given.append(part.number)
            } else if mode == "join" {
                notParts.append(url)
            } else {
                toSplit.append(url)
            }
        }
        if let bad = notParts.first {
            throw ToolFailure("“\(bad.lastPathComponent)” isn't a numbered part like name.zip.001, so there's nothing to join.",
                              suggestion: "Add the .001, .002… parts, or choose Split.")
        }

        let partBytes = try toSplit.isEmpty ? 0 : Self.partBytes(o)
        let totalBytes = max(1, job.inputs.reduce(Int64(0)) { $0 + ByteSize.of($1) })
        var doneBytes: Int64 = 0
        let report: (Int64) -> Void = { n in
            doneBytes += n
            job.progress(min(0.99, Double(doneBytes) / Double(totalBytes)))
        }

        var files: [ProducedFile] = []
        var notes: [String] = []
        var skipped: [String] = []
        for (i, url) in toSplit.enumerated() {
            let size = ByteSize.of(url)
            guard size > partBytes else {
                skipped.append("“\(url.lastPathComponent)” is already \(ByteSize.format(size)), under \(ByteSize.format(partBytes)), so it wasn't split.")
                continue
            }
            let work = job.workDirectory.appendingPathComponent("split-\(i)", isDirectory: true)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let made = try Self.split(url, partBytes: partBytes, writeChecksum: o.writeChecksum, into: work, progress: report)
            files += made.files
            notes.append(made.note)
        }
        for (i, key) in groupOrder.enumerated() {
            guard let g = groups[key] else { continue }
            let work = job.workDirectory.appendingPathComponent("join-\(i)", isDirectory: true)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let made = try Self.join(base: g.part.base, digits: g.part.digits, in: g.dir, given: g.given, into: work, progress: report)
            files.append(made.file)
            notes.append(made.note)
        }
        if files.isEmpty {
            throw ToolSkip(skipped.first ?? "There was nothing to split or join.")
        }
        notes += skipped
        job.progress(1)
        return ToolProduct(files: files, notes: notes)
    }

    // MARK: Split

    static func partBytes(_ o: Options) throws -> Int64 {
        let text = o.partSize.trimmingCharacters(in: .whitespaces)
        if text.lowercased() == "custom" {
            guard o.customSizeMB >= 1 else { throw ToolFailure("Choose a part size of at least 1 MB.") }
            return Int64(o.customSizeMB) * ByteSize.mb
        }
        guard let target = SizeTargets.resolve(text) else {
            throw ToolFailure("“\(o.partSize)” isn't a part size.", suggestion: "Choose 10 MB, 25 MB, 100 MB or a custom size.")
        }
        guard target.bytes >= ByteSize.kb else { throw ToolFailure("Parts must be at least 1 KB.") }
        return target.bytes
    }

    static func split(_ url: URL, partBytes: Int64, writeChecksum: Bool, into work: URL,
                      progress: (Int64) -> Void) throws -> (files: [ProducedFile], note: String) {
        let name = url.lastPathComponent
        let size = ByteSize.of(url)
        let count = FileParts.count(fileSize: size, partSize: partBytes)
        guard count <= 9_999 else {
            throw ToolFailure("“\(name)” would make \(count) parts.", suggestion: "Choose a bigger part size.")
        }
        let digits = FileParts.digits(forCount: count)
        let reader: FileHandle
        do { reader = try FileHandle(forReadingFrom: url) } catch { throw ToolFailure.unreadable(url) }
        defer { try? reader.close() }

        var hasher = FileHasher([.sha256])
        var files: [ProducedFile] = []
        var written: Int64 = 0
        for n in 1...count {
            let partName = FileParts.name(base: name, number: n, digits: digits)
            let partURL = work.appendingPathComponent(partName, isDirectory: false)
            guard FileManager.default.createFile(atPath: partURL.path, contents: nil) else {
                throw ToolFailure("Couldn't write a part to the temporary folder.", suggestion: "Check your disk has free space.")
            }
            let writer = try FileHandle(forWritingTo: partURL)
            var remaining = partBytes
            do {
                while remaining > 0 {
                    try Task.checkCancellation()
                    let chunk: Data? = try autoreleasepool {
                        try reader.read(upToCount: Int(min(Int64(FileHasher.chunkSize), remaining)))
                    }
                    guard let data = chunk, !data.isEmpty else { break }
                    try writer.write(contentsOf: data)
                    hasher.update(data)
                    remaining -= Int64(data.count)
                    written += Int64(data.count)
                    progress(Int64(data.count))
                }
                try writer.close()
            } catch {
                try? writer.close()
                throw error
            }
            files.append(ProducedFile(url: partURL, preferredName: partName))
        }
        guard written == size else {
            throw ToolFailure("“\(name)” changed size while it was being split, so the parts weren't saved.",
                              suggestion: "Wait until it has finished copying or downloading, then try again.")
        }
        if writeChecksum, let sha = hasher.finalize()[.sha256] {
            let manifest = FileParts.Manifest(fileName: name, bytes: size, parts: count, sha256: sha)
            let sidecar = work.appendingPathComponent(FileParts.manifestName(for: name), isDirectory: false)
            try Data(FileParts.manifestText(manifest).utf8).write(to: sidecar)
            files.append(ProducedFile(url: sidecar))
        }
        let note = "Split “\(name)” into \(count) parts of up to \(ByteSize.format(partBytes))"
            + (writeChecksum ? ", with a checksum file for joining." : ".")
        return (files, note)
    }

    // MARK: Join

    static func join(base: String, digits: Int, in dir: URL, given: [Int], into work: URL,
                     progress: (Int64) -> Void) throws -> (file: ProducedFile, note: String) {
        let fm = FileManager.default
        let parts = FileParts.siblings(of: base, digits: digits, in: dir)
        guard !parts.isEmpty else {
            throw ToolFailure("Part \(FileParts.name(base: base, number: 1, digits: digits)) is missing, so “\(base)” can't be rebuilt.",
                              suggestion: "Put all the parts in one folder and try again.")
        }
        if let highest = given.max(), highest > parts.count {
            throw ToolFailure("Part \(FileParts.name(base: base, number: parts.count + 1, digits: digits)) is missing, so “\(base)” can't be rebuilt.",
                              suggestion: "Put all the parts in one folder and try again.")
        }

        let manifestURL = dir.appendingPathComponent(FileParts.manifestName(for: base), isDirectory: false)
        let manifest = (try? String(contentsOf: manifestURL, encoding: .utf8)).flatMap(FileParts.parseManifest)
        let sizes = parts.map { ByteSize.of($0) }
        let total = sizes.reduce(0, +)
        if let m = manifest, m.parts > 0, m.parts != parts.count {
            let missing = FileParts.name(base: base, number: parts.count + 1, digits: digits)
            throw ToolFailure("Found \(parts.count) parts of “\(base)”, but it was split into \(m.parts).",
                              suggestion: m.parts > parts.count ? "Part \(missing) and after are missing." : "There are extra parts in the folder.")
        }
        if let m = manifest, m.bytes > 0, m.bytes != total {
            throw ToolFailure("The parts of “\(base)” add up to \(total) bytes, but the original was \(m.bytes).",
                              suggestion: "A part is damaged or incomplete; copy it again.")
        }
        var notes: [String] = []
        if let first = sizes.first, sizes.dropLast().contains(where: { $0 != first }) || (sizes.last ?? 0) > first {
            notes.append("The parts aren't all the same size; if the result doesn't open, check each part copied completely.")
        }

        let out = work.appendingPathComponent(base, isDirectory: false)
        guard fm.createFile(atPath: out.path, contents: nil) else {
            throw ToolFailure("Couldn't write to the temporary folder.", suggestion: "Check your disk has free space.")
        }
        let writer = try FileHandle(forWritingTo: out)
        var hasher = FileHasher([.sha256])
        do {
            for part in parts {
                try FileHasher.readChunks(of: part) { data in
                    try writer.write(contentsOf: data)
                    hasher.update(data)
                    progress(Int64(data.count))
                }
            }
            try writer.close()
        } catch {
            try? writer.close()
            throw error
        }
        let sha = hasher.finalize()[.sha256] ?? ""
        if let m = manifest {
            guard m.sha256 == sha else {
                throw ToolFailure("The joined “\(base)” doesn't match the checksum saved when it was split, so it wasn't saved.",
                                  suggestion: "A part is damaged or from a different file. Expected SHA-256 \(m.sha256), got \(sha).")
            }
            notes.insert("Joined \(parts.count) parts into “\(base)”. Size and SHA-256 match the original.", at: 0)
        } else {
            notes.insert("Joined \(parts.count) parts into “\(base)”. No checksum file was next to the parts, so only the part numbers were checked.", at: 0)
        }
        return (ProducedFile(url: out, preferredName: base), notes.joined(separator: " "))
    }
}
