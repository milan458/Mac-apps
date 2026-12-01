import Foundation
import FitCore

/// File Checksums: MD5, SHA-1 and SHA-256 of any file, streamed with CryptoKit so big files
/// never load into memory. Optionally checks against a hash pasted from a download page (or a
/// whole `shasum` list): a match is noted, a mismatch fails the file with both hashes shown.
/// Writes a checksum file (`name.ext.sha256`, which `shasum -c` can check) and returns the
/// hashes as text to copy.
public struct FileChecksumsTool: FileTool {
    public struct Options: ToolOptions {
        public var md5: Bool = false
        public var sha1: Bool = false
        public var sha256: Bool = true
        /// A hash, or lines of a checksum file, to check the files against.
        public var compareWith: String = ""
        /// Save a checksum file next to the results.
        public var saveChecksumFile: Bool = true

        public init() {}

        public var algorithms: [ChecksumAlgorithm] {
            var out: [ChecksumAlgorithm] = []
            if md5 { out.append(.md5) }
            if sha1 { out.append(.sha1) }
            if sha256 { out.append(.sha256) }
            return out
        }

        public static var presets: [ToolPreset<Options>] {
            var all = Options(); all.md5 = true; all.sha1 = true
            var check = Options(); check.saveChecksumFile = false
            return [
                ToolPreset("SHA-256", detail: "Saves a .sha256 file", Options()),
                ToolPreset("MD5, SHA-1 and SHA-256", detail: "All three in one file", all),
                ToolPreset("Just show", detail: "Nothing saved; copy the result", check),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "file-checksums", name: "File Checksums",
                       summary: "Get the MD5, SHA-1 or SHA-256 of any file, and check it against the expected one.",
                       categories: [.files], accepts: Set(FileKind.allCases),
                       keywords: ["hash", "checksum", "md5", "sha1", "sha256", "verify", "integrity", "download"],
                       pickerRank: 92)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let chosen = o.algorithms
        guard !chosen.isEmpty else {
            throw ToolFailure("Choose at least one checksum: MD5, SHA-1 or SHA-256.")
        }
        let pasted = o.compareWith.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = Checksums.expected(in: pasted)
        if !pasted.isEmpty && expected.isEmpty {
            throw ToolFailure("“Compare with” doesn't contain an MD5, SHA-1 or SHA-256 checksum.",
                              suggestion: "Paste the 32, 40 or 64 character code from the download page.")
        }

        // Also compute whatever the pasted hash needs, even if it wasn't ticked.
        var needed = Set(chosen)
        for alg in expected.compactMap(\.algorithm) { needed.insert(alg) }
        let hashes = try FileHasher.hash(input, algorithms: needed) { job.progress($0 * 0.95) }

        var lines = ["\(name) (\(ByteSize.format(ByteSize.of(input))))"]
        lines += chosen.compactMap { alg in hashes[alg].map { "\(alg.title): \($0)" } }
        var notes: [String] = []
        switch Checksums.verdict(fileName: name, hashes: hashes, expected: expected) {
        case .match(let alg)?:
            lines.append("Matches the expected \(alg.title).")
            notes.append("Matches the expected \(alg.title).")
        case .mismatch(let want, let alg)?:
            throw ToolFailure("“\(name)” doesn't match the expected \(alg.title).",
                              suggestion: "Expected \(want), got \(hashes[alg] ?? "nothing"). The file may be damaged, incomplete or a different version; download it again.")
        case .notListed?:
            lines.append("The pasted list has no checksum for this file.")
            notes.append("The pasted list has no checksum for this file.")
        case nil:
            break
        }

        var files: [ProducedFile] = []
        if o.saveChecksumFile {
            let contents = Checksums.fileContents(fileName: name, hashes: hashes, algorithms: chosen)
            let fileName = chosen.count == 1 ? "\(name).\(chosen[0].fileExtension)" : "\(name)-checksums.txt"
            let url = job.output(named: "checksums-\(UUID().uuidString).txt")
            try Data(contents.utf8).write(to: url)
            files.append(ProducedFile(url: url, preferredName: fileName))
        }
        job.progress(1)
        let shown = chosen.last.flatMap { alg in hashes[alg].map { "\(alg.title) \($0.prefix(16))…" } }
        return ToolProduct(files: files, notes: notes, text: lines.joined(separator: "\n"), detail: shown)
    }
}
