import Foundation
import FitCore

/// Zip & Unzip: zips files (keeping their folders) into a ZIP, optionally locked with a password
/// (AES-256, or ZipCrypto for Windows' built-in unzip), or a 7z, and can split the archive into
/// parts (`name.zip.001`…) for upload limits. Unzips ZIP, 7z, RAR and RAR5 (read-only), tar, gz
/// and more, including split and multi-volume archives, into a folder named after the archive.
/// Uses the libarchive that ships with macOS (`ArchiveEngine`).
public struct ZipUnzipTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (archives are unzipped, anything else zipped), "zip" or "unzip".
        public var mode: String = "auto"
        /// "zip" or "7z".
        public var format: String = "zip"
        /// Locks a new ZIP, or opens a locked archive. Never stored.
        public var password: String = ""
        /// "aes256" (strong) or "zipcrypto" (opens in Windows' built-in unzip; weak).
        public var encryption: String = "aes256"
        /// "none", "25mb", "100mb", "1gb", "custom", or a size like "8 MB".
        public var splitSize: String = "none"
        /// Used when splitSize is "custom".
        public var customSplitMB: Int = 50
        /// Empty names the archive after the file or folder.
        public var archiveName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var sevenZip = Options(); sevenZip.format = "7z"
            var email = Options(); email.splitSize = "25mb"
            var windows = Options(); windows.encryption = "zipcrypto"
            var unzip = Options(); unzip.mode = "unzip"
            return [
                ToolPreset("ZIP", detail: "Opens on any computer", Options()),
                ToolPreset("Email parts", detail: "ZIP in 25 MB parts", email),
                ToolPreset("For Windows", detail: "Password works in Windows' own unzip", windows),
                ToolPreset("7z", detail: "Often smaller", sevenZip),
                ToolPreset("Unzip", detail: "ZIP, 7z, RAR and more", unzip),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "zip-unzip", name: "Zip & Unzip",
                       summary: "Zip files with a password or in parts, and open ZIP, 7z and RAR archives.",
                       categories: [.files], accepts: Set(FileKind.allCases), mode: .combine,
                       keywords: ["zip", "unzip", "compress", "archive", "extract", "7z", "7zip", "rar", "unrar", "tar", "gz",
                                  "password zip", "encrypt", "aes", "expand", "decompress", "split zip"],
                       pickerRank: 90)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let mode = o.mode.lowercased()
        guard ["auto", "zip", "unzip"].contains(mode) else {
            throw ToolFailure("“\(o.mode)” isn't a mode.", suggestion: "Use auto, zip or unzip.")
        }
        let archives = job.inputs.filter(ArchivePlan.isArchive)
        let unzipping = mode == "unzip" || (mode == "auto" && archives.count == job.inputs.count)
        if unzipping {
            if let other = job.inputs.first(where: { !ArchivePlan.isArchive($0) }) {
                throw ToolFailure("“\(other.lastPathComponent)” isn't an archive, so there's nothing to unzip.",
                                  suggestion: "Add ZIP, 7z, RAR, tar or gz files, or choose Zip.")
            }
            return try unpack(job)
        }
        return try pack(job)
    }

    // MARK: Zip

    func pack(_ job: ToolJob<Options>) throws -> ToolProduct {
        let o = job.options
        guard let format = ArchiveEngine.Format(rawValue: o.format.lowercased()) else {
            throw ToolFailure("“\(o.format)” isn't an archive type FileCaddy makes.", suggestion: "Choose ZIP or 7z.")
        }
        guard let encryption = ArchiveEngine.Encryption(rawValue: o.encryption.lowercased()) else {
            throw ToolFailure("“\(o.encryption)” isn't a kind of encryption.", suggestion: "Choose AES-256 or ZipCrypto.")
        }
        let password = o.password.isEmpty ? nil : o.password
        let partBytes = try Self.partBytes(o)

        let plan = ArchivePlan.entryNames(for: job.inputs)
        let entries = Swift.zip(job.inputs, plan.names).map { ArchiveEngine.Entry(source: $0, name: $1) }
        let base = ArchivePlan.archiveBaseName(for: job.inputs, root: plan.root, chosen: o.archiveName)
        let fileName = "\(base).\(format.fileExtension)"
        let work = job.workDirectory.appendingPathComponent("zip", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let archive = work.appendingPathComponent(fileName)

        let total = max(1, job.inputs.reduce(Int64(0)) { $0 + ByteSize.of($1) })
        var read: Int64 = 0
        try ArchiveEngine.write(entries, to: archive, format: format, password: password, encryption: encryption) { n in
            read += n
            job.progress(min(0.9, Double(read) / Double(total) * 0.9))
        }

        let size = ByteSize.of(archive)
        var lock = ""
        if password != nil { lock = encryption == .aes256 ? ", locked with AES-256" : ", locked with ZipCrypto" }
        var notes = ["Zipped \(entries.count) file\(entries.count == 1 ? "" : "s") into “\(fileName)” (\(ByteSize.change(from: total, to: size)))\(lock)."]
        if password != nil && encryption == .aes256 {
            notes.append("macOS opens AES-256 ZIPs with FileCaddy, Keka or The Unarchiver; on Windows use 7-Zip. Choose ZipCrypto for Windows' own unzip.")
        }
        var detail = format.title + (password != nil ? " · \(encryption == .aes256 ? "AES-256" : "ZipCrypto")" : "")

        if let partBytes, size > partBytes {
            let parts = work.appendingPathComponent("parts", isDirectory: true)
            try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
            let split = try SplitJoinFilesTool.split(archive, partBytes: partBytes, writeChecksum: false, into: parts) { _ in }
            notes.append("Split into \(split.files.count) parts of up to \(ByteSize.format(partBytes)). Open the .001 part with FileCaddy, 7-Zip or Keka to unzip; keep the parts together.")
            detail += " · \(split.files.count) parts"
            job.progress(1)
            return ToolProduct(files: split.files, notes: notes, detail: detail)
        }
        if partBytes != nil {
            notes.append("Already under \(ByteSize.format(partBytes ?? 0)), so it wasn't split.")
        }
        job.progress(1)
        return ToolProduct(files: [ProducedFile(url: archive, preferredName: fileName)], notes: notes, detail: detail)
    }

    static func partBytes(_ o: Options) throws -> Int64? {
        let text = o.splitSize.trimmingCharacters(in: .whitespaces).lowercased()
        switch text {
        case "", "none", "off": return nil
        case "custom":
            guard o.customSplitMB >= 1 else { throw ToolFailure("Choose a part size of at least 1 MB.") }
            return Int64(o.customSplitMB) * ByteSize.mb
        default:
            guard let target = SizeTargets.resolve(text) else {
                throw ToolFailure("“\(o.splitSize)” isn't a part size.", suggestion: "Choose 25 MB, 100 MB, 1 GB or a custom size.")
            }
            guard target.bytes >= ByteSize.kb else { throw ToolFailure("Parts must be at least 1 KB.") }
            return target.bytes
        }
    }

    // MARK: Unzip

    func unpack(_ job: ToolJob<Options>) throws -> ToolProduct {
        let password = job.options.password.isEmpty ? nil : job.options.password
        let groups = ArchivePlan.archives(in: job.inputs)
        let fm = FileManager.default
        var files: [ProducedFile] = []
        var notes: [String] = []
        var formats: [String] = []

        for (i, group) in groups.enumerated() {
            let step = 1 / Double(max(groups.count, 1))
            var volumes = ArchivePlan.volumeFiles(for: group.first)
            guard !volumes.isEmpty else {
                throw ToolFailure("The first part of “\(group.name)” is missing.", suggestion: "Put all the parts in one folder and try again.")
            }
            let work = job.workDirectory.appendingPathComponent("unzip-\(i)", isDirectory: true)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)

            // Byte-split parts (.001, .002…) are one archive cut up: join them first.
            if case .numbered(let digits)? = ArchivePlan.volume(of: group.first.lastPathComponent)?.style {
                let given = job.inputs.compactMap { FileParts.parse($0.lastPathComponent) }
                    .filter { $0.base.lowercased() == group.name.lowercased() }.map(\.number)
                let joined = try SplitJoinFilesTool.join(base: group.name, digits: digits, in: group.first.deletingLastPathComponent(),
                                                         given: given, into: work) { _ in }
                volumes = [joined.file.url]
            }

            let out = work.appendingPathComponent("out", isDirectory: true)
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            let unpacked = try ArchiveEngine.extract(volumes, password: password, into: out, displayName: group.name) { f in
                job.progress((Double(i) + f) * step)
            }
            if unpacked.files == 0 && unpacked.folders == 0 {
                throw ToolFailure("“\(group.name)” is empty.", suggestion: "There was nothing inside to unpack.")
            }

            // One item at the top: save it as is (as Archive Utility does). Otherwise a folder
            // named after the archive holds everything.
            let top = (try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)) ?? []
            let name = ArchivePlan.unpackedName(for: group.name)
            if top.count == 1, let only = top.first {
                files.append(ProducedFile(url: only, preferredName: only.lastPathComponent))
            } else {
                files.append(ProducedFile(url: out, preferredName: name))
            }

            var line = "Unzipped “\(group.name)”: \(ArchivePlan.countText(files: unpacked.files, folders: unpacked.folders))."
            if volumes.count > 1 { line += " Read from \(volumes.count) parts." }
            notes.append(line)
            if unpacked.skippedUnsafe > 0 {
                notes.append("Left out \(unpacked.skippedUnsafe) item\(unpacked.skippedUnsafe == 1 ? "" : "s") whose path pointed outside the folder.")
            }
            if unpacked.skippedLinks > 0 {
                notes.append("Left out \(unpacked.skippedLinks) link\(unpacked.skippedLinks == 1 ? "" : "s") to places outside the archive.")
            }
            if !unpacked.format.isEmpty { formats.append(Self.formatTitle(unpacked.format)) }
        }
        guard !files.isEmpty else { throw ToolSkip("There was nothing to unzip.") }
        job.progress(1)
        let detail = Array(NSOrderedSet(array: formats)).compactMap { $0 as? String }.joined(separator: ", ")
        return ToolProduct(files: files, notes: notes, detail: detail.isEmpty ? nil : detail)
    }

    /// libarchive's format names ("ZIP 2.0 (deflation)", "RAR5", "7-Zip") as short labels.
    static func formatTitle(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("zip") { return "ZIP" }
        if lower.hasPrefix("rar5") { return "RAR5" }
        if lower.hasPrefix("rar") { return "RAR" }
        if lower.contains("7-zip") { return "7z" }
        if lower.contains("tar") { return "tar" }
        if lower == "raw" { return "Compressed file" }
        return name
    }
}
