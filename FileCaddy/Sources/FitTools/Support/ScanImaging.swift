import CoreGraphics
import CoreImage
import Foundation
import FitCore
import ImageIO
import PDFKit
import Vision

/// Shared by Scan Document and Clean Up Scans: pixels in and out of Core Graphics, finding the
/// sheet of paper in a photo and squaring it up, and the clean-up itself (straighten, whiten,
/// remove specks, black and white). The pixel arithmetic lives in `ScanCleanup` (FitCore).
enum ScanImaging {
    static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

    /// How a cleaned page looks.
    enum Look: String {
        /// Paper made white, colours kept (pages without colour are stored grey).
        case colour
        case grey
        /// Black and white, stored at 1 bit per pixel.
        case bw
        /// No whitening: the picture as it was, only squared up and straightened.
        case original

        init(option: String) throws {
            switch option.lowercased() {
            case "colour", "color", "auto": self = .colour
            case "grey", "gray": self = .grey
            case "bw", "black-and-white", "mono": self = .bw
            case "original", "photo", "none": self = .original
            default:
                throw ToolFailure("“\(option)” isn't a look.", suggestion: "Use colour, grey, bw or original.")
            }
        }
    }

    // MARK: Pixels

    /// RGBX bytes (4 per pixel, rows top to bottom), on white.
    static func rgba(of image: CGImage) throws -> [UInt8] {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.setFillColor(white)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { throw ToolFailure("Not enough memory to clean up this page.", suggestion: "Try fewer pages at once.") }
        return pixels
    }

