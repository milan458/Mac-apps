import Foundation

/// Font files as Convert Fonts sees them: a plain sfnt font (.ttf or .otf) is a set of tables;
/// WOFF and WOFF2 wrap the same tables for the web, compressed. This reads and writes all three.
/// Compression is passed in (zlib for WOFF, Brotli for WOFF2) so this stays plain Foundation:
/// FitTools hands over Apple's Compression framework; tests can store tables uncompressed.
public struct SFNTFont: Equatable, Sendable {
    /// 0x00010000 or 'true' for TrueType outlines, 'OTTO' for PostScript (CFF) outlines.
    public var flavor: UInt32
    /// Table data by tag.
    public var tables: [UInt32: [UInt8]]

    public init(flavor: UInt32, tables: [UInt32: [UInt8]]) {
        self.flavor = flavor
        self.tables = tables
    }

    public static let trueTypeFlavor: UInt32 = 0x0001_0000
    public static let cffFlavor: UInt32 = FontTag.value("OTTO")

    /// PostScript-flavoured (CFF) outlines, which only belong in an .otf.
    public var hasCFFOutlines: Bool { flavor == Self.cffFlavor || tables[FontTag.value("CFF ")] != nil || tables[FontTag.value("CFF2")] != nil }

    /// "otf" for CFF outlines, "ttf" for TrueType ones.
    public var desktopExtension: String { hasCFFOutlines ? "otf" : "ttf" }

    public func table(_ tag: String) -> [UInt8]? { tables[FontTag.value(tag)] }

    /// The family and style from the `name` table ("Inter Bold"), if it has them in a readable form.
    public var fullName: String? {
        guard let name = table("name"), name.count >= 6 else { return nil }
        let count = Int(FontBytes.u16(name, 2)), storage = Int(FontBytes.u16(name, 4))
        var best: (rank: Int, text: String)?
        for i in 0..<count {
            let o = 6 + i * 12
            guard o + 12 <= name.count else { break }
            let platform = FontBytes.u16(name, o), nameID = FontBytes.u16(name, o + 6)
            let length = Int(FontBytes.u16(name, o + 8)), offset = Int(FontBytes.u16(name, o + 10))
            guard nameID == 4, storage + offset + length <= name.count else { continue }
            let raw = Array(name[(storage + offset)..<(storage + offset + length)])
            let text: String?
            if platform == 3 || platform == 0 {
                var units: [UInt16] = []
                var k = 0
                while k + 1 < raw.count { units.append(UInt16(raw[k]) << 8 | UInt16(raw[k + 1])); k += 2 }
                text = String(decoding: units, as: UTF16.self)
            } else if platform == 1 {
                text = String(bytes: raw, encoding: .macOSRoman)
            } else {
                text = nil
            }
            guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { continue }
            let rank = platform == 3 ? 0 : platform == 0 ? 1 : 2
            if best == nil || rank < best!.rank { best = (rank, t) }
        }
        return best?.text
    }
}

public enum FontTag {
    public static func value(_ tag: String) -> UInt32 {
        var v: UInt32 = 0
        var n = 0
        for u in tag.unicodeScalars.prefix(4) {
            v = v << 8 | UInt32(u.value & 0xFF)
            n += 1
        }
        while n < 4 { v = v << 8 | 0x20; n += 1 }
        return v
    }

    public static func string(_ v: UInt32) -> String {
        String([24, 16, 8, 0].map { Character(Unicode.Scalar(UInt8((v >> UInt32($0)) & 0xFF))) })
    }
}

