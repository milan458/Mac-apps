import Foundation
#if canImport(Compression)
import Compression
#endif

// ZIP reading and writing for document packages: Word, PowerPoint and Excel files, OpenDocument
// files and EPUB books are all ZIP archives. Kept to what those need (no encryption, no ZIP64,
// no spanning); Zip & Unzip is a separate tool with its own archive engine.

/// One file inside a package.
public struct PackageZipEntry: Sendable, Hashable {
    public static let stored: UInt16 = 0
    public static let deflated: UInt16 = 8

    public let name: String
    public let method: UInt16
    public let flags: UInt16
    public let crc32: UInt32
    public let compressedSize: Int
    public let size: Int
    public let dosTime: UInt16
    public let dosDate: UInt16
    let localHeaderOffset: Int

    public var isDirectory: Bool { name.hasSuffix("/") }
    public var isEncrypted: Bool { flags & 1 != 0 }
}

public enum PackageZipError: Error, Equatable {
    case notAZip
    case damaged(String)
    case unsupported(String)
}

/// Reads a ZIP held in memory (or mapped from disk). Entries keep the archive's order.
public struct PackageZipReader: Sendable {
    public let data: Data
    public let entries: [PackageZipEntry]
    private let index: [String: Int]

    public init(url: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: url, options: .mappedIfSafe) } catch { throw PackageZipError.notAZip }
        try self.init(data: data)
    }

    public init(data: Data) throws {
        self.data = data
        entries = try Self.readDirectory(data)
        var index: [String: Int] = [:]
        for (i, e) in entries.enumerated() where index[e.name] == nil { index[e.name] = i }
        self.index = index
    }

    public func entry(named name: String) -> PackageZipEntry? {
        if let i = index[name] { return entries[i] }
        return entries.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func contains(_ name: String) -> Bool { entry(named: name) != nil }

    /// The entry's bytes, unpacked and checked against its checksum.
    public func data(for entry: PackageZipEntry) throws -> Data {
        if entry.isEncrypted { throw PackageZipError.unsupported("“\(entry.name)” is encrypted") }
        let raw = try rawData(for: entry)
        let out: Data
        switch entry.method {
        case PackageZipEntry.stored: out = raw
        case PackageZipEntry.deflated: out = try PackageDeflate.inflate(raw, size: entry.size)
        default: throw PackageZipError.unsupported("“\(entry.name)” uses compression method \(entry.method)")
        }
        guard out.count == entry.size, PackageCRC32.checksum(out) == entry.crc32 else {
            throw PackageZipError.damaged("“\(entry.name)” doesn't match its checksum")
        }
        return out
    }

    public func data(named name: String) throws -> Data? {
        guard let e = entry(named: name) else { return nil }
        return try data(for: e)
    }

    /// The entry's bytes exactly as stored in the archive (still compressed), for copying it unchanged.
    public func rawData(for entry: PackageZipEntry) throws -> Data {
        let base = data.startIndex
        let h = entry.localHeaderOffset
        guard h >= 0, h + 30 <= data.count, Self.u32(data, base + h) == 0x0403_4B50 else {
            throw PackageZipError.damaged("the header of “\(entry.name)” is missing")
        }
        let start = h + 30 + Int(Self.u16(data, base + h + 26)) + Int(Self.u16(data, base + h + 28))
        guard start + entry.compressedSize <= data.count else { throw PackageZipError.damaged("“\(entry.name)” is cut short") }
        return data.subdata(in: (base + start)..<(base + start + entry.compressedSize))
    }

    // MARK: Central directory

    static func readDirectory(_ data: Data) throws -> [PackageZipEntry] {
        let n = data.count
        let base = data.startIndex
        guard n >= 22 else { throw PackageZipError.notAZip }
        // The end record sits in the last 22 bytes plus up to 64 KB of comment.
        var eocd = -1
        var k = n - 22
        let lowest = max(0, n - 22 - 65_535)
        while k >= lowest {
            if data[base + k] == 0x50, u32(data, base + k) == 0x0605_4B50 { eocd = k; break }
            k -= 1
        }
        guard eocd >= 0 else { throw PackageZipError.notAZip }
        let count = Int(u16(data, base + eocd + 10))
        let dirSize = Int(u32(data, base + eocd + 12))
        let dirOffset = Int(u32(data, base + eocd + 16))
        if count == 0xFFFF || dirOffset == 0xFFFF_FFFF || dirSize == 0xFFFF_FFFF {
            throw PackageZipError.unsupported("the file is a ZIP64 archive")
        }
        guard dirOffset + dirSize <= eocd else { throw PackageZipError.damaged("the file list is cut short") }

        var entries: [PackageZipEntry] = []
        entries.reserveCapacity(count)
        var p = dirOffset
        for _ in 0..<count {
            guard p + 46 <= n, u32(data, base + p) == 0x0201_4B50 else { throw PackageZipError.damaged("the file list is damaged") }
            let flags = u16(data, base + p + 8)
            let method = u16(data, base + p + 10)
            let time = u16(data, base + p + 12)
            let date = u16(data, base + p + 14)
            let crc = u32(data, base + p + 16)
            let csize = u32(data, base + p + 20)
            let usize = u32(data, base + p + 24)
            let nameLength = Int(u16(data, base + p + 28))
            let extraLength = Int(u16(data, base + p + 30))
            let commentLength = Int(u16(data, base + p + 32))
            let offset = u32(data, base + p + 42)
            guard p + 46 + nameLength <= n else { throw PackageZipError.damaged("the file list is damaged") }
            if csize == 0xFFFF_FFFF || usize == 0xFFFF_FFFF || offset == 0xFFFF_FFFF {
                throw PackageZipError.unsupported("the file is a ZIP64 archive")
            }
            let nameBytes = data.subdata(in: (base + p + 46)..<(base + p + 46 + nameLength))
            let name = String(data: nameBytes, encoding: .utf8) ?? String(decoding: nameBytes, as: UTF8.self)
            entries.append(PackageZipEntry(name: name, method: method, flags: flags, crc32: crc, compressedSize: Int(csize),
                                           size: Int(usize), dosTime: time, dosDate: date, localHeaderOffset: Int(offset)))
            p += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    static func u16(_ d: Data, _ i: Int) -> UInt16 { UInt16(d[i]) | UInt16(d[i + 1]) << 8 }
    static func u32(_ d: Data, _ i: Int) -> UInt32 {
        let b0 = UInt32(d[i]), b1 = UInt32(d[i + 1]) << 8
        let b2 = UInt32(d[i + 2]) << 16, b3 = UInt32(d[i + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}

/// Builds a ZIP in memory, in the order entries are added.
public struct PackageZipWriter {
    private var out = Data()
    private var directory = Data()
    private var count = 0
    private var names = Set<String>()

    public init() {}

    public var byteCount: Int { out.count + directory.count + 22 }

    /// Adds a file. `compress` deflates it when that makes it smaller (and Compression is available).
    public mutating func add(_ name: String, data: Data, compress: Bool = true, date: Date = Date()) throws {
        let crc = PackageCRC32.checksum(data)
        var method = PackageZipEntry.stored
        var body = data
        if compress, data.count > 64, let packed = PackageDeflate.deflate(data), packed.count < data.count {
            method = PackageZipEntry.deflated
            body = packed
        }
        let (time, day) = Self.dosDateTime(date)
        try append(name: name, method: method, flags: 0, crc: crc, compressed: body, size: data.count, time: time, date: day)
    }

    /// Copies an entry from another archive without unpacking it.
    public mutating func copy(_ entry: PackageZipEntry, from reader: PackageZipReader) throws {
        let raw = try reader.rawData(for: entry)
        // Bit 3 (sizes in a trailing descriptor) is dropped: the sizes go in the header here.
        try append(name: entry.name, method: entry.method, flags: entry.flags & ~0x0008, crc: entry.crc32, compressed: raw,
                   size: entry.size, time: entry.dosTime, date: entry.dosDate)
    }

    private mutating func append(name: String, method: UInt16, flags: UInt16, crc: UInt32, compressed: Data, size: Int,
                                 time: UInt16, date: UInt16) throws {
        guard names.insert(name).inserted else { throw PackageZipError.damaged("“\(name)” is in the package twice") }
        let offset = out.count
        guard offset < 0xFFFF_FFFF, compressed.count < 0xFFFF_FFFF, size < 0xFFFF_FFFF, count < 0xFFFF else {
            throw PackageZipError.unsupported("the package is too big (over 4 GB)")
        }
        let nameData = Data(name.utf8)
        let utf8Flag: UInt16 = name.utf8.contains(where: { $0 >= 0x80 }) ? 0x0800 : 0
        let f = flags | utf8Flag

        var local = Data()
        Self.put32(&local, 0x0403_4B50)
        Self.put16(&local, 20)
        Self.put16(&local, f)
        Self.put16(&local, method)
        Self.put16(&local, time)
        Self.put16(&local, date)
        Self.put32(&local, crc)
        Self.put32(&local, UInt32(compressed.count))
        Self.put32(&local, UInt32(size))
        Self.put16(&local, UInt16(nameData.count))
        Self.put16(&local, 0)
        out.append(local)
        out.append(nameData)
        out.append(compressed)

        var central = Data()
        Self.put32(&central, 0x0201_4B50)
        Self.put16(&central, 20)
        Self.put16(&central, 20)
        Self.put16(&central, f)
        Self.put16(&central, method)
        Self.put16(&central, time)
        Self.put16(&central, date)
        Self.put32(&central, crc)
        Self.put32(&central, UInt32(compressed.count))
        Self.put32(&central, UInt32(size))
        Self.put16(&central, UInt16(nameData.count))
        Self.put16(&central, 0) // extra
        Self.put16(&central, 0) // comment
        Self.put16(&central, 0) // disk
        Self.put16(&central, 0) // internal attributes
        Self.put32(&central, 0) // external attributes
        Self.put32(&central, UInt32(offset))
        directory.append(central)
        directory.append(nameData)
        count += 1
    }

    /// The finished archive.
    public func finish() -> Data {
        var result = out
        let dirOffset = result.count
        result.append(directory)
        var end = Data()
        Self.put32(&end, 0x0605_4B50)
        Self.put16(&end, 0)
        Self.put16(&end, 0)
        Self.put16(&end, UInt16(count))
        Self.put16(&end, UInt16(count))
        Self.put32(&end, UInt32(directory.count))
        Self.put32(&end, UInt32(dirOffset))
        Self.put16(&end, 0)
        result.append(end)
        return result
    }

    static func put16(_ d: inout Data, _ v: UInt16) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
    static func put32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF)); d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8(v >> 24))
    }

    static func dosDateTime(_ date: Date) -> (time: UInt16, date: UInt16) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = min(max((c.year ?? 1980) - 1980, 0), 127)
        let hour: Int = c.hour ?? 0
        let minute: Int = c.minute ?? 0
        let second: Int = (c.second ?? 0) / 2
        let month: Int = c.month ?? 1
        let dayOfMonth: Int = c.day ?? 1
        let time: Int = (hour << 11) | (minute << 5) | second
        let day: Int = (year << 9) | (month << 5) | dayOfMonth
        return (UInt16(time), UInt16(day))
    }
}

