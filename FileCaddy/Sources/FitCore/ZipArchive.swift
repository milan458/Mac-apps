import Foundation

/// Reads the files inside a ZIP archive (EPUB and DOCX are ZIPs), stored or deflated, and writes
/// simple uncompressed ones. Plain Swift, so it works the same on every platform.
public struct ZipArchive: Sendable {
    public struct Entry: Sendable, Hashable {
        public let path: String
        let method: UInt16
        let crc: UInt32
        let compressedSize: Int
        let size: Int
        let headerOffset: Int
    }

    public let entries: [Entry]
    private let data: Data

    public init(data: Data) throws {
        self.data = data
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw ToolFailure("This file isn't a valid archive.") }
        // End of central directory: the last "PK\u{5}\u{6}" within the final 64 KB.
        var eocd = -1
        var i = bytes.count - 22
        let floor = max(0, bytes.count - 65_557)
        while i >= floor {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ToolFailure("This file isn't a valid archive.") }
        let count = Int(Self.u16(bytes, eocd + 10))
        var p = Int(Self.u32(bytes, eocd + 16))
        var list: [Entry] = []
        for _ in 0..<count {
            guard p + 46 <= bytes.count, Self.u32(bytes, p) == 0x0201_4B50 else { break }
            let flags = Self.u16(bytes, p + 8)
            let method = Self.u16(bytes, p + 10)
            let crc = Self.u32(bytes, p + 16)
            let csize = Int(Self.u32(bytes, p + 20))
            let usize = Int(Self.u32(bytes, p + 24))
            let nameLength = Int(Self.u16(bytes, p + 28))
            let extraLength = Int(Self.u16(bytes, p + 30))
            let commentLength = Int(Self.u16(bytes, p + 32))
            let offset = Int(Self.u32(bytes, p + 42))
            guard p + 46 + nameLength <= bytes.count else { break }
            let nameBytes = Array(bytes[(p + 46)..<(p + 46 + nameLength)])
            let name = (flags & 0x800) != 0
                ? String(decoding: nameBytes, as: UTF8.self)
                : (String(bytes: nameBytes, encoding: .utf8) ?? String(bytes: nameBytes, encoding: .isoLatin1) ?? "")
            list.append(Entry(path: name, method: method, crc: crc, compressedSize: csize, size: usize, headerOffset: offset))
            p += 46 + nameLength + extraLength + commentLength
        }
        guard !list.isEmpty else { throw ToolFailure("This archive is empty or damaged.") }
        entries = list
    }

    public func entry(_ path: String) -> Entry? {
        entries.first { $0.path == path } ?? entries.first { $0.path.lowercased() == path.lowercased() }
    }

    public func contains(_ path: String) -> Bool { entry(path) != nil }

    /// The bytes of one file in the archive, checked against its CRC.
    public func read(_ path: String) throws -> Data {
        guard let e = entry(path) else { throw ToolFailure("“\(path)” is missing from the archive.") }
        return try read(e)
    }

    public func read(_ e: Entry) throws -> Data {
        let damaged = ToolFailure("Part of this file is damaged (\(e.path)).", suggestion: "Try opening and saving it again in the app that made it.")
        let base = data.startIndex
        guard e.headerOffset + 30 <= data.count else { throw damaged }
        let header = [UInt8](data[(base + e.headerOffset)..<(base + e.headerOffset + 30)])
        guard Self.u32(header, 0) == 0x0403_4B50 else { throw damaged }
        let start = e.headerOffset + 30 + Int(Self.u16(header, 26)) + Int(Self.u16(header, 28))
        guard start + e.compressedSize <= data.count else { throw damaged }
        let raw = data[(base + start)..<(base + start + e.compressedSize)]
        let out: Data
        switch e.method {
        case 0: out = Data(raw)
        case 8:
            guard let inflated = try? Inflate.inflate([UInt8](raw), expectedSize: e.size) else { throw damaged }
            out = Data(inflated)
        default:
            throw ToolFailure("This file uses a kind of compression FileCaddy can't read.", suggestion: "Save it again in the app that made it.")
        }
        guard CRC32.checksum(out) == e.crc else { throw damaged }
        return out
    }

    /// A text file from the archive, UTF-8 (or UTF-16 with a byte-order mark).
    public func text(_ path: String) throws -> String {
        let d = try read(path)
        return TextDecoding.string(from: d)
    }

    /// Makes an uncompressed ZIP of these files, in this order.
    public static func stored(_ files: [(path: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        for file in files {
            let name = Array(file.path.utf8)
            let crc = CRC32.checksum(file.data)
            let offset = UInt32(out.count)
            out.append(le32(0x0403_4B50)); out.append(le16(20)); out.append(le16(0x800)); out.append(le16(0))
            out.append(le16(0)); out.append(le16(0x21)) // time, date (1980-01-01)
            out.append(le32(crc)); out.append(le32(UInt32(file.data.count))); out.append(le32(UInt32(file.data.count)))
            out.append(le16(UInt16(name.count))); out.append(le16(0))
            out.append(contentsOf: name); out.append(file.data)

            central.append(le32(0x0201_4B50)); central.append(le16(20)); central.append(le16(20)); central.append(le16(0x800))
            central.append(le16(0)); central.append(le16(0)); central.append(le16(0x21))
            central.append(le32(crc)); central.append(le32(UInt32(file.data.count))); central.append(le32(UInt32(file.data.count)))
            central.append(le16(UInt16(name.count))); central.append(le16(0)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0)); central.append(le32(0)); central.append(le32(offset))
            central.append(contentsOf: name)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        out.append(le32(0x0605_4B50)); out.append(le16(0)); out.append(le16(0))
        out.append(le16(UInt16(files.count))); out.append(le16(UInt16(files.count)))
        out.append(le32(UInt32(central.count))); out.append(le32(centralOffset)); out.append(le16(0))
        return out
    }

    static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
    private static func le16(_ v: UInt16) -> Data { Data([UInt8(v & 0xFF), UInt8(v >> 8)]) }
    private static func le32(_ v: UInt32) -> Data { Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8(v >> 24)]) }
}

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for b in raw { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFF_FFFF
    }
}