enum FontBytes {
    static func u16(_ b: [UInt8], _ i: Int) -> UInt16 { UInt16(b[i]) << 8 | UInt16(b[i + 1]) }
    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
    }

    static func put16(_ v: UInt16, _ out: inout [UInt8]) { out.append(UInt8(v >> 8)); out.append(UInt8(v & 0xFF)) }
    static func put32(_ v: UInt32, _ out: inout [UInt8]) {
        out.append(UInt8(v >> 24)); out.append(UInt8((v >> 16) & 0xFF)); out.append(UInt8((v >> 8) & 0xFF)); out.append(UInt8(v & 0xFF))
    }

    static func pad4(_ out: inout [UInt8]) { while out.count % 4 != 0 { out.append(0) } }

    /// The sfnt table checksum: the sum of its big-endian 32-bit words, zero-padded.
    static func checksum(_ b: [UInt8]) -> UInt32 {
        var sum: UInt32 = 0
        var i = 0
        while i + 4 <= b.count {
            sum = sum &+ u32(b, i)
            i += 4
        }
        if i < b.count {
            var last: UInt32 = 0
            for k in 0..<4 { last = last << 8 | UInt32(i + k < b.count ? b[i + k] : 0) }
            sum = sum &+ last
        }
        return sum
    }

    /// Reads with bounds checks; any overrun throws `FontFormat.damaged`.
    struct Reader {
        let b: [UInt8]
        var p: Int
        let end: Int

        init(_ b: [UInt8], from start: Int = 0, to end: Int? = nil) {
            self.b = b
            p = start
            self.end = min(b.count, end ?? b.count)
        }

        mutating func need(_ n: Int) throws { if n < 0 || p + n > end { throw FontFormat.damaged } }
        mutating func u8() throws -> UInt8 { try need(1); defer { p += 1 }; return b[p] }
        mutating func u16() throws -> UInt16 { try need(2); defer { p += 2 }; return FontBytes.u16(b, p) }
        mutating func i16() throws -> Int { try Int(Int16(bitPattern: u16())) }
        mutating func u32() throws -> UInt32 { try need(4); defer { p += 4 }; return FontBytes.u32(b, p) }
        mutating func bytes(_ n: Int) throws -> ArraySlice<UInt8> { try need(n); defer { p += n }; return b[p..<(p + n)] }

        /// WOFF2's UIntBase128.
        mutating func base128() throws -> UInt32 {
            var acc: UInt32 = 0
            for i in 0..<5 {
                let c = try u8()
                if i == 0 && c == 0x80 { throw FontFormat.damaged }
                if acc & 0xFE00_0000 != 0 { throw FontFormat.damaged }
                acc = acc << 7 | UInt32(c & 0x7F)
                if c & 0x80 == 0 { return acc }
            }
            throw FontFormat.damaged
        }

        /// WOFF2's 255UInt16.
        mutating func u255() throws -> Int {
            let c = try u8()
            switch c {
            case 253: return try Int(u16())
            case 255: return try Int(u8()) + 253
            case 254: return try Int(u8()) + 506
            default: return Int(c)
            }
        }
    }

    static func base128(_ v: UInt32) -> [UInt8] {
        var groups: [UInt8] = [UInt8(v & 0x7F)]
        var rest = v >> 7
        while rest > 0 {
            groups.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
            rest >>= 7
        }
        return groups
    }
}

/// The font file formats Convert Fonts reads and writes.
public enum FontFormat: String, Sendable, Codable, CaseIterable {
    case ttf, otf, woff, woff2

    public var title: String {
        switch self {
        case .ttf: return "TTF"
        case .otf: return "OTF"
        case .woff: return "WOFF"
        case .woff2: return "WOFF2"
        }
    }

    static let damaged = ToolFailure("This font file is damaged or cut short.", suggestion: "Download the font again and retry.")

    public enum Detected: Equatable, Sendable {
        case sfnt, woff, woff2, collection, unknown
    }

    /// What the file's first bytes say it is.
    public static func detect(_ b: [UInt8]) -> Detected {
        guard b.count >= 4 else { return .unknown }
        switch FontBytes.u32(b, 0) {
        case 0x0001_0000, FontTag.value("true"), FontTag.value("OTTO"), FontTag.value("typ1"): return .sfnt
        case FontTag.value("wOFF"): return .woff
        case FontTag.value("wOF2"): return .woff2
        case FontTag.value("ttcf"): return .collection
        default: return .unknown
        }
    }
}

public enum FontFiles {
    public typealias Inflate = (_ compressed: [UInt8], _ expectedLength: Int) throws -> [UInt8]
    public typealias Deflate = (_ data: [UInt8]) -> [UInt8]?

    static let collectionFailure = ToolFailure("This is a font collection (.ttc), which holds several fonts in one file.",
                                               suggestion: "Collections aren't supported yet; convert a single font instead.")

    // MARK: sfnt