/// The ZIP checksum (CRC-32, as in zlib).
public enum PackageCRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        table.withUnsafeBufferPointer { t in
            data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
                for byte in buf { crc = t[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

/// Raw DEFLATE (RFC 1951), as ZIP stores it. Uses Apple's Compression framework; where that isn't
/// available (Linux), packages can only hold stored entries.
public enum PackageDeflate {
    public static var isAvailable: Bool {
        #if canImport(Compression)
        return true
        #else
        return false
        #endif
    }

    /// Deflated bytes, or nil when they can't be made (the caller stores the data instead).
    public static func deflate(_ data: Data) -> Data? {
        #if canImport(Compression)
        guard !data.isEmpty else { return nil }
        let capacity = data.count + data.count / 8 + 1024
        var out = Data(count: capacity)
        let written = out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        out.count = written
        return out
        #else
        return nil
        #endif
    }

    public static func inflate(_ data: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        #if canImport(Compression)
        guard !data.isEmpty else { throw PackageZipError.damaged("a compressed entry is empty") }
        // One spare byte tells a too-long stream apart from an exact fit.
        var out = Data(count: size + 1)
        let written = out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size + 1,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw PackageZipError.damaged("a compressed entry didn't unpack") }
        out.count = size
        return out
        #else
        throw PackageZipError.unsupported("compressed entries can't be read on this system")
        #endif
    }
}

extension PackageZipError {
    /// The error in plain words for a tool's failure message.
    public func failure(for file: String) -> ToolFailure {
        switch self {
        case .notAZip:
            return ToolFailure("“\(file)” isn't a valid package file.",
                               suggestion: "It may be damaged or only partly downloaded. Try opening it in its own app and saving it again.")
        case .damaged(let detail):
            return ToolFailure("“\(file)” is damaged: \(detail).", suggestion: "Open it in its own app and save a fresh copy, then try again.")
        case .unsupported(let detail):
            return ToolFailure("FileCaddy can't open “\(file)”: \(detail).", suggestion: "Open it in its own app and save a fresh copy, then try again.")
        }
    }
}
