import Compression
import CoreGraphics
import Foundation
import FitCore

/// Convert Fonts: web fonts (WOFF, WOFF2) to fonts you can install (TTF or OTF), and back. The
/// tables inside are kept exactly; only the wrapping changes. TrueType outlines stay TrueType and
/// PostScript (CFF) outlines stay PostScript, so a .ttf becomes .woff/.woff2 and back to .ttf, an
/// .otf likewise; changing the outlines themselves (TTF ↔ OTF) isn't supported.
public struct ConvertFontsTool: FileTool {
    public struct Options: ToolOptions {
        /// "desktop" (TTF or OTF, whichever the outlines are), "ttf", "otf", "woff2" or "woff".
        public var format: String = "desktop"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var web = Options(); web.format = "woff2"
            var old = Options(); old.format = "woff"
            return [
                ToolPreset("Install on this Mac", detail: "TTF or OTF from web fonts", Options()),
                ToolPreset("Website (WOFF2)", detail: "Smallest, every current browser", web),
                ToolPreset("Older browsers (WOFF)", detail: "For sites that still need it", old),
            ]
        }
    }

    public init() {}

    static let extensions: Set<String> = ["ttf", "otf", "woff", "woff2"]

    public let descriptor = ToolDescriptor(
        id: "convert-fonts",
        name: "Convert Fonts",
        summary: "Turn WOFF and WOFF2 web fonts into TTF or OTF fonts you can install, and fonts into WOFF2 for websites.",
        categories: [.files],
        accepts: [.other],
        keywords: ["font", "fonts", "font converter", "woff2 to ttf", "woff to ttf", "ttf to woff2", "otf to woff2", "woff2",
                   "woff", "ttf", "otf", "web font", "webfont", "install font", "typeface"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a font. Convert Fonts works on TTF, OTF, WOFF and WOFF2 files.")
        }
        let target = job.options.format.lowercased()
        guard ["desktop", "ttf", "otf", "woff2", "woff"].contains(target) else {
            throw ToolFailure("“\(job.options.format)” isn't a font format.", suggestion: "Use desktop, ttf, otf, woff2 or woff.")
        }
        let bytes: [UInt8]
        do { bytes = [UInt8](try Data(contentsOf: input)) } catch { throw ToolFailure.unreadable(input) }
        let detected = FontFormat.detect(bytes)
        let font = try FontFiles.read(bytes, inflate: Self.inflate, brotliDecode: Self.brotliDecode)
        job.progress(0.4)

        let outlines = font.hasCFFOutlines ? "PostScript (CFF)" : "TrueType"
        let natural = font.desktopExtension
        let outExt: String
        let data: [UInt8]
        switch target {
        case "woff2":
            if detected == .woff2 { throw ToolSkip("“\(input.lastPathComponent)” is already WOFF2.") }
            data = try FontFiles.writeWOFF2(font)
            outExt = "woff2"
        case "woff":
            if detected == .woff { throw ToolSkip("“\(input.lastPathComponent)” is already WOFF.") }
            data = try FontFiles.writeWOFF(font, deflate: Self.deflate)
            outExt = "woff"
        default:
            if target != "desktop" && target != natural {
                throw ToolFailure("This font has \(outlines) outlines, so it can only be saved as .\(natural), not .\(target).",
                                  suggestion: "Converting the outlines themselves (TTF ↔ OTF) isn't supported; choose “TTF or OTF” to get a font you can install.")
            }
            if detected == .sfnt {
                throw ToolSkip("“\(input.lastPathComponent)” is already a .\(natural) font you can install.")
            }
            data = FontFiles.writeSFNT(font)
            outExt = natural
        }
        job.progress(0.7)
        try Self.verify(data, against: font, format: outExt)
        job.progress(0.9)

        let out = job.output(for: input, suffix: "", ext: outExt)
        try Data(data).write(to: out)
        var notes: [String] = []
        if outExt == "woff2" {
            notes.append("Compressed with FileCaddy's own Brotli encoder: a little larger than Google's woff2 tool makes, and read by every browser.")
        }
        if ext == "otf" || ext == "ttf", natural != ext {
            notes.append("“\(input.lastPathComponent)” is named .\(ext) but holds \(outlines) outlines.")
        }
        let name = font.fullName.map { "\($0) · " } ?? ""
        return ToolProduct(file: out, notes: notes, detail: "\(name)\(ext.uppercased()) → \(outExt.uppercased()) · \(outlines)")
    }

    /// Reads the result back and checks it holds the same tables; a desktop font must also open in Core Graphics.
    static func verify(_ data: [UInt8], against font: SFNTFont, format: String) throws {
        let back: SFNTFont
        do {
            back = try FontFiles.read(data, inflate: inflate, brotliDecode: brotliDecode)
        } catch {
            throw ToolFailure("The converted font didn't read back correctly, so it wasn't saved.", suggestion: "Please send us the font; this is a bug.")
        }
        guard FontFiles.writeSFNT(back) == FontFiles.writeSFNT(font) else {
            throw ToolFailure("The converted font didn't match the original, so it wasn't saved.", suggestion: "Please send us the font; this is a bug.")
        }
        if format == "ttf" || format == "otf" {
            guard let provider = CGDataProvider(data: Data(data) as CFData), CGFont(provider) != nil else {
                throw ToolFailure("macOS can't open the converted font, so it wasn't saved.",
                                  suggestion: "The original font may be damaged or use a format macOS doesn't support.")
            }
        }
    }

    // MARK: Compression (Apple's Compression framework)

    static let brotli = compression_algorithm(rawValue: 0xB02) // COMPRESSION_BROTLI: decoding only

    static func process(_ input: [UInt8], capacity: Int, algorithm: compression_algorithm, encode: Bool) -> [UInt8]? {
        guard capacity > 0 else { return [] }
        var out = [UInt8](repeating: 0, count: capacity)
        let n = input.withUnsafeBufferPointer { src -> Int in
            out.withUnsafeMutableBufferPointer { dst -> Int in
                guard let s = src.baseAddress, let d = dst.baseAddress else { return 0 }
                return encode
                    ? compression_encode_buffer(d, capacity, s, input.count, nil, algorithm)
                    : compression_decode_buffer(d, capacity, s, input.count, nil, algorithm)
            }
        }
        guard n > 0 else { return nil }
        return Array(out.prefix(n))
    }

    /// zlib (RFC 1950) around raw DEFLATE, as WOFF needs.
    static func inflate(_ data: [UInt8], _ length: Int) throws -> [UInt8] {
        guard data.count > 6, data[0] & 0x0F == 8, (UInt16(data[0]) << 8 | UInt16(data[1])) % 31 == 0 else { throw FontFormat.damagedFont }
        let body = Array(data[2..<(data.count - 4)])
        guard let out = process(body, capacity: length, algorithm: COMPRESSION_ZLIB, encode: false), out.count == length else {
            throw FontFormat.damagedFont
        }
        return out
    }

    static func deflate(_ data: [UInt8]) -> [UInt8]? {
        guard let body = process(data, capacity: data.count + 1024, algorithm: COMPRESSION_ZLIB, encode: true) else { return nil }
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % 65_521
            b = (b + a) % 65_521
        }
        let adler = b << 16 | a
        return [0x78, 0x9C] + body + [UInt8(adler >> 24), UInt8((adler >> 16) & 0xFF), UInt8((adler >> 8) & 0xFF), UInt8(adler & 0xFF)]
    }

    static func brotliDecode(_ data: [UInt8], _ length: Int) throws -> [UInt8] {
        guard let out = process(data, capacity: length, algorithm: brotli, encode: false), out.count == length else {
            throw FontFormat.damagedFont
        }
        return out
    }
}

extension FontFormat {
    static let damagedFont = ToolFailure("This font file is damaged or cut short.", suggestion: "Download the font again and retry.")
}