    public static func readSFNT(_ b: [UInt8]) throws -> SFNTFont {
        if FontFormat.detect(b) == .collection { throw collectionFailure }
        var r = FontBytes.Reader(b)
        let flavor = try r.u32()
        let count = try Int(r.u16())
        _ = try r.bytes(6)
        var tables: [UInt32: [UInt8]] = [:]
        for _ in 0..<count {
            let tag = try r.u32()
            _ = try r.u32()
            let offset = try Int(r.u32()), length = try Int(r.u32())
            guard offset >= 0, length >= 0, offset + length <= b.count else { throw FontFormat.damaged }
            tables[tag] = Array(b[offset..<(offset + length)])
        }
        guard !tables.isEmpty else { throw FontFormat.damaged }
        return SFNTFont(flavor: flavor, tables: tables)
    }

    /// A complete .ttf/.otf: tables sorted by tag, 4-byte aligned, fresh checksums and
    /// `head.checkSumAdjustment`.
    public static func writeSFNT(_ font: SFNTFont) -> [UInt8] {
        let tags = font.tables.keys.sorted()
        var tables = font.tables
        let headTag = FontTag.value("head")
        if var head = tables[headTag], head.count >= 12 {
            head.replaceSubrange(8..<12, with: [0, 0, 0, 0])
            tables[headTag] = head
        }
        let n = tags.count
        var selector = 0
        while (1 << (selector + 1)) <= n { selector += 1 }
        let searchRange = (1 << selector) * 16
        var out: [UInt8] = []
        FontBytes.put32(font.flavor, &out)
        FontBytes.put16(UInt16(n), &out)
        FontBytes.put16(UInt16(searchRange), &out)
        FontBytes.put16(UInt16(selector), &out)
        FontBytes.put16(UInt16(n * 16 - searchRange), &out)
        var offset = 12 + 16 * n
        var headOffset: Int?
        for tag in tags {
            let data = tables[tag]!
            FontBytes.put32(tag, &out)
            FontBytes.put32(FontBytes.checksum(data), &out)
            FontBytes.put32(UInt32(offset), &out)
            FontBytes.put32(UInt32(data.count), &out)
            if tag == headTag { headOffset = offset }
            offset += (data.count + 3) & ~3
        }
        for tag in tags {
            out += tables[tag]!
            FontBytes.pad4(&out)
        }
        if let headOffset, headOffset + 12 <= out.count {
            let adjust = 0xB1B0_AFBA &- FontBytes.checksum(out)
            out.replaceSubrange((headOffset + 8)..<(headOffset + 12), with: [UInt8(adjust >> 24), UInt8((adjust >> 16) & 0xFF),
                                                                              UInt8((adjust >> 8) & 0xFF), UInt8(adjust & 0xFF)])
        }
        return out
    }

    /// Reads any of the three formats into tables.
    public static func read(_ b: [UInt8], inflate: Inflate, brotliDecode: Inflate) throws -> SFNTFont {
        switch FontFormat.detect(b) {
        case .sfnt: return try readSFNT(b)
        case .woff: return try readWOFF(b, inflate: inflate)
        case .woff2: return try readWOFF2(b, brotliDecode: brotliDecode)
        case .collection: throw collectionFailure
        case .unknown:
            throw ToolFailure("This isn't a font file Convert Fonts can read.", suggestion: "It works with TTF, OTF, WOFF and WOFF2 fonts.")
        }
    }

    /// The tables as a decoded sfnt would hold them: `head`'s checksum adjustment worked out for
    /// the whole font, so WOFF's per-table checksums match what the reader rebuilds.
    static func normalised(_ font: SFNTFont) throws -> SFNTFont {
        try readSFNT(writeSFNT(font))
    }

    // MARK: WOFF

    public static func readWOFF(_ b: [UInt8], inflate: Inflate) throws -> SFNTFont {
        var r = FontBytes.Reader(b)
        guard try r.u32() == FontTag.value("wOFF") else { throw FontFormat.damaged }
        let flavor = try r.u32()
        if flavor == FontTag.value("ttcf") { throw collectionFailure }
        _ = try r.u32()
        let count = try Int(r.u16())
        _ = try r.bytes(2 + 4 + 4 + 20)
        var tables: [UInt32: [UInt8]] = [:]
        for _ in 0..<count {
            let tag = try r.u32()
            let offset = try Int(r.u32()), compLength = try Int(r.u32()), origLength = try Int(r.u32())
            _ = try r.u32()
            guard offset + compLength <= b.count, compLength <= origLength else { throw FontFormat.damaged }
            let stored = Array(b[offset..<(offset + compLength)])
            if compLength == origLength {
                tables[tag] = stored
            } else {
                let data = try inflate(stored, origLength)
                guard data.count == origLength else { throw FontFormat.damaged }
                tables[tag] = data
            }
        }
        guard !tables.isEmpty else { throw FontFormat.damaged }
        return SFNTFont(flavor: flavor, tables: tables)
    }

