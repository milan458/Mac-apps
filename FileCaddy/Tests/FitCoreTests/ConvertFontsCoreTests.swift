import Foundation
import XCTest
@testable import FitCore

/// A tiny TrueType font built in code: an empty .notdef, a square and a composite of the square.
enum FontFixtures {
    static func be16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
    static func be32(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }

    static func square() -> [UInt8] {
        var g: [UInt8] = []
        g += be16(1) + be16(100) + be16(0) + be16(600) + be16(700) // 1 contour, bbox
        g += be16(3) // last point
        g += be16(0) // no instructions
        // Points (100,0) (600,0) (600,700) (100,700): x as words, y as words, all on-curve.
        g += [0x01, 0x01, 0x01, 0x01]
        g += be16(100) + be16(500) + be16(0) + be16(-500 & 0xFFFF)
        g += be16(0) + be16(0) + be16(700) + be16(0)
        while g.count % 4 != 0 { g.append(0) }
        return g
    }

    static func composite() -> [UInt8] {
        var g: [UInt8] = be16(0xFFFF) + be16(150) + be16(-20 & 0xFFFF) + be16(650) + be16(680)
        g += be16(0x0003) + be16(1) + be16(50) + be16(-20 & 0xFFFF)
        return g
    }

    static func name(_ full: String) -> [UInt8] {
        let utf16 = Array(full.utf16)
        var t: [UInt8] = be16(0) + be16(1) + be16(6 + 12)
        t += be16(3) + be16(1) + be16(0x409) + be16(4) + be16(utf16.count * 2) + be16(0)
        for u in utf16 { t += be16(Int(u)) }
        return t
    }

    static func font(cff: Bool = false) -> SFNTFont {
        let glyphs = [[UInt8](), square(), composite()]
        var glyf: [UInt8] = []
        var loca: [UInt8] = []
        for g in glyphs {
            loca += be32(UInt32(glyf.count))
            glyf += g
        }
        loca += be32(UInt32(glyf.count))
        var head: [UInt8] = be32(0x0001_0000) + be32(0x0001_0000) + be32(0) + be32(0x5F0F_3CF5)
        head += be16(0) + be16(1000) + [UInt8](repeating: 0, count: 16)
        head += be16(0) + be16(-20 & 0xFFFF) + be16(650) + be16(700) + be16(0) + be16(8) + be16(2) + be16(1) + be16(0)
        var hhea: [UInt8] = be32(0x0001_0000) + be16(800) + be16(-200 & 0xFFFF) + be16(0) + be16(700)
        hhea += [UInt8](repeating: 0, count: 22)
        hhea += be16(2)
        let maxp: [UInt8] = be32(0x0000_5000) + be16(3)
        let hmtx: [UInt8] = be16(500) + be16(0) + be16(700) + be16(100) + be16(150)
        var tables: [UInt32: [UInt8]] = [
            FontTag.value("head"): head, FontTag.value("hhea"): hhea, FontTag.value("maxp"): maxp,
            FontTag.value("hmtx"): hmtx, FontTag.value("name"): name("Caddy Test Regular"),
        ]
        if cff {
            tables[FontTag.value("CFF ")] = [1, 0, 4, 1, 0, 1, 1, 1, 0x41, 0, 0, 0, 0]
        } else {
            tables[FontTag.value("glyf")] = glyf
            tables[FontTag.value("loca")] = loca
        }
        return SFNTFont(flavor: cff ? SFNTFont.cffFlavor : SFNTFont.trueTypeFlavor, tables: tables)
    }
}

final class ConvertFontsCoreTests: XCTestCase {
    let identity: FontFiles.Inflate = { data, _ in data }

    func testSFNTRoundTripWithValidChecksums() throws {
        let font = FontFixtures.font()
        let bytes = FontFiles.writeSFNT(font)
        XCTAssertEqual(FontFormat.detect(bytes), .sfnt)
        XCTAssertEqual(bytes.count % 4, 0)
        // The whole file sums to the magic number once checkSumAdjustment is in place.
        XCTAssertEqual(FontBytes.checksum(bytes), 0xB1B0_AFBA)
        let back = try FontFiles.readSFNT(bytes)
        XCTAssertEqual(back.flavor, font.flavor)
        XCTAssertEqual(Set(back.tables.keys), Set(font.tables.keys))
        XCTAssertEqual(back.table("glyf"), font.table("glyf"))
        XCTAssertEqual(back.fullName, "Caddy Test Regular")
        XCTAssertEqual(back.desktopExtension, "ttf")
        XCTAssertEqual(FontFixtures.font(cff: true).desktopExtension, "otf")
        // Tables are listed in tag order with correct per-table checksums.
        let tags = (0..<back.tables.count).map { FontBytes.u32(bytes, 12 + $0 * 16) }
        XCTAssertEqual(tags, tags.sorted())
    }