    /// 8-bit grey (rows top to bottom), on white.
    static func gray(of image: CGImage) throws -> GrayPlane {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 255, count: w * h)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { throw ToolFailure("Not enough memory to clean up this page.", suggestion: "Try fewer pages at once.") }
        return GrayPlane(width: w, height: h, pixels: pixels)
    }

    static func makeImage(rgba: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: srgb,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    static func makeImage(gray plane: GrayPlane) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(plane.pixels) as CFData) else { return nil }
        return CGImage(width: plane.width, height: plane.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: plane.width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// One bit per pixel, black where `plane` is darker than `threshold`. Tiny inside a PDF.
    static func makeBilevelImage(_ plane: GrayPlane, threshold: UInt8) -> CGImage? {
        let w = plane.width, h = plane.height
        let rowBytes = (w + 7) / 8
        var bits = [UInt8](repeating: 0xFF, count: rowBytes * h)
        plane.pixels.withUnsafeBufferPointer { px in
            bits.withUnsafeMutableBufferPointer { out in
                for y in 0..<h {
                    let row = y * w, outRow = y * rowBytes
                    for x in 0..<w where px[row + x] < threshold {
                        out[outRow + x / 8] &= ~(UInt8(0x80) >> (x % 8))
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bits) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: rowBytes,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Turned by `degrees` about its centre (positive is anticlockwise), same size, white behind.
    static func rotated(_ image: CGImage, degrees: Double) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(white)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        ctx.rotate(by: CGFloat(degrees * .pi / 180))
        ctx.translateBy(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// True when almost no pixel has colour (so the page can be stored grey).
    static func hasNoColour(_ rgba: [UInt8], width: Int, height: Int) -> Bool {
        let count = width * height
        guard count > 0 else { return true }
        var coloured = 0, sampled = 0
        rgba.withUnsafeBufferPointer { px in
            var i = 0
            while i < count {
                let o = i * 4
                let r = Int(px[o]), g = Int(px[o + 1]), b = Int(px[o + 2])
                if max(abs(r - g), abs(g - b), abs(r - b)) > 24 { coloured += 1 }
                sampled += 1
                i += 7
            }
        }
        return coloured <= max(2, sampled / 1500)
    }

    // MARK: The sheet in a photo

    /// The corners of the sheet of paper in a photo, 0…1 with the origin bottom-left (as Vision and
    /// Core Image use): top left, top right, bottom right, bottom left. Nil when there's no clear
    /// sheet, or it already fills the picture.
    static func findSheet(in image: CGImage) -> [CGPoint]? {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let document = VNDetectDocumentSegmentationRequest()
        if (try? handler.perform([document])) != nil, let found = document.results?.first, found.confidence >= 0.5,
           let quad = usable([found.topLeft, found.topRight, found.bottomRight, found.bottomLeft], in: image) {
            return quad
        }
        let rectangles = VNDetectRectanglesRequest()
        rectangles.minimumAspectRatio = 0.25
        rectangles.maximumAspectRatio = 1
        rectangles.minimumSize = 0.3
        rectangles.minimumConfidence = 0.6
        rectangles.quadratureTolerance = 25
        rectangles.maximumObservations = 1
        if (try? handler.perform([rectangles])) != nil, let found = rectangles.results?.first,
           let quad = usable([found.topLeft, found.topRight, found.bottomRight, found.bottomLeft], in: image) {
            return quad
        }
        // A light sheet on a darker table, by brightness alone.
        let small = ImageIOSupport.resized(image, maxWidth: 800, maxHeight: 800)
        guard let plane = try? gray(of: small), let corners = ScanCleanup.paperCorners(plane) else { return nil }
        let w = Double(plane.width), h = Double(plane.height)
        return usable(corners.map { CGPoint(x: $0.x / w, y: 1 - $0.y / h) }, in: image)
    }

    /// A quad worth squaring up: big enough to be the page, not already the whole picture, and with
    /// corners near square. A photographed sheet keeps its corners within about 30° of square even at
    /// an angle; a sheared quad is a block of text or a shadow, and squaring it up would skew the page.
    private static func usable(_ quad: [CGPoint], in image: CGImage) -> [CGPoint]? {
        guard quad.count == 4 else { return nil }
        let area = ScanCleanup.quadArea(quad.map { ScanPoint(x: Double($0.x), y: Double($0.y)) })
        guard area >= 0.12 && area <= 0.95 else { return nil }
        // In pixels, so the angles are the real ones.
        let p = quad.map { (x: Double($0.x) * Double(image.width), y: Double($0.y) * Double(image.height)) }
        var turn = 0.0
        for i in 0..<4 {
            let a = p[(i + 3) % 4], b = p[i], c = p[(i + 1) % 4]
            let v1 = (x: a.x - b.x, y: a.y - b.y), v2 = (x: c.x - b.x, y: c.y - b.y)
            let l1 = (v1.x * v1.x + v1.y * v1.y).squareRoot(), l2 = (v2.x * v2.x + v2.y * v2.y).squareRoot()
            guard l1 > 1, l2 > 1 else { return nil }
            let cross = v1.x * v2.y - v1.y * v2.x
            // Every corner turns the same way, or the quad is folded over itself.
            if turn == 0 { turn = cross } else if (turn > 0) != (cross > 0) { return nil }
            let degrees = acos(max(-1, min(1, (v1.x * v2.x + v1.y * v2.y) / (l1 * l2)))) * 180 / .pi
            guard (60...120).contains(degrees) else { return nil }
        }
        return quad
    }

    /// The sheet cut out and squared up with Core Image's perspective correction.
    static func squaredUp(_ image: CGImage, corners: [CGPoint]) -> CGImage? {
        guard corners.count == 4, let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        func point(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: p.y * h) }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(point(corners[0]), forKey: "inputTopLeft")
        filter.setValue(point(corners[1]), forKey: "inputTopRight")
        filter.setValue(point(corners[2]), forKey: "inputBottomRight")
        filter.setValue(point(corners[3]), forKey: "inputBottomLeft")
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard extent.width >= 32, extent.height >= 32, extent.width * extent.height <= 200_000_000 else { return nil }
        let context = CIContext(options: [.workingColorSpace: srgb, .outputColorSpace: srgb])
        return context.createCGImage(output, from: extent)
    }

    // MARK: Cleaning a page

    struct Cleaned {
        /// What goes on the page: 8-bit colour or grey, or 1-bit for black and white.
        let image: CGImage
        /// The same page at 8 bits, for reading its text.
        let readable: CGImage
        let bilevel: Bool
        /// How far the page was turned to straighten it, in degrees (0 = not turned).
        let turned: Double
        let blank: Bool
    }

    static func clean(_ source: CGImage, look: Look, whiten: Bool, straighten: Bool, despeckle: Bool, dpi: Double) throws -> Cleaned {
        var picture = source
        var turned = 0.0
        if straighten {
            let tilt = try ScanCleanup.skewAngle(gray(of: picture))
            if tilt != 0, let fixed = rotated(picture, degrees: -tilt) {
                picture = fixed
                turned = tilt
            }
        }
        let w = picture.width, h = picture.height
        var pixels = try rgba(of: picture)
        if whiten && look != .original { ScanCleanup.whiten(rgba: &pixels, width: w, height: h) }
        var plane = ScanCleanup.luma(rgba: pixels, width: w, height: h)
        if despeckle {
            let threshold = ScanCleanup.inkThreshold(plane)
            for i in ScanCleanup.speckPixels(plane, threshold: threshold, maxArea: ScanCleanup.speckArea(dpi: dpi)) {
                plane.pixels[i] = 255
                pixels[i * 4] = 255
                pixels[i * 4 + 1] = 255
                pixels[i * 4 + 2] = 255
            }
        }
        let blank = ScanCleanup.looksBlank(plane)
        guard let greyImage = makeImage(gray: plane) else { throw ToolFailure("Couldn't rebuild a cleaned page.") }
        switch look {
        case .bw:
            guard let bw = makeBilevelImage(plane, threshold: ScanCleanup.inkThreshold(plane)) else {
                throw ToolFailure("Couldn't rebuild a cleaned page.")
            }
            return Cleaned(image: bw, readable: greyImage, bilevel: true, turned: turned, blank: blank)
        case .grey:
            return Cleaned(image: greyImage, readable: greyImage, bilevel: false, turned: turned, blank: blank)
        case .colour, .original:
            if hasNoColour(pixels, width: w, height: h) {
                return Cleaned(image: greyImage, readable: greyImage, bilevel: false, turned: turned, blank: blank)
            }
            guard let colour = makeImage(rgba: pixels, width: w, height: h) else { throw ToolFailure("Couldn't rebuild a cleaned page.") }
            return Cleaned(image: colour, readable: colour, bilevel: false, turned: turned, blank: blank)
        }
    }

    /// Recognised text for an invisible text layer; empty when nothing was found or reading failed.
    static func recognize(_ cleaned: Cleaned, languages: [String]) -> [VisionText.Line] {
        (try? VisionText.recognize(cleaned.readable, languages: languages)) ?? []
    }

    /// Draws a cleaned page to fill `rect`: JPEG for colour and grey, 1 bit for black and white,
    /// and the recognised text invisibly on top so it can be searched and copied.
    static func draw(_ cleaned: Cleaned, in ctx: CGContext, rect: CGRect, quality: Double, lines: [VisionText.Line]) {
        let picture = cleaned.bilevel ? cleaned.image : (PDFImageHelpers.jpegBackedImage(cleaned.image, quality: quality) ?? cleaned.image)
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.draw(picture, in: rect)
        ctx.restoreGState()
        guard !lines.isEmpty else { return }
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        MakeSearchableTool.drawInvisibleText(lines, in: ctx, pageSize: rect.size)
        ctx.restoreGState()
    }

    /// A one-page PDF of `size` points showing a cleaned page.
    static func pageDocument(_ cleaned: Cleaned, size: CGSize, quality: Double, lines: [VisionText.Line]) throws -> PDFDocument {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw ToolFailure("Couldn't create a PDF page.") }
        var box = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create a PDF page.") }
        ctx.beginPDFPage(nil)
        draw(cleaned, in: ctx, rect: box, quality: quality, lines: lines)
        ctx.endPDFPage()
        ctx.closePDF()
        guard let doc = PDFDocument(data: data as Data), doc.pageCount == 1 else { throw ToolFailure("Couldn't create a PDF page.") }
        return doc
    }

    // MARK: Scanned PDF pages

    /// The resolution of a page's scan: its widest image's pixels across the page. Nil when the
    /// page has no picture big enough to be a scan of the whole page.
    static func scanResolution(of page: PDFPage) -> Double? {
        guard let cg = page.pageRef, let resources = ExtractPDFImagesTool.resources(of: cg) else { return nil }
        var found: [ExtractPDFImagesTool.FoundImage] = []
        var seen = Set<OpaquePointer>(), forms = Set<OpaquePointer>()
        ExtractPDFImagesTool.collect(resources, page: 1, into: &found, seen: &seen, forms: &forms, depth: 0)
        let size = PDFSupport.displaySize(of: cg)
        let pageArea = Double(size.width * size.height) / (72 * 72)
        guard pageArea > 0 else { return nil }
        var best: Double?
        for image in found {
            guard let dict = CGPDFStreamGetDictionary(image.stream) else { continue }
            let w = ExtractPDFImagesTool.int(dict, "Width"), h = ExtractPDFImagesTool.int(dict, "Height")
            // At least half the page's area at 100 DPI.
            guard Double(w * h) >= pageArea * 100 * 100 * 0.5 else { continue }
            let across = Double(max(w, h)) / (Double(max(size.width, size.height)) / 72)
            best = max(best ?? 0, across)
        }
        return best
    }

    /// Renders a page in grey at a low resolution and checks whether it's blank.
    static func isBlank(_ page: PDFPage) -> Bool {
        guard let image = try? PDFSupport.image(of: page, dpi: 60), let plane = try? gray(of: image) else { return false }
        return ScanCleanup.looksBlank(plane)
    }
}

/// Writes a PDF one page at a time with Core Graphics, each page its own size.
final class PDFPageWriter {
    let url: URL
    private let context: CGContext
    private(set) var pageCount = 0
    private var closed = false

    init(url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let info = [kCGPDFContextCreator as String: "FileCaddy"] as CFDictionary
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, info) else {
            throw ToolFailure("Couldn't create “\(url.lastPathComponent)”.", suggestion: "Check your disk has free space.")
        }
        self.url = url
        context = ctx
    }

    func addPage(width: CGFloat, height: CGFloat, draw: (CGContext) throws -> Void) rethrows {
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
        context.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
        defer { context.endPDFPage() }
        try draw(context)
        pageCount += 1
    }

    /// Closes the file and checks it opens again with every page.
    func finish() throws {
        guard !closed else { return }
        closed = true
        context.closePDF()
        guard pageCount > 0 else { throw ToolFailure("There were no pages to save.") }
        try PDFSupport.verify(url, expectedPages: pageCount)
    }

    deinit {
        if !closed { context.closePDF() }
    }
}

extension PDFSupport {
    /// Draws `page` as it shows on screen (crop box, turned), scaled uniformly so it fills `rect`.
    static func draw(_ page: PDFPage, into rect: CGRect, in ctx: CGContext) {
        guard let cg = page.pageRef else { return }
        let size = displaySize(of: cg)
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let transform = displayTransform(for: cg, scale: scale).concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
        draw(page, in: ctx, transform: transform)
    }

    /// A rectangle from FitCore's `PageRect`.
    static func cgRect(_ r: PageRect) -> CGRect {
        CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }
}
