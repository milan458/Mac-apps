import CoreGraphics
import CoreText
import Foundation
import FitCore
import FitTools
import ImageIO
import PDFKit
import XCTest

/// Sample files generated on the fly, so tests need no binary fixtures in the repo.
enum Fixtures {
    /// A fresh temporary folder, removed by the caller's tearDown if wanted.
    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("FitUnderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A photo-like gradient with noise (so it compresses like a real photo, not like a flat colour).
    static func cgImage(width: Int = 1600, height: Int = 1200, alpha: Bool = false, seed: UInt32 = 1) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
        let buffer = ctx.data!.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * height)
        var rng = seed
        for y in 0..<height {
            for x in 0..<width {
                rng = rng &* 1_103_515_245 &+ 12_345
                let noise = Int((rng >> 16) & 0x1F)
                let o = y * ctx.bytesPerRow + x * 4
                buffer[o] = UInt8(min(255, x * 255 / width + noise / 2))
                buffer[o + 1] = UInt8(min(255, y * 255 / height + noise / 3))
                buffer[o + 2] = UInt8(min(255, ((x + y) % 256) / 2 + noise))
                buffer[o + 3] = alpha ? (x < width / 4 ? 0 : 255) : 255
                if alpha && x < width / 4 { buffer[o] = 0; buffer[o + 1] = 0; buffer[o + 2] = 0 }
            }
        }
        return ctx.makeImage()!
    }

    /// Writes an image with optional GPS + EXIF metadata. Returns its URL.
    @discardableResult
    static func image(in dir: URL, name: String = "photo.jpg", width: Int = 1600, height: Int = 1200,
                      alpha: Bool = false, gps: Bool = false, quality: Double = 0.95, orientation: Int = 1) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let ext = url.pathExtension.lowercased()
        let type = ext == "png" ? "public.png" : ext == "heic" ? "public.heic" : ext == "tiff" ? "public.tiff" : "public.jpeg"
        let dest = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil)!
        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:07:14 10:30:00"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "FitUnderTests", kCGImagePropertyTIFFOrientation: orientation],
        ]
        if gps {
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: 48.8584, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 2.2945, kCGImagePropertyGPSLongitudeRef: "E",
            ]
        }
        CGImageDestinationAddImage(dest, cgImage(width: width, height: height, alpha: alpha), props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ToolFailure("fixture image failed") }
        return url
    }

    /// A PDF with `pages` pages of text; optionally a large photo on each page (for compression tests)
    /// and an odd page size or rotation.
    @discardableResult
    static func pdf(in dir: URL, name: String = "doc.pdf", pages: Int = 3, withPhotos: Bool = false,
                    pageSize: CGSize = CGSize(width: 612, height: 792), textPrefix: String = "Page") throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: pageSize)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        let photo = withPhotos ? cgImage(width: 2400, height: 1800) : nil
        for i in 1...pages {
            ctx.beginPDFPage(nil)
            if let photo {
                ctx.draw(photo, in: CGRect(x: 36, y: 300, width: pageSize.width - 72, height: (pageSize.width - 72) * 0.75))
            }
            drawText("\(textPrefix) \(i) of \(pages). The quick brown fox jumps over the lazy dog.", in: ctx, at: CGPoint(x: 72, y: 120), size: 18)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    /// A PDF whose pages are only an image of text (a "scan"), for OCR tests.
    @discardableResult
    static func scannedPDF(in dir: URL, name: String = "scan.pdf", text: String = "INVOICE NUMBER 4521") throws -> URL {
        let width = 1700, height = 2200
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let bctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        bctx.setFillColor(CGColor(gray: 1, alpha: 1))
        bctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        drawText(text, in: bctx, at: CGPoint(x: 150, y: 1800), size: 90)
        let img = bctx.makeImage()!
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        ctx.draw(img, in: box)
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    /// An image of black text on white, for OCR tests.
    @discardableResult
    static func textImage(in dir: URL, name: String = "text.png", text: String = "HELLO FITUNDER 2026",
                          transparent: Bool = false) throws -> URL {
        let width = 1400, height = 400
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: transparent ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
        if !transparent {
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        drawText(text, in: ctx, at: CGPoint(x: 60, y: 160), size: 80)
        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return url
    }

    static func drawText(_ text: String, in ctx: CGContext, at point: CGPoint, size: CGFloat) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }

    /// A file that claims to be one type but is garbage (the "broken file" case).
    @discardableResult
    static func broken(in dir: URL, name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data("this is not really a \(url.pathExtension) file".utf8).write(to: url)
        return url
    }
}

/// Runs a tool through the real job pipeline, saving into `dir`.
func runTool(_ id: String, _ inputs: [URL], into dir: URL, set assignments: [String] = [], preset: String? = nil) async throws -> [ItemOutcome] {
    let tool = try XCTUnwrap(ToolRegistry.tool(id: id), "no tool \(id)")
    var options = try preset.flatMap { try tool.presetJSON(named: $0) } ?? tool.defaultOptionsJSON()
    if !assignments.isEmpty { options = try OptionsCoding.overlay(options, assignments: assignments) }
    return await JobRunner().runToCompletion(tool: tool, inputs: inputs, options: options, location: .folder(dir))
}

extension ItemOutcome {
    var report: ItemReport? { if case .done(let r) = self { return r }; return nil }
    var failure: ToolFailure? { if case .failed(let f) = self { return f }; return nil }
    var skipReason: String? { if case .skipped(let r) = self { return r }; return nil }
    var isSkipped: Bool { skipReason != nil }
    var isFailed: Bool { failure != nil }
}