/// Raw DEFLATE (RFC 1951) decoding: stored, fixed and dynamic Huffman blocks.
public enum Inflate {
    public struct Failure: Error {}

    private struct Bits {
        let input: [UInt8]
        var pos = 0
        var buffer: UInt32 = 0
        var count = 0

        mutating func need(_ n: Int) throws -> UInt32 {
            while count < n {
                guard pos < input.count else { throw Failure() }
                buffer |= UInt32(input[pos]) << UInt32(count)
                pos += 1
                count += 8
            }
            let v = buffer & ((1 << UInt32(n)) - 1)
            buffer >>= UInt32(n)
            count -= n
            return v
        }

        mutating func alignToByte() { buffer = 0; count = 0 }
    }

    /// Canonical Huffman decoding table: counts per length and symbols in code order.
    private struct Huffman {
        var counts = [Int](repeating: 0, count: 16)
        var symbols: [Int]

        init(lengths: [Int]) {
            symbols = [Int](repeating: 0, count: lengths.count)
            for l in lengths { counts[l] += 1 }
            counts[0] = 0
            var offsets = [Int](repeating: 0, count: 16)
            for l in 1..<15 { offsets[l + 1] = offsets[l] + counts[l] }
            for (symbol, l) in lengths.enumerated() where l != 0 {
                symbols[offsets[l]] = symbol
                offsets[l] += 1
            }
        }

        func decode(_ bits: inout Bits) throws -> Int {
            var code = 0, first = 0, index = 0
            for l in 1...15 {
                code |= Int(try bits.need(1))
                let count = counts[l]
                if code - count < first { return symbols[index + (code - first)] }
                index += count
                first += count
                first <<= 1
                code <<= 1
            }
            throw Failure()
        }
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073,
                                   4097, 6145, 8193, 12289, 16385, 24577]
    private static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let fixedLength = Huffman(lengths: (0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 })
    private static let fixedDistance = Huffman(lengths: [Int](repeating: 5, count: 30))