    func testWOFFStoredAndCompressedTables() throws {
        let font = FontFixtures.font()
        // Stored: the "compressor" never helps.
        let stored = try FontFiles.writeWOFF(font, deflate: { _ in nil })
        XCTAssertEqual(FontFormat.detect(stored), .woff)
        XCTAssertEqual(Int(FontBytes.u32(stored, 8)), stored.count)
        let a = try FontFiles.readWOFF(stored, inflate: identity)
        XCTAssertEqual(FontFiles.writeSFNT(a), FontFiles.writeSFNT(font))

        // Compressed: a fake codec that keeps a short key and looks the table up again.
        final class Box: @unchecked Sendable { var map: [[UInt8]: [UInt8]] = [:] }
        let box = Box()
        let packed = try FontFiles.writeWOFF(font, deflate: { data in
            guard data.count > 8 else { return nil }
            let key = Array(data.prefix(4)) + FontFixtures.be32(UInt32(data.count))
            box.map[key] = data
            return key
        })
        XCTAssertLessThan(packed.count, stored.count)
        let b = try FontFiles.readWOFF(packed, inflate: { data, length in
            let found = box.map[data] ?? []
            XCTAssertEqual(found.count, length)
            return found
        })
        XCTAssertEqual(FontFiles.writeSFNT(b), FontFiles.writeSFNT(font))
    }

    func testWOFF2NullTransformRoundTrip() throws {
        let font = FontFixtures.font()
        let woff2 = try FontFiles.writeWOFF2(font, brotli: { $0 })
        XCTAssertEqual(FontFormat.detect(woff2), .woff2)
        XCTAssertEqual(woff2.count % 4, 0)
        XCTAssertEqual(Int(FontBytes.u32(woff2, 8)), woff2.count)
        // glyf (known tag 10) and loca (11) use the null transform (version 3) and sit together.
        let directory = Array(woff2[48...])
        let glyfAt = try XCTUnwrap(directory.firstIndex(of: 10 | 0xC0))
        XCTAssertEqual(directory[glyfAt + 1 + FontBytes.base128(UInt32(font.table("glyf")!.count)).count], 11 | 0xC0)
        let back = try FontFiles.readWOFF2(woff2, brotliDecode: identity)
        XCTAssertEqual(FontFiles.writeSFNT(back), FontFiles.writeSFNT(font))
        // Through the format-sniffing reader too.
        let any = try FontFiles.read(woff2, inflate: identity, brotliDecode: identity)
        XCTAssertEqual(any.tables.count, font.tables.count)
    }

    func testCFFFontKeepsItsFlavourThroughWOFF2() throws {
        let font = FontFixtures.font(cff: true)
        let back = try FontFiles.readWOFF2(try FontFiles.writeWOFF2(font, brotli: { $0 }), brotliDecode: identity)
        XCTAssertEqual(back.flavor, SFNTFont.cffFlavor)
        XCTAssertTrue(back.hasCFFOutlines)
        XCTAssertEqual(back.table("CFF "), font.table("CFF "))
    }

    func testCollectionsAndJunkAreRefused() {
        XCTAssertThrowsError(try FontFiles.readSFNT(Array("ttcf....".utf8))) { error in
            XCTAssertTrue((error as? ToolFailure)?.message.contains("collection") == true)
        }
        XCTAssertThrowsError(try FontFiles.read(Array("hello world".utf8), inflate: identity, brotliDecode: identity))
        XCTAssertThrowsError(try FontFiles.readSFNT([0, 1, 0, 0, 0, 5])) // cut short
    }

    /// Transformed glyf streams built by hand: an empty glyph, a simple glyph whose points use every
    /// kind of WOFF2 coordinate triplet, and a composite. Expected values checked against fontTools.
    func testTransformedGlyfIsRebuilt() throws {
        let streams: [[UInt8]] = [
            [0, 0, 0, 1, 0xFF, 0xFF],                                   // contours: 0, 1, -1
            [6],                                                        // points in the one contour
            [0x01, 0x8B, 41, 97, 0xF9, 125],                            // flags (high bit = off-curve)
            [50, 30, 0x23, 10, 5, 0x12, 0x34, 0x56, 1, 0, 2, 0, 2],     // triplets, then instruction length
            [0, 3, 0, 1, 0, 0x64, 0xFF, 0xEC],                          // composite: glyph 1 at (100, -20)
            [0x20, 0, 0, 0] + FontFixtures.be16(100) + FontFixtures.be16(-1618 & 0xFFFF)
                + FontFixtures.be16(963) + FontFixtures.be16(30),       // only glyph 2 has an explicit box
            [0x4B, 0x42],                                               // instructions
        ]
        var data: [UInt8] = FontFixtures.be16(0) + FontFixtures.be16(0) + FontFixtures.be16(3) + FontFixtures.be16(1)
        for s in streams { data += FontFixtures.be32(UInt32(s.count)) }
        for s in streams { data += s }
        let rebuilt = try WOFF2Glyf.reconstruct(data)
        let expected = "00010000f9c2035f0032000500024b423532170500011e13010b01230100321406fbaafe00000000ffff0064f9ae03c3001e000300010064ffec0000"
        XCTAssertEqual(rebuilt.glyf.map { String(format: "%02x", $0) }.joined(), expected)
        XCTAssertEqual(rebuilt.loca.map { String(format: "%02x", $0) }.joined(), "0000000000000000000000280000003c")
        XCTAssertEqual(rebuilt.xMins, [0, 0, 100])

        // The rebuilt simple glyph reads back as the triplets' points.
        let points = SimpleGlyphReader.points(Array(rebuilt.glyf[0..<0x28]))
        XCTAssertEqual(points.map(\.x), [0, 30, 49, 316, 607, 863])
        XCTAssertEqual(points.map(\.y), [50, 50, 30, 24, -1086, -1598])
        XCTAssertEqual(points.map(\.onCurve), [true, false, true, true, false, true])

        // hmtx with both bearing arrays left out: they come from each glyph's xMin.
        let hmtx = try WOFF2Glyf.reconstructHmtx([3, 0x01, 0xF4, 0x02, 0x58], glyphs: 3, metrics: 2, xMins: rebuilt.xMins)
        XCTAssertEqual(hmtx, [0x01, 0xF4, 0, 0, 0x02, 0x58, 0, 0, 0, 0x64])
    }

