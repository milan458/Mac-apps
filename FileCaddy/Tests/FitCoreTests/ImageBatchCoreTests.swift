import Foundation
import XCTest
@testable import FitCore

// Images batch: the plain-Foundation parts of QR Code Maker and Compress GIF, tested on Linux too.

final class QRContentTests: XCTestCase {
    func testWiFiEscapesAndOpenNetworks() {
        XCTAssertEqual(QRContent.wifi(ssid: "My;Net", password: "p:w\\x", security: "WPA"), "WIFI:T:WPA;S:My\\;Net;P:p\\:w\\\\x;;")
        XCTAssertEqual(QRContent.wifi(ssid: "Café", password: ""), "WIFI:T:nopass;S:Café;;")
        XCTAssertEqual(QRContent.wifi(ssid: "Old", password: "12345", security: "wep"), "WIFI:T:WEP;S:Old;P:12345;;")
        XCTAssertTrue(QRContent.wifi(ssid: "Hidden", password: "x", hidden: true).hasSuffix("H:true;;"))
    }

    func testContactCard() {
        let card = QRContent.contact(name: "Ada Park", phone: "+44 20 7946 0000", email: "ada@example.com", organisation: "Park, Ltd")
        let lines = card.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.first, "BEGIN:VCARD")
        XCTAssertEqual(lines.last, "END:VCARD")
        XCTAssertTrue(lines.contains("N:Park;Ada;;;"))
        XCTAssertTrue(lines.contains("FN:Ada Park"))
        XCTAssertTrue(lines.contains("ORG:Park\\, Ltd"))
        XCTAssertTrue(lines.contains("TEL;TYPE=CELL:+44 20 7946 0000"))
        XCTAssertTrue(lines.contains("EMAIL:ada@example.com"))
        XCTAssertEqual(QRContent.name(for: card), "Ada Park")
    }

    func testTextListsOnePerLineOrWhole() throws {
        let text = "https://example.com/menu\n\n  Hello there  \r\nmailto:ada@example.com?subject=Hi\n"
        let lines = try QRContent.entries(in: text, fileExtension: "txt", onePerLine: true, baseName: "list")
        XCTAssertEqual(lines.map(\.payload), ["https://example.com/menu", "Hello there", "mailto:ada@example.com?subject=Hi"])
        XCTAssertEqual(lines[1].name, "Hello there")
        XCTAssertEqual(lines[2].name, "ada@example.com")
        XCTAssertFalse(lines[0].name.isEmpty)

        let whole = try QRContent.entries(in: "line one\nline two\n", fileExtension: "txt", onePerLine: false, baseName: "note")
        XCTAssertEqual(whole, [QRContent.Entry(payload: "line one\nline two", name: "note")])
        let single = try QRContent.entries(in: "https://example.com\n", fileExtension: "txt", onePerLine: true, baseName: "Site")
        XCTAssertEqual(single.map(\.name), ["Site"])
        let typed = try QRContent.entries(in: "two\nlines", fileExtension: QRContent.typedExtension, onePerLine: true, baseName: "two")
        XCTAssertEqual(typed, [QRContent.Entry(payload: "two\nlines", name: "two")])
        XCTAssertEqual(try QRContent.entries(in: "\n \n", fileExtension: "txt", onePerLine: true, baseName: "x"), [])
    }

    func testSpreadsheetsByHeader() throws {
        let wifi = try QRContent.entries(in: "SSID,Password,Security\nHome,secret,WPA\nGuest,,\n", fileExtension: "csv",
                                         onePerLine: true, baseName: "networks")
        XCTAssertEqual(wifi, [QRContent.Entry(payload: "WIFI:T:WPA;S:Home;P:secret;;", name: "Wi-Fi Home"),
                              QRContent.Entry(payload: "WIFI:T:nopass;S:Guest;;", name: "Wi-Fi Guest")])

        let links = try QRContent.entries(in: "URL,File name\nhttps://a.example,Menu\nhttps://b.example,\n", fileExtension: "csv",
                                          onePerLine: true, baseName: "links")
        XCTAssertEqual(links.map(\.payload), ["https://a.example", "https://b.example"])
        XCTAssertEqual(links[0].name, "Menu")

        let people = try QRContent.entries(in: "Name\tPhone\tEmail\nAda Park\t0123\tada@example.com\n", fileExtension: "tsv",
                                           onePerLine: true, baseName: "people")
        XCTAssertEqual(people.count, 1)
        XCTAssertTrue(people[0].payload.hasPrefix("BEGIN:VCARD"))
        XCTAssertTrue(people[0].payload.contains("TEL;TYPE=CELL:0123"))
        XCTAssertEqual(people[0].name, "Ada Park")

        let bare = try QRContent.entries(in: "https://a.example,Alpha\nhttps://b.example,Beta\n", fileExtension: "csv",
                                         onePerLine: true, baseName: "bare")
        XCTAssertEqual(bare.map(\.name), ["Alpha", "Beta"])
    }

    func testContactsFileGivesOneCodePerCard() throws {
        let vcf = "BEGIN:VCARD\nVERSION:3.0\nFN:Ada Park\nEND:VCARD\nBEGIN:VCARD\nVERSION:3.0\nFN:Bo Lee\nTEL:1\nEND:VCARD\n"
        let entries = try QRContent.entries(in: vcf, fileExtension: "vcf", onePerLine: true, baseName: "contacts")
        XCTAssertEqual(entries.map(\.name), ["Ada Park", "Bo Lee"])
        XCTAssertEqual(entries[1].payload, "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Bo Lee\r\nTEL:1\r\nEND:VCARD")
    }

    func testTooLongOrTooMany() {
        let long = String(repeating: "a", count: QRContent.maxBytes + 1)
        XCTAssertThrowsError(try QRContent.entries(in: long, fileExtension: "txt", onePerLine: true, baseName: "x"))
        let many = (0...QRContent.maxEntries).map { "line \($0)" }.joined(separator: "\n")
        XCTAssertThrowsError(try QRContent.entries(in: many, fileExtension: "txt", onePerLine: true, baseName: "x"))
    }

    func testNames() {
        XCTAssertEqual(QRContent.name(for: "WIFI:T:WPA;S:Home\\;Net;P:x;;"), "Wi-Fi Home;Net")
        XCTAssertEqual(QRContent.name(for: "tel:+441234"), "+441234")
        XCTAssertEqual(QRContent.name(for: "a/b: c"), "a-b- c")
        XCTAssertEqual(QRContent.name(for: "   "), "QR code")
    }
}