    public static func inflate(_ input: [UInt8], expectedSize: Int = 0) throws -> [UInt8] {
        var bits = Bits(input: input)
        var out: [UInt8] = []
        out.reserveCapacity(max(expectedSize, input.count * 3))
        var last = false
        while !last {
            last = try bits.need(1) == 1
            switch try bits.need(2) {
            case 0:
                bits.alignToByte()
                guard bits.pos + 4 <= input.count else { throw Failure() }
                let len = Int(input[bits.pos]) | Int(input[bits.pos + 1]) << 8
                let nlen = Int(input[bits.pos + 2]) | Int(input[bits.pos + 3]) << 8
                guard len == (~nlen & 0xFFFF), bits.pos + 4 + len <= input.count else { throw Failure() }
                out.append(contentsOf: input[(bits.pos + 4)..<(bits.pos + 4 + len)])
                bits.pos += 4 + len
            case 1:
                try codes(&bits, &out, fixedLength, fixedDistance)
            case 2:
                let (lit, dist) = try dynamicTables(&bits)
                try codes(&bits, &out, lit, dist)
            default:
                throw Failure()
            }
        }
        return out
    }

    private static func dynamicTables(_ bits: inout Bits) throws -> (Huffman, Huffman) {
        let nlen = Int(try bits.need(5)) + 257
        let ndist = Int(try bits.need(5)) + 1
        let ncode = Int(try bits.need(4)) + 4
        guard nlen <= 286, ndist <= 30 else { throw Failure() }
        let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        var codeLengths = [Int](repeating: 0, count: 19)
        for i in 0..<ncode { codeLengths[order[i]] = Int(try bits.need(3)) }
        let codeTable = Huffman(lengths: codeLengths)
        var lengths: [Int] = []
        while lengths.count < nlen + ndist {
            let symbol = try codeTable.decode(&bits)
            switch symbol {
            case 0..<16:
                lengths.append(symbol)
            case 16:
                guard let previous = lengths.last else { throw Failure() }
                lengths += [Int](repeating: previous, count: 3 + Int(try bits.need(2)))
            case 17:
                lengths += [Int](repeating: 0, count: 3 + Int(try bits.need(3)))
            default:
                lengths += [Int](repeating: 0, count: 11 + Int(try bits.need(7)))
            }
        }
        guard lengths.count == nlen + ndist, lengths[256] != 0 else { throw Failure() }
        return (Huffman(lengths: Array(lengths[0..<nlen])), Huffman(lengths: Array(lengths[nlen...])))
    }

    private static func codes(_ bits: inout Bits, _ out: inout [UInt8], _ lit: Huffman, _ dist: Huffman) throws {
        while true {
            let symbol = try lit.decode(&bits)
            if symbol < 256 {
                out.append(UInt8(symbol))
            } else if symbol == 256 {
                return
            } else {
                let li = symbol - 257
                guard li < 29 else { throw Failure() }
                let length = lengthBase[li] + Int(try bits.need(lengthExtra[li]))
                let di = try dist.decode(&bits)
                guard di < 30 else { throw Failure() }
                let distance = distBase[di] + Int(try bits.need(distExtra[di]))
                guard distance <= out.count else { throw Failure() }
                let from = out.count - distance
                for k in 0..<length { out.append(out[from + k]) }
            }
        }
    }
}

/// Text in an unknown encoding: UTF-8 (with or without BOM), UTF-16 with BOM, else Windows Latin 1.
public enum TextDecoding {
    public static func string(from data: Data) -> String {
        let b = [UInt8](data.prefix(3))
        if b.count >= 2, b[0] == 0xFF, b[1] == 0xFE { return String(data: data, encoding: .utf16LittleEndian)?.trimmingBOM ?? "" }
        if b.count >= 2, b[0] == 0xFE, b[1] == 0xFF { return String(data: data, encoding: .utf16BigEndian)?.trimmingBOM ?? "" }
        if let s = String(data: data, encoding: .utf8) { return s.trimmingBOM }
        return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }
}

extension String {
    var trimmingBOM: String { hasPrefix("\u{FEFF}") ? String(dropFirst()) : self }
}
