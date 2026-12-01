import Foundation

public enum ChecksumAlgorithm: String, Codable, Sendable, CaseIterable {
    case md5, sha1, sha256

    /// "SHA-256", as download pages write it.
    public var title: String {
        switch self {
        case .md5: return "MD5"
        case .sha1: return "SHA-1"
        case .sha256: return "SHA-256"
        }
    }

    /// The tag in BSD-style lines: "SHA256 (file) = …".
    public var tag: String {
        switch self {
        case .md5: return "MD5"
        case .sha1: return "SHA1"
        case .sha256: return "SHA256"
        }
    }

    public var fileExtension: String { rawValue }

    public var hexLength: Int {
        switch self {
        case .md5: return 32
        case .sha1: return 40
        case .sha256: return 64
        }
    }

    public static func forHexLength(_ n: Int) -> ChecksumAlgorithm? {
        allCases.first { $0.hexLength == n }
    }
}

/// Checksum reports and checking against a hash someone pasted. Hashing itself is CryptoKit
/// (FitTools); this part is plain Foundation so it is tested on Linux too.
public enum Checksums {
    public struct Expected: Sendable, Equatable {
        /// Lowercase hex.
        public let hash: String
        /// The file the hash is for, when the pasted text says ("hash  name" lines).
        public let fileName: String?

        public init(hash: String, fileName: String? = nil) {
            self.hash = hash.lowercased()
            self.fileName = fileName
        }

        public var algorithm: ChecksumAlgorithm? { ChecksumAlgorithm.forHexLength(hash.count) }
    }

    public enum Verdict: Sendable, Equatable {
        case match(ChecksumAlgorithm)
        case mismatch(expected: String, algorithm: ChecksumAlgorithm)
        /// The pasted list names other files but not this one.
        case notListed
    }

    static let bsdLine = try? NSRegularExpression(pattern: #"^(MD5|SHA1|SHA-1|SHA256|SHA-256|SHA2-256)\s*\((.*)\)\s*=\s*([0-9A-Fa-f]+)\s*$"#,
                                                  options: [.caseInsensitive])
    static let gnuLine = try? NSRegularExpression(pattern: #"^([0-9A-Fa-f]{64}|[0-9A-Fa-f]{40}|[0-9A-Fa-f]{32})\s+\*?(.+?)\s*$"#)
    static let bareHash = try? NSRegularExpression(pattern: #"(?<![0-9A-Fa-f])([0-9A-Fa-f]{64}|[0-9A-Fa-f]{40}|[0-9A-Fa-f]{32})(?![0-9A-Fa-f])"#)

    /// Hashes in pasted text: a bare hash, `shasum`/`sha256sum` lines ("hash  name" or
    /// "hash *name"), BSD and `--tag` lines ("SHA256 (name) = hash"), or a hash inside a
    /// sentence ("SHA-256: 3a7b…"). Only MD5, SHA-1 and SHA-256 lengths count.
    public static func expected(in text: String) -> [Expected] {
        var out: [Expected] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let ns = line as NSString
            let all = NSRange(location: 0, length: ns.length)
            if let m = bsdLine?.firstMatch(in: line, range: all) {
                let hash = ns.substring(with: m.range(at: 3))
                if ChecksumAlgorithm.forHexLength(hash.count) != nil {
                    out.append(Expected(hash: hash, fileName: baseName(ns.substring(with: m.range(at: 2)))))
                }
                continue
            }
            if let m = gnuLine?.firstMatch(in: line, range: all) {
                out.append(Expected(hash: ns.substring(with: m.range(at: 1)), fileName: baseName(ns.substring(with: m.range(at: 2)))))
                continue
            }
            for m in bareHash?.matches(in: line, range: all) ?? [] {
                out.append(Expected(hash: ns.substring(with: m.range(at: 1))))
            }
        }
        return out
    }

    /// Compares a file's hashes with what was pasted. Nil when nothing was pasted. When the
    /// pasted lines name files, only the line for this file counts.
    public static func verdict(fileName: String, hashes: [ChecksumAlgorithm: String], expected: [Expected]) -> Verdict? {
        guard !expected.isEmpty else { return nil }
        let named = expected.filter { $0.fileName == fileName }
        let candidates = named.isEmpty ? expected.filter { $0.fileName == nil } : named
        guard let first = candidates.first else { return .notListed }
        for c in candidates {
            if let alg = c.algorithm, hashes[alg]?.lowercased() == c.hash { return .match(alg) }
        }
        return .mismatch(expected: first.hash, algorithm: first.algorithm ?? .sha256)
    }

    /// "hash  name": the `shasum` / `sha256sum` format, which `shasum -c` can check.
    public static func line(hash: String, fileName: String) -> String {
        "\(hash)  \(fileName)"
    }

    /// "SHA256 (name) = hash": the BSD / `shasum --tag` format, for several algorithms in one file.
    public static func taggedLine(_ algorithm: ChecksumAlgorithm, hash: String, fileName: String) -> String {
        "\(algorithm.tag) (\(fileName)) = \(hash)"
    }

    /// The contents of a checksum file: one plain line for a single algorithm, tagged lines for several.
    public static func fileContents(fileName: String, hashes: [ChecksumAlgorithm: String], algorithms: [ChecksumAlgorithm]) -> String {
        let present = algorithms.filter { hashes[$0] != nil }
        if present.count == 1, let alg = present.first, let h = hashes[alg] {
            return line(hash: h, fileName: fileName) + "\n"
        }
        return present.map { taggedLine($0, hash: hashes[$0] ?? "", fileName: fileName) }.joined(separator: "\n") + "\n"
    }

    static func baseName(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        return trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    }
}

/// Split & Join Files: how parts are named ("movie.mov.001") and the small checksum file
/// written next to them, so a join can prove it rebuilt the original exactly.
public enum FileParts {
    public struct PartName: Sendable, Equatable {
        /// The original file name ("movie.mov").
        public let base: String
        public let number: Int
        public let digits: Int
    }