    /// WOFF 1.0: each table zlib-compressed on its own (kept as is when that doesn't help).
    public static func writeWOFF(_ input: SFNTFont, deflate: Deflate) throws -> [UInt8] {
        let font = try normalised(input)
        let tags = font.tables.keys.sorted()
        let headerSize = 44, dirSize = 20 * tags.count
        var entries: [(tag: UInt32, stored: [UInt8], orig: [UInt8])] = []
        for tag in tags {
            let orig = font.tables[tag]!
            var stored = orig
            if let packed = deflate(orig), packed.count < orig.count { stored = packed }
            entries.append((tag, stored, orig))
        }
        var body: [UInt8] = []
        var directory: [UInt8] = []
        var sfntSize = 12 + 16 * tags.count
        for e in entries {
            FontBytes.put32(e.tag, &directory)
            FontBytes.put32(UInt32(headerSize + dirSize + body.count), &directory)
            FontBytes.put32(UInt32(e.stored.count), &directory)
            FontBytes.put32(UInt32(e.orig.count), &directory)
            FontBytes.put32(FontBytes.checksum(e.orig), &directory)
            body += e.stored
            FontBytes.pad4(&body)
            sfntSize += (e.orig.count + 3) & ~3
        }
        var out: [UInt8] = []
        FontBytes.put32(FontTag.value("wOFF"), &out)
        FontBytes.put32(font.flavor, &out)
        FontBytes.put32(UInt32(headerSize + dirSize + body.count), &out)
        FontBytes.put16(UInt16(tags.count), &out)
        FontBytes.put16(0, &out)
        FontBytes.put32(UInt32(sfntSize), &out)
        FontBytes.put16(1, &out) // font version 1.0
        FontBytes.put16(0, &out)
        out += [UInt8](repeating: 0, count: 20) // no metadata or private data
        return out + directory + body
    }

    // MARK: WOFF2

    static let woff2Tags: [String] = [
        "cmap", "head", "hhea", "hmtx", "maxp", "name", "OS/2", "post", "cvt ", "fpgm", "glyf", "loca", "prep", "CFF ", "VORG",
        "EBDT", "EBLC", "gasp", "hdmx", "kern", "LTSH", "PCLT", "VDMX", "vhea", "vmtx", "BASE", "GDEF", "GPOS", "GSUB", "EBSC",
        "JSTF", "MATH", "CBDT", "CBLC", "COLR", "CPAL", "SVG ", "sbix", "acnt", "avar", "bdat", "bloc", "bsln", "cvar", "fdsc",
        "feat", "fmtx", "fvar", "gvar", "hsty", "just", "lcar", "mort", "morx", "opbd", "prop", "trak", "Zapf", "Silf", "Glat",
        "Gloc", "Feat", "Sill",
    ]

