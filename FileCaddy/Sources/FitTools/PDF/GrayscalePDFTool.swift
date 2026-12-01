import CoreGraphics
import Foundation
import FitCore
import PDFKit
import Quartz

/// Grayscale PDF: turns colour into shades of gray, for cheaper printing and often a smaller file.
/// "auto" keeps pages as vectors (text stays sharp and selectable) using macOS's Gray Tone
/// Quartz filter, then checks the result really is gray; if it isn't, it falls back to rendering
/// the pages as grayscale images. "images" always renders (handy for scans).
public struct GrayscalePDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (keep text sharp when possible) or "images" (render every page as a gray image).
        public var method: String = "auto"
        /// Resolution for rendered pages.
        public var dpi: Int = 200
        /// JPEG quality for rendered pages.
        public var quality: Double = 0.8
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<GrayscalePDFTool.Options>] {
            var print = Options(); print.method = "images"; print.dpi = 300; print.quality = 0.85
            var small = Options(); small.method = "images"; small.dpi = 150; small.quality = 0.6
            return [
                ToolPreset("Keep text sharp", detail: "Text stays selectable", Options()),
                ToolPreset("Scans, for print", detail: "Pages as 300 DPI images", print),
                ToolPreset("Scans, smallest", detail: "Pages as 150 DPI images", small),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "grayscale-pdf",
        name: "Grayscale PDF",
        summary: "Turn a colour PDF black and white, to print cheaper and often save space.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["black and white", "grayscale", "greyscale", "monochrome", "b&w", "remove colour", "remove color"],
        pickerRank: 45,
        maxParallel: 2
    )

    public init() {}

    static let grayToneFilter = URL(fileURLWithPath: "/System/Library/Filters/Gray Tone.qfilter")

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let method = opts.method.lowercased()
        guard method == "auto" || method == "images" else {
            throw ToolFailure("“\(opts.method)” isn't a method.", suggestion: "Use auto or images.")
        }
        guard (72...600).contains(opts.dpi) else {
            throw ToolFailure("\(opts.dpi) DPI is out of range.", suggestion: "Use 150 to 300.")
        }
        let password = opts.password.isEmpty ? nil : opts.password
        let doc = try PDFSupport.open(job.input, password: password)
        let count = doc.pageCount

        if try Self.isGray(doc) {
            throw ToolSkip("Already black and white: no page has any colour.")
        }
        job.progress(0.1)

        let out = job.output(for: job.input, suffix: "-grayscale", ext: "pdf")
        if method == "auto" {
            if try Self.writeWithGrayFilter(doc, to: out, expectedPages: count) {
                job.progress(0.9)
                return ToolProduct(file: out, notes: ["Text and drawings stay sharp and selectable."],
                                   detail: "Vector, converted with the Gray Tone filter")
            }
            try? FileManager.default.removeItem(at: out)
        }

        // Render every page as a grayscale JPEG.
        let dpi = CGFloat(opts.dpi)
        var keepAlive: [PDFDocument] = []
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = doc.page(at: index), let cg = page.pageRef else { continue }
            let image = try Self.grayImage(of: page, dpi: dpi)
            guard let jpeg = PDFImageHelpers.jpegBackedImage(image, quality: opts.quality) else {
                throw ToolFailure("Couldn't encode page \(index + 1) as an image.")
            }
            let size = PDFSupport.displaySize(of: cg)
            let pageDoc = try PDFImageHelpers.imagePageDocument(jpeg, pageSize: size, imageRect: CGRect(origin: .zero, size: size))
            keepAlive.append(pageDoc)
            PDFSupport.replacePage(at: index, in: doc, with: pageDoc)
            job.progress(0.1 + Double(index + 1) / Double(count) * 0.8)
        }
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        var notes = ["Pages are now gray images at \(opts.dpi) DPI, so their text can't be selected or searched."]
        if method == "auto" { notes.insert("This PDF couldn't be converted while keeping its text, so its pages were rendered instead.", at: 0) }
        return ToolProduct(file: out, notes: notes, detail: "Rendered at \(opts.dpi) DPI")
    }

    /// Writes `doc` through macOS's Gray Tone Quartz filter and checks every page came out gray.
    /// Returns false (and leaves the decision to the caller) when the filter is missing or didn't work.
    static func writeWithGrayFilter(_ doc: PDFDocument, to url: URL, expectedPages: Int) throws -> Bool {
        guard FileManager.default.fileExists(atPath: grayToneFilter.path),
              let filter = QuartzFilter(url: grayToneFilter) else { return false }
        let options: [PDFDocumentWriteOption: Any] = [PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter]
        guard doc.write(to: url, withOptions: options),
              let check = PDFDocument(url: url), !check.isLocked, check.pageCount == expectedPages else { return false }
        return try isGray(check)
    }

    /// Renders each page small and looks for coloured pixels.
    static func isGray(_ doc: PDFDocument) throws -> Bool {
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index) else { continue }
            let image = try PDFSupport.image(of: page, dpi: 36)
            if !isGray(image) { return false }
        }
        return true
    }

    /// True when (almost) every pixel has equal red, green and blue.
    static func isGray(_ image: CGImage) -> Bool {
        let w = image.width, h = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var coloured = 0
        for i in 0..<(w * h) {
            let r = Int(p[i * 4]), g = Int(p[i * 4 + 1]), b = Int(p[i * 4 + 2])
            if max(abs(r - g), abs(g - b), abs(r - b)) > 14 { coloured += 1 }
        }
        return coloured <= max(2, w * h / 2000)
    }

    /// The page rendered at `dpi` into an 8-bit gray bitmap.
    static func grayImage(of page: PDFPage, dpi: CGFloat) throws -> CGImage {
        guard let cg = page.pageRef else { throw ToolFailure("Couldn't read a page of this PDF.") }
        let scale = dpi / 72
        let size = PDFSupport.displaySize(of: cg)
        let w = max(1, Int((size.width * scale).rounded())), h = max(1, Int((size.height * scale).rounded()))
        guard w * h <= 400_000_000,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw ToolFailure("Not enough memory to render this page.", suggestion: "Choose a lower DPI.")
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        PDFSupport.draw(page, in: ctx, transform: PDFSupport.displayTransform(for: cg, scale: scale))
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't render a page of this PDF.") }
        return image
    }
}