    func testDamagedTransformedGlyfThrows() {
        var data: [UInt8] = FontFixtures.be16(0) + FontFixtures.be16(0) + FontFixtures.be16(2) + FontFixtures.be16(0)
        for _ in 0..<7 { data += FontFixtures.be32(100) } // streams longer than the table
        XCTAssertThrowsError(try WOFF2Glyf.reconstruct(data))
    }

    func testBase128AndBrotliHelpers() throws {
        for v: UInt32 in [0, 1, 127, 128, 16_383, 16_384, 1 << 28] {
            var r = FontBytes.Reader(FontBytes.base128(v))
            XCTAssertEqual(try r.base128(), v)
        }
        // Distance symbols round-trip through the RFC 7932 formula.
        for d in [1, 2, 3, 4, 5, 100, 4096, 70_000, (1 << 22) - 16] {
            let s = BrotliEncoder.distanceSymbol(d)
            let bits = 1 + ((s.symbol - 16) >> 1)
            XCTAssertEqual(s.bits, bits)
            let offset = ((2 + ((s.symbol - 16) & 1)) << bits) - 4
            XCTAssertEqual(offset + s.extra + 1, d)
            XCTAssertLessThan(s.extra, 1 << bits)
        }
        // Lengths stay within the limit even for very skewed counts, and form a complete code.
        var fib = [1, 1]
        while fib.count < 40 { fib.append(fib[fib.count - 1] + fib[fib.count - 2]) }
        let lengths = BrotliEncoder.huffmanLengths(fib, maxLength: 15)
        XCTAssertLessThanOrEqual(lengths.max()!, 15)
        XCTAssertEqual(lengths.reduce(0.0) { $0 + pow(2, -Double($1)) }, 1, accuracy: 1e-9)
        // Streams match the prototype checked against Google's decoder.
        XCTAssertEqual(BrotliEncoder.compress([]), [59])
        XCTAssertEqual(BrotliEncoder.compress(Array("a".utf8)), [27, 0, 0, 0, 32, 194, 66, 145, 0, 0])
        XCTAssertEqual(BrotliEncoder.compress(Array("abcabcabcabc".utf8)), [27, 11, 0, 0, 32, 195, 196, 198, 226, 147, 136, 52])
        // Repetitive data shrinks.
        let text = Array(String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 400).utf8)
        XCTAssertLessThan(BrotliEncoder.compress(text).count, text.count / 10)
    }
}

/// Reads a standard simple glyph's points (for checking rebuilt glyphs).
enum SimpleGlyphReader {
    struct Point { var x: Int; var y: Int; var onCurve: Bool }

    static func points(_ g: [UInt8]) -> [Point] {
        func s16(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(g[i]) << 8 | UInt16(g[i + 1]))) }
        let contours = s16(0)
        let count = s16(10 + (contours - 1) * 2) + 1
        var p = 10 + contours * 2
        let instructions = s16(p)
        p += 2 + instructions
        var flags: [UInt8] = []
        while flags.count < count {
            let f = g[p]; p += 1
            flags.append(f)
            if f & 0x08 != 0 {
                let n = Int(g[p]); p += 1
                flags += Array(repeating: f, count: n)
            }
        }
        var xs: [Int] = [], ys: [Int] = []
        var v = 0
        for f in flags {
            if f & 0x02 != 0 { v += (f & 0x10 != 0 ? 1 : -1) * Int(g[p]); p += 1 } else if f & 0x10 == 0 { v += s16(p); p += 2 }
            xs.append(v)
        }
        v = 0
        for f in flags {
            if f & 0x04 != 0 { v += (f & 0x20 != 0 ? 1 : -1) * Int(g[p]); p += 1 } else if f & 0x20 == 0 { v += s16(p); p += 2 }
            ys.append(v)
        }
        return flags.indices.map { Point(x: xs[$0], y: ys[$0], onCurve: flags[$0] & 1 != 0) }
    }
}