    public static func readWOFF2(_ b: [UInt8], brotliDecode: Inflate) throws -> SFNTFont {
        var r = FontBytes.Reader(b)
        guard try r.u32() == FontTag.value("wOF2") else { throw FontFormat.damaged }
        let flavor = try r.u32()
        if flavor == FontTag.value("ttcf") { throw collectionFailure }
        _ = try r.u32()
        let count = try Int(r.u16())
        _ = try r.u16()
        _ = try r.u32()
        let compressedSize = try Int(r.u32())
        _ = try r.bytes(4 + 20)

        struct Entry {
            var tag: UInt32
            var origLength: Int
            var streamLength: Int
            var transformed: Bool
        }
        let glyf = FontTag.value("glyf"), loca = FontTag.value("loca"), hmtx = FontTag.value("hmtx")
        var entries: [Entry] = []
        for _ in 0..<count {
            let flags = try r.u8()
            let index = Int(flags & 0x3F)
            let tag: UInt32
            if index == 63 { tag = try r.u32() } else { tag = FontTag.value(woff2Tags[index]) }
            let version = flags >> 6
            let orig = try Int(r.base128())
            let transformed = (tag == glyf || tag == loca) ? version == 0 : version != 0
            var streamLength = orig
            if transformed { streamLength = try Int(r.base128()) }
            entries.append(Entry(tag: tag, origLength: orig, streamLength: streamLength, transformed: transformed))
        }
        guard r.p + compressedSize <= b.count, compressedSize > 0 else { throw FontFormat.damaged }
        let total = entries.reduce(0) { $0 + $1.streamLength }
        let stream = try brotliDecode(Array(b[r.p..<(r.p + compressedSize)]), total)
        guard stream.count == total else { throw FontFormat.damaged }

        var raw: [UInt32: (data: [UInt8], transformed: Bool)] = [:]
        var offset = 0
        for e in entries {
            raw[e.tag] = (Array(stream[offset..<(offset + e.streamLength)]), e.transformed)
            offset += e.streamLength
        }
        var tables: [UInt32: [UInt8]] = [:]
        var xMins: [Int]?
        var glyphCount = 0
        for e in entries {
            let item = raw[e.tag]!
            if e.tag == glyf && item.transformed {
                let decoded = try WOFF2Glyf.reconstruct(item.data)
                tables[glyf] = decoded.glyf
                tables[loca] = decoded.loca
                xMins = decoded.xMins
                glyphCount = decoded.xMins.count
            } else if (e.tag == loca || e.tag == hmtx) && item.transformed {
                continue
            } else if item.transformed {
                throw ToolFailure("This WOFF2 font uses a table transform (\(FontTag.string(e.tag))) that Convert Fonts can't undo.")
            } else {
                tables[e.tag] = item.data
            }
        }
        if let h = raw[hmtx], h.transformed {
            guard let xMins, let hhea = tables[FontTag.value("hhea")], hhea.count >= 36 else { throw FontFormat.damaged }
            let metrics = Int(FontBytes.u16(hhea, 34))
            tables[hmtx] = try WOFF2Glyf.reconstructHmtx(h.data, glyphs: glyphCount, metrics: metrics, xMins: xMins)
        }
        if raw[loca]?.transformed == true && raw[glyf]?.transformed != true { throw FontFormat.damaged }
        return SFNTFont(flavor: flavor, tables: tables)
    }

    /// WOFF2 with every table untransformed (glyf and loca use the null transform), all of them in
    /// one Brotli stream.
    public static func writeWOFF2(_ input: SFNTFont, brotli: ([UInt8]) -> [UInt8] = BrotliEncoder.compress) throws -> [UInt8] {
        let font = try normalised(input)
        let glyf = FontTag.value("glyf"), loca = FontTag.value("loca")
        var tags = font.tables.keys.sorted()
        // loca follows glyf directly in the directory.
        if tags.contains(glyf), tags.contains(loca) {
            tags.removeAll { $0 == loca }
            tags.insert(loca, at: tags.firstIndex(of: glyf)! + 1)
        }
        var directory: [UInt8] = []
        var stream: [UInt8] = []
        var sfntSize = 12 + 16 * tags.count
        for tag in tags {
            let data = font.tables[tag]!
            let known = woff2Tags.firstIndex { FontTag.value($0) == tag }
            let version: UInt8 = (tag == glyf || tag == loca) ? 3 : 0
            directory.append(UInt8(known ?? 63) | version << 6)
            if known == nil { FontBytes.put32(tag, &directory) }
            directory += FontBytes.base128(UInt32(data.count))
            stream += data
            sfntSize += (data.count + 3) & ~3
        }
        let compressed = brotli(stream)
        var length = 48 + directory.count + compressed.count
        length = (length + 3) & ~3
        var out: [UInt8] = []
        FontBytes.put32(FontTag.value("wOF2"), &out)
        FontBytes.put32(font.flavor, &out)
        FontBytes.put32(UInt32(length), &out)
        FontBytes.put16(UInt16(tags.count), &out)
        FontBytes.put16(0, &out)
        FontBytes.put32(UInt32(sfntSize), &out)
        FontBytes.put32(UInt32(compressed.count), &out)
        FontBytes.put16(1, &out)
        FontBytes.put16(0, &out)
        out += [UInt8](repeating: 0, count: 20)
        out += directory
        out += compressed
        FontBytes.pad4(&out)
        return out
    }
}

/// Undoing WOFF2's glyf/loca and hmtx transforms.
enum WOFF2Glyf {
    struct Reconstructed {
        var glyf: [UInt8]
        var loca: [UInt8]
        /// Each glyph's xMin (0 for empty ones), for the hmtx transform.
        var xMins: [Int]
    }