final class QRMatrixTests: XCTestCase {
    /// A 21-module symbol drawn with a 2-pixel margin, dark only at three corners and one centre module.
    private func bitmap() -> (dark: [Bool], size: Int) {
        let size = 25
        var dark = [Bool](repeating: false, count: size * size)
        for (x, y) in [(2, 2), (22, 2), (2, 22), (12, 12), (13, 12)] { dark[y * size + x] = true }
        return (dark, size)
    }

    func testTrimsToTheSymbol() throws {
        let b = bitmap()
        let m = try XCTUnwrap(QRMatrix.trimmed(dark: b.dark, width: b.size, height: b.size))
        XCTAssertEqual(m.size, 21)
        XCTAssertTrue(m[x: 0, y: 0])
        XCTAssertTrue(m[x: 20, y: 0])
        XCTAssertTrue(m[x: 0, y: 20])
        XCTAssertFalse(m[x: 20, y: 20])
        XCTAssertTrue(m[x: 10, y: 10] && m[x: 11, y: 10])
        XCTAssertFalse(m[x: 1, y: 1])

        var notSquare = [Bool](repeating: false, count: 30 * 30)
        notSquare[0] = true
        notSquare[29 * 30 + 21] = true
        XCTAssertNil(QRMatrix.trimmed(dark: notSquare, width: 30, height: 30))
        XCTAssertNil(QRMatrix.trimmed(dark: [Bool](repeating: false, count: 4), width: 2, height: 2))
    }

    func testSVGRunsAndBackground() throws {
        let b = bitmap()
        let m = try XCTUnwrap(QRMatrix.trimmed(dark: b.dark, width: b.size, height: b.size))
        let svg = m.svg(margin: 4, foreground: "#112233", background: "#FFFFFF", pixels: 512)
        XCTAssertTrue(svg.contains("viewBox=\"0 0 29 29\""))
        XCTAssertTrue(svg.contains("width=\"512\""))
        XCTAssertTrue(svg.contains("<rect width=\"29\" height=\"29\" fill=\"#FFFFFF\"/>"))
        XCTAssertTrue(svg.contains("fill=\"#112233\""))
        XCTAssertTrue(svg.contains("M4 4h1v1h-1z"))
        XCTAssertTrue(svg.contains("M14 14h2v1h-2z"), "neighbouring modules become one run")
        XCTAssertEqual(svg.components(separatedBy: "z").count - 1, 4)
        XCTAssertFalse(m.svg(background: nil).contains("<rect"))
    }
}

final class GIFEncodingTests: XCTestCase {
    /// A frame of `width`×`height` filled with one opaque colour.
    private func solid(_ width: Int, _ height: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8) -> [UInt8] {
        (0..<(width * height)).flatMap { _ in [r, g, b, 255] }
    }

