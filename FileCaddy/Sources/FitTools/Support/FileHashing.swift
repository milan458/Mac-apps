import CryptoKit
import Foundation
import FitCore

/// Streaming MD5, SHA-1 and SHA-256 with CryptoKit: files are read in chunks, so a 50 GB file
/// hashes in constant memory. Used by File Checksums and Split & Join Files.
public struct FileHasher {
    public let algorithms: Set<ChecksumAlgorithm>
    private var md5 = Insecure.MD5()
    private var sha1 = Insecure.SHA1()
    private var sha256 = SHA256()

    public static let chunkSize = 4 * 1024 * 1024

    public init(_ algorithms: Set<ChecksumAlgorithm> = Set(ChecksumAlgorithm.allCases)) {
        self.algorithms = algorithms
    }

    public mutating func update(_ data: Data) {
        if algorithms.contains(.md5) { md5.update(data: data) }
        if algorithms.contains(.sha1) { sha1.update(data: data) }
        if algorithms.contains(.sha256) { sha256.update(data: data) }
    }

    /// Lowercase hex for each algorithm.
    public func finalize() -> [ChecksumAlgorithm: String] {
        var out: [ChecksumAlgorithm: String] = [:]
        if algorithms.contains(.md5) { out[.md5] = Self.hex(md5.finalize()) }
        if algorithms.contains(.sha1) { out[.sha1] = Self.hex(sha1.finalize()) }
        if algorithms.contains(.sha256) { out[.sha256] = Self.hex(sha256.finalize()) }
        return out
    }

    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Hashes a whole file, reporting progress 0…1 and stopping when the task is cancelled.
    public static func hash(_ url: URL, algorithms: Set<ChecksumAlgorithm>,
                            progress: (Double) -> Void = { _ in }) throws -> [ChecksumAlgorithm: String] {
        var hasher = FileHasher(algorithms)
        let total = max(ByteSize.of(url), 1)
        var read: Int64 = 0
        try readChunks(of: url) { data in
            hasher.update(data)
            read += Int64(data.count)
            progress(Double(read) / Double(total))
        }
        return hasher.finalize()
    }

    /// Calls `body` with each chunk of the file in order.
    public static func readChunks(of url: URL, chunkSize: Int = FileHasher.chunkSize, _ body: (Data) throws -> Void) throws {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw ToolFailure.unreadable(url)
        }
        defer { try? handle.close() }
        while true {
            try Task.checkCancellation()
            let chunk: Data? = try autoreleasepool { try handle.read(upToCount: chunkSize) }
            guard let data = chunk, !data.isEmpty else { break }
            try body(data)
        }
    }
}