    /// "movie.mov.003" → base "movie.mov", part 3 of a 3-digit series. Nil when the extension
    /// isn't a part number of at least 3 digits.
    public static func parse(_ fileName: String) -> PartName? {
        guard let dot = fileName.lastIndex(of: ".") else { return nil }
        let ext = fileName[fileName.index(after: dot)...]
        let base = String(fileName[..<dot])
        guard ext.count >= 3, ext.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(ext), !base.isEmpty else { return nil }
        return PartName(base: base, number: n, digits: ext.count)
    }

    public static func name(base: String, number: Int, digits: Int) -> String {
        let n = String(number)
        return "\(base)." + String(repeating: "0", count: max(0, digits - n.count)) + n
    }

    /// Parts needed for `fileSize` bytes at most `partSize` bytes each.
    public static func count(fileSize: Int64, partSize: Int64) -> Int {
        guard partSize > 0, fileSize > 0 else { return 0 }
        return Int((fileSize + partSize - 1) / partSize)
    }

    /// Width of the part number: at least 3 ("001"), more for very many parts.
    public static func digits(forCount count: Int) -> Int { max(3, String(count).count) }

    /// The part files of `base` in `directory`, from part 001 up to the first gap.
    public static func siblings(of base: String, digits: Int, in directory: URL,
                                exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> [URL] {
        var out: [URL] = []
        var n = 1
        while true {
            let url = directory.appendingPathComponent(name(base: base, number: n, digits: digits), isDirectory: false)
            guard exists(url) else { break }
            out.append(url)
            n += 1
        }
        return out
    }

    /// What a split recorded about the original.
    public struct Manifest: Sendable, Equatable {
        public let fileName: String
        public let bytes: Int64
        public let parts: Int
        public let sha256: String

        public init(fileName: String, bytes: Int64, parts: Int, sha256: String) {
            self.fileName = fileName
            self.bytes = bytes
            self.parts = parts
            self.sha256 = sha256.lowercased()
        }
    }

    /// The checksum file's name: "movie.mov.sha256".
    public static func manifestName(for base: String) -> String { "\(base).sha256" }

    /// A comment line with the size and part count, then a `shasum`-style line for the original.
    public static func manifestText(_ m: Manifest) -> String {
        """
        # Split by FileCaddy into \(m.parts) parts (\(m.bytes) bytes). Join them with FileCaddy, or in Terminal: cat "\(m.fileName)".[0-9][0-9][0-9]* > "\(m.fileName)"
        \(Checksums.line(hash: m.sha256, fileName: m.fileName))

        """
    }

    /// Reads a checksum file written by `manifestText`. A plain `shasum` file (no comment line)
    /// still gives the hash; `bytes` and `parts` are then 0, meaning unknown.
    public static func parseManifest(_ text: String) -> Manifest? {
        guard let entry = Checksums.expected(in: text).first(where: { $0.algorithm == .sha256 }) else { return nil }
        var bytes: Int64 = 0
        var parts = 0
        if let comment = text.components(separatedBy: .newlines).first(where: { $0.hasPrefix("#") }) {
            let ns = comment as NSString
            if let r = try? NSRegularExpression(pattern: #"into ([0-9]+) parts \(([0-9]+) bytes\)"#),
               let m = r.firstMatch(in: comment, range: NSRange(location: 0, length: ns.length)) {
                parts = Int(ns.substring(with: m.range(at: 1))) ?? 0
                bytes = Int64(ns.substring(with: m.range(at: 2))) ?? 0
            }
        }
        return Manifest(fileName: entry.fileName ?? "", bytes: bytes, parts: parts, sha256: entry.hash)
    }
}