    func testLZWRoundTrips() {
        var seed: UInt32 = 12345
        func next() -> UInt32 { seed = seed &* 1_103_515_245 &+ 12345; return seed >> 16 }
        // Few symbols fill the 4096-entry table quickly, so clear codes are exercised too.
        let small = (0..<60_000).map { _ in UInt8(next() % 4) }
        let random = (0..<20_000).map { _ in UInt8(next() % 256) }
        let runs = [UInt8](repeating: 7, count: 50_000)
        for (data, minCodeSize) in [(small, 2), (random, 8), (runs, 3), ([UInt8](), 2), ([UInt8(1)], 2)] {
            let compressed = data.withUnsafeBufferPointer { GIFEncoder.lzw($0, minCodeSize: minCodeSize) }
            XCTAssertEqual(TestGIF.lzwDecode(compressed, minCodeSize: minCodeSize, count: data.count), data,
                           "\(data.count) symbols at \(minCodeSize) bits")
        }
    }

    func testFramesAreDiffedMergedAndDecodable() throws {
        let w = 8, h = 6
        var histogram = GIFPalette.Histogram()
        let red = solid(w, h, 255, 0, 0)
        var redBlue = red
        for y in 2..<4 { for x in 3..<5 { let o = (y * w + x) * 4; redBlue[o] = 0; redBlue[o + 2] = 255 } }
        for frame in [red, redBlue] { frame.withUnsafeBufferPointer { histogram.add(rgba: $0, width: w, height: h, bytesPerRow: w * 4) } }
        let palette = histogram.palette(maxColours: 16)
        XCTAssertEqual(palette.count, 2)

        var settings = GIFEncoder.Settings()
        settings.dither = false
        let encoder = GIFEncoder(width: w, height: h, palette: palette, settings: settings)
        for (frame, delay) in [(red, 0.1), (red, 0.1), (redBlue, 0.25)] {
            frame.withUnsafeBufferPointer { encoder.add(rgba: $0, bytesPerRow: w * 4, delay: delay) }
        }
        let data = encoder.finish()
        XCTAssertEqual(encoder.framesWritten, 2, "the repeated frame is merged into the first")

        let gif = try TestGIF.decode(data)
        XCTAssertEqual(gif.width, w)
        XCTAssertEqual(gif.height, h)
        XCTAssertEqual(gif.loop, 0)
        XCTAssertEqual(gif.frames.map(\.delay), [20, 25])
        XCTAssertEqual(gif.frames[1].rect.w, 2, "only the changed pixels are stored")
        XCTAssertEqual(gif.frames[1].rect.h, 2)
        let last = try XCTUnwrap(gif.canvases.last)
        XCTAssertEqual(last[0], [255, 0, 0])
        XCTAssertEqual(last[2 * w + 3], [0, 0, 255])
        XCTAssertEqual(last[5 * w + 7], [255, 0, 0])
    }

    func testPaletteReducesManyColours() {
        let w = 256, h = 4
        var pixels = [UInt8]()
        for _ in 0..<h { for x in 0..<w { pixels += [UInt8(x), UInt8(255 - x), 128, 255] } }
        var histogram = GIFPalette.Histogram()
        pixels.withUnsafeBufferPointer { histogram.add(rgba: $0, width: w, height: h, bytesPerRow: w * 4) }
        XCTAssertFalse(histogram.sawTransparency)
        XCTAssertEqual(histogram.palette(maxColours: 16).count, 16)
        XCTAssertEqual(histogram.palette(maxColours: 256).count, 32, "5-bit bins: 32 shades of the gradient")
    }

    func testTransparencyIsSeen() {
        var histogram = GIFPalette.Histogram()
        let clear = [UInt8](repeating: 0, count: 4 * 4 * 4)
        clear.withUnsafeBufferPointer { histogram.add(rgba: $0, width: 4, height: 4, bytesPerRow: 16) }
        XCTAssertTrue(histogram.sawTransparency)
    }

    func testTiming() {
        let kept = GIFTiming.keepEvery(2, delays: [0.1, 0.1, 0.1, 0.1, 0.1])
        XCTAssertEqual(kept.map { $0.index }, [0, 2, 4])
        XCTAssertEqual(kept.map { $0.delay }, [0.2, 0.2, 0.1])
        XCTAssertEqual(GIFTiming.keepEvery(1, delays: [0.5]).map { $0.delay }, [0.5])
        XCTAssertEqual(GIFTiming.centiseconds(start: 0, end: 0.005), 2)
        // Rounding is done on the running clock, so thirds add up to the right total.
        var total = 0
        var clock = 0.0
        for _ in 0..<30 { total += GIFTiming.centiseconds(start: clock, end: clock + 1.0 / 30); clock += 1.0 / 30 }
        XCTAssertEqual(total, 100)
    }

    func testSizeTargetsForGIFs() {
        XCTAssertEqual(SizeTargets.resolve("discord-emoji")?.bytes, 256 * ByteSize.kb)
        XCTAssertEqual(SizeTargets.resolve("slack-emoji")?.bytes, 128 * ByteSize.kb)
        XCTAssertEqual(Set(SizeTargets.all.map(\.id)).count, SizeTargets.all.count)
    }
}