    static func withSign(_ flag: Int, _ value: Int) -> Int { flag & 1 != 0 ? value : -value }

    static func reconstruct(_ data: [UInt8]) throws -> Reconstructed {
        var header = FontBytes.Reader(data)
        _ = try header.u16()
        let options = try header.u16()
        let glyphs = try Int(header.u16())
        let indexFormat = try header.u16()
        var sizes: [Int] = []
        for _ in 0..<7 { sizes.append(try Int(header.u32())) }
        var offset = header.p
        var streams: [FontBytes.Reader] = []
        for size in sizes {
            guard size >= 0, offset + size <= data.count else { throw FontFormat.damaged }
            streams.append(FontBytes.Reader(data, from: offset, to: offset + size))
            offset += size
        }
        var contours = streams[0], points = streams[1], flagStream = streams[2], glyphStream = streams[3]
        var composites = streams[4], boxes = streams[5], instructions = streams[6]
        var overlap: [UInt8]?
        if options & 1 != 0 {
            let length = (glyphs + 7) >> 3
            guard offset + length <= data.count else { throw FontFormat.damaged }
            overlap = Array(data[offset..<(offset + length)])
        }
        let bitmap = try Array(boxes.bytes(((glyphs + 31) >> 5) << 2))

        var glyf: [UInt8] = []
        var locations: [Int] = []
        var xMins: [Int] = []
        for gid in 0..<glyphs {
            locations.append(glyf.count)
            let contourCount = try contours.i16()
            let hasBox = bitmap[gid >> 3] & (0x80 >> UInt8(gid & 7)) != 0
            var xMin = 0
            if contourCount == 0 {
                guard !hasBox else { throw FontFormat.damaged }
            } else if contourCount == -1 {
                guard hasBox else { throw FontFormat.damaged }
                let start = composites.p
                var haveInstructions = false
                while true {
                    let flags = try composites.u16()
                    _ = try composites.u16()
                    var n = flags & 0x0001 != 0 ? 4 : 2
                    if flags & 0x0008 != 0 { n += 2 } else if flags & 0x0040 != 0 { n += 4 } else if flags & 0x0080 != 0 { n += 8 }
                    _ = try composites.bytes(n)
                    if flags & 0x0100 != 0 { haveInstructions = true }
                    if flags & 0x0020 == 0 { break }
                }
                let parts = data[start..<composites.p]
                var box: [Int] = []
                for _ in 0..<4 { box.append(try boxes.i16()) }
                xMin = box[0]
                FontBytes.put16(UInt16(bitPattern: -1), &glyf)
                for v in box { FontBytes.put16(UInt16(bitPattern: Int16(truncatingIfNeeded: v)), &glyf) }
                glyf += parts
                if haveInstructions {
                    let length = try glyphStream.u255()
                    FontBytes.put16(UInt16(length), &glyf)
                    glyf += try instructions.bytes(length)
                }
            } else if contourCount > 0 {
                var ends: [Int] = []
                var total = 0
                for _ in 0..<contourCount {
                    total += try points.u255()
                    ends.append(total - 1)
                }
                let flags = try flagStream.bytes(total)
                var xs: [Int] = [], ys: [Int] = [], onCurve: [Bool] = []
                xs.reserveCapacity(total); ys.reserveCapacity(total); onCurve.reserveCapacity(total)
                var x = 0, y = 0
                for raw in flags {
                    onCurve.append(raw >> 7 == 0)
                    let f = Int(raw & 0x7F)
                    let count = f < 84 ? 1 : f < 120 ? 2 : f < 124 ? 3 : 4
                    let t = try glyphStream.bytes(count).map(Int.init)
                    let dx: Int, dy: Int
                    if f < 10 {
                        dx = 0
                        dy = withSign(f, ((f & 14) << 7) + t[0])
                    } else if f < 20 {
                        dx = withSign(f, (((f - 10) & 14) << 7) + t[0])
                        dy = 0
                    } else if f < 84 {
                        let b0 = f - 20
                        dx = withSign(f, 1 + (b0 & 0x30) + (t[0] >> 4))
                        dy = withSign(f >> 1, 1 + ((b0 & 0x0C) << 2) + (t[0] & 0x0F))
                    } else if f < 120 {
                        let b0 = f - 84
                        dx = withSign(f, 1 + ((b0 / 12) << 8) + t[0])
                        dy = withSign(f >> 1, 1 + (((b0 % 12) >> 2) << 8) + t[1])
                    } else if f < 124 {
                        dx = withSign(f, (t[0] << 4) + (t[1] >> 4))
                        dy = withSign(f >> 1, ((t[1] & 0x0F) << 8) + t[2])
                    } else {
                        dx = withSign(f, (t[0] << 8) + t[1])
                        dy = withSign(f >> 1, (t[2] << 8) + t[3])
                    }
                    x += dx
                    y += dy
                    xs.append(x)
                    ys.append(y)
                }
                let instructionLength = try glyphStream.u255()
                let code = try instructions.bytes(instructionLength)
                var box: [Int]
                if hasBox {
                    box = []
                    for _ in 0..<4 { box.append(try boxes.i16()) }
                } else if total > 0 {
                    box = [xs.min()!, ys.min()!, xs.max()!, ys.max()!]
                } else {
                    box = [0, 0, 0, 0]
                }
                xMin = box[0]
                FontBytes.put16(UInt16(contourCount), &glyf)
                for v in box { FontBytes.put16(UInt16(bitPattern: Int16(truncatingIfNeeded: v)), &glyf) }
                for e in ends { FontBytes.put16(UInt16(truncatingIfNeeded: e), &glyf) }
                FontBytes.put16(UInt16(instructionLength), &glyf)
                glyf += code
                var flagBytes: [UInt8] = [], xBytes: [UInt8] = [], yBytes: [UInt8] = []
                var px = 0, py = 0
                let overlaps = overlap.map { $0[gid >> 3] & (0x80 >> UInt8(gid & 7)) != 0 } ?? false
                for i in 0..<total {
                    var f: UInt8 = onCurve[i] ? 0x01 : 0
                    if i == 0 && overlaps { f |= 0x40 }
                    let dx = xs[i] - px, dy = ys[i] - py
                    px = xs[i]
                    py = ys[i]
                    if dx == 0 {
                        f |= 0x10
                    } else if abs(dx) <= 255 {
                        f |= 0x02 | (dx > 0 ? 0x10 : 0)
                        xBytes.append(UInt8(abs(dx)))
                    } else {
                        FontBytes.put16(UInt16(bitPattern: Int16(truncatingIfNeeded: dx)), &xBytes)
                    }
                    if dy == 0 {
                        f |= 0x20
                    } else if abs(dy) <= 255 {
                        f |= 0x04 | (dy > 0 ? 0x20 : 0)
                        yBytes.append(UInt8(abs(dy)))
                    } else {
                        FontBytes.put16(UInt16(bitPattern: Int16(truncatingIfNeeded: dy)), &yBytes)
                    }
                    flagBytes.append(f)
                }
                glyf += flagBytes + xBytes + yBytes
            } else {
                throw FontFormat.damaged
            }
            xMins.append(xMin)
            FontBytes.pad4(&glyf)
        }
        locations.append(glyf.count)
        var loca: [UInt8] = []
        if indexFormat == 0 {
            guard glyf.count / 2 <= Int(UInt16.max) else { throw FontFormat.damaged }
            for l in locations { FontBytes.put16(UInt16(l / 2), &loca) }
        } else {
            for l in locations { FontBytes.put32(UInt32(l), &loca) }
        }
        return Reconstructed(glyf: glyf, loca: loca, xMins: xMins)
    }

    static func reconstructHmtx(_ data: [UInt8], glyphs: Int, metrics: Int, xMins: [Int]) throws -> [UInt8] {
        guard metrics >= 1, metrics <= glyphs, xMins.count == glyphs else { throw FontFormat.damaged }
        var r = FontBytes.Reader(data)
        let flags = try r.u8()
        var advances: [UInt16] = []
        for _ in 0..<metrics { advances.append(try r.u16()) }
        var bearings: [Int] = []
        if flags & 1 == 0 {
            for _ in 0..<metrics { bearings.append(try r.i16()) }
        } else {
            bearings += xMins[0..<metrics]
        }
        if flags & 2 == 0 {
            for _ in metrics..<glyphs { bearings.append(try r.i16()) }
        } else {
            bearings += xMins[metrics..<glyphs]
        }
        var out: [UInt8] = []
        for i in 0..<glyphs {
            if i < metrics { FontBytes.put16(advances[i], &out) }
            FontBytes.put16(UInt16(bitPattern: Int16(truncatingIfNeeded: bearings[i])), &out)
        }
        return out
    }
}