/// A small GIF reader for the tests: enough to check what `GIFEncoder` writes.
enum TestGIF {
    struct Frame {
        var rect: (x: Int, y: Int, w: Int, h: Int)
        var delay: Int
        var transparent: Int?
        var indices: [UInt8]
    }

    struct Decoded {
        var width = 0, height = 0
        var loop: Int?
        var table: [[UInt8]] = []
        var frames: [Frame] = []
        /// What a viewer shows after each frame (RGB per pixel), frames drawn over the last.
        var canvases: [[[UInt8]]] = []
    }

    struct Bad: Error {}

    static func decode(_ data: Data) throws -> Decoded {
        let b = [UInt8](data)
        var i = 0
        func byte() throws -> Int { guard i < b.count else { throw Bad() }; i += 1; return Int(b[i - 1]) }
        func short() throws -> Int {
            let lo = try byte()
            let hi = try byte()
            return lo | hi << 8
        }
        func subBlocks() throws -> [UInt8] {
            var out: [UInt8] = []
            while true {
                let n = try byte()
                if n == 0 { return out }
                guard i + n <= b.count else { throw Bad() }
                out += b[i..<(i + n)]
                i += n
            }
        }
        guard b.count > 13, String(decoding: b[0..<6], as: UTF8.self) == "GIF89a" else { throw Bad() }
        i = 6
        var g = Decoded()
        g.width = try short()
        g.height = try short()
        let packed = try byte()
        _ = try byte(); _ = try byte()
        if packed & 0x80 != 0 {
            for _ in 0..<(1 << ((packed & 7) + 1)) {
                let r = try byte(), gr = try byte(), bl = try byte()
                g.table.append([UInt8(r), UInt8(gr), UInt8(bl)])
            }
        }
        var delay = 0
        var transparent: Int?
        var canvas = [[UInt8]](repeating: [0, 0, 0], count: g.width * g.height)
        while true {
            switch try byte() {
            case 0x21:
                let label = try byte()
                let body = try subBlocks()
                if label == 0xF9, body.count >= 4 {
                    delay = Int(body[1]) | Int(body[2]) << 8
                    transparent = body[0] & 1 != 0 ? Int(body[3]) : nil
                } else if label == 0xFF, body.count >= 14, String(decoding: body[0..<11], as: UTF8.self) == "NETSCAPE2.0" {
                    g.loop = Int(body[12]) | Int(body[13]) << 8
                }
            case 0x2C:
                let x = try short(), y = try short(), w = try short(), h = try short()
                _ = try byte()
                let minCode = try byte()
                let indices = lzwDecode(try subBlocks(), minCodeSize: minCode, count: w * h)
                guard indices.count == w * h else { throw Bad() }
                g.frames.append(Frame(rect: (x, y, w, h), delay: delay, transparent: transparent, indices: indices))
                for yy in 0..<h {
                    for xx in 0..<w {
                        let index = Int(indices[yy * w + xx])
                        if index == transparent { continue }
                        canvas[(y + yy) * g.width + x + xx] = g.table[index]
                    }
                }
                g.canvases.append(canvas)
            case 0x3B:
                return g
            default:
                throw Bad()
            }
        }
    }

    /// The decoder side of GIF LZW, written straight from the specification.
    static func lzwDecode(_ bytes: [UInt8], minCodeSize: Int, count: Int) -> [UInt8] {
        let clear = 1 << minCodeSize, end = clear + 1
        var codeSize = minCodeSize + 1
        var table: [[UInt8]] = (0..<clear).map { [UInt8($0)] } + [[], []]
        var out: [UInt8] = []
        var previous: [UInt8]?
        var bitPos = 0
        func read() -> Int? {
            guard bitPos + codeSize <= bytes.count * 8 else { return nil }
            var v = 0
            for k in 0..<codeSize {
                let bit = (Int(bytes[(bitPos + k) / 8]) >> ((bitPos + k) % 8)) & 1
                v |= bit << k
            }
            bitPos += codeSize
            return v
        }
        while let code = read() {
            if code == clear {
                table = (0..<clear).map { [UInt8($0)] } + [[], []]
                codeSize = minCodeSize + 1
                previous = nil
                continue
            }
            if code == end { break }
            let entry: [UInt8]
            if code < table.count {
                entry = table[code]
                if let previous { table.append(previous + [entry[0]]) }
            } else if let previous {
                entry = previous + [previous[0]]
                table.append(entry)
            } else {
                break
            }
            out += entry
            previous = entry
            if table.count == (1 << codeSize) && codeSize < 12 { codeSize += 1 }
        }
        return out
    }
}
