import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Opening, writing and rendering PDFs. Rendering works in "display space": the page as a
/// viewer shows it (crop box, /Rotate applied, origin bottom-left, 1 unit = 1 pt).
public enum PDFSupport {
    /// Opens a PDF, unlocking it with `password` if given. Fails clearly when it's locked.
    public static func open(_ url: URL, password: String? = nil) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else {
            throw ToolFailure("Couldn't open “\(url.lastPathComponent)” as a PDF.", suggestion: "Check it opens in Preview; it may be damaged.")
        }
        if doc.isLocked {
            guard let password, !password.isEmpty else {
                throw ToolFailure("“\(url.lastPathComponent)” is password-protected.", suggestion: "Enter its password in this tool's options, or remove it once with Add / Remove Password.")
            }
            guard doc.unlock(withPassword: password) else {
                throw ToolFailure("That password didn't unlock “\(url.lastPathComponent)”.")
            }
        }
        guard doc.pageCount > 0 else { throw ToolFailure("“\(url.lastPathComponent)” has no pages.") }
        return doc
    }

    /// Writes and then re-opens the result to check it's a valid PDF before calling it done.
    public static func write(_ doc: PDFDocument, to url: URL, options: [PDFDocumentWriteOption: Any] = [:],
                             expectedPages: Int? = nil) throws {
        let ok = options.isEmpty ? doc.write(to: url) : doc.write(to: url, withOptions: options)
        guard ok else { throw ToolFailure("Couldn't write the PDF “\(url.lastPathComponent)”.") }
        try verify(url, expectedPages: expectedPages ?? doc.pageCount, password: options[.userPasswordOption] as? String)
    }

    /// Checks a written PDF opens and has the expected number of pages.
    public static func verify(_ url: URL, expectedPages: Int, password: String? = nil) throws {
        guard let check = PDFDocument(url: url) else {
            throw ToolFailure("The PDF written for “\(url.lastPathComponent)” didn't open again, so it wasn't saved.")
        }
        if check.isLocked, let password { _ = check.unlock(withPassword: password) }
        guard check.isLocked || check.pageCount == expectedPages else {
            throw ToolFailure("The result has \(check.pageCount) pages instead of \(expectedPages), so it wasn't saved.")
        }
    }

    /// Copy of a page that can be inserted into another document.
    public static func copy(_ page: PDFPage) -> PDFPage {
        (page.copy() as? PDFPage) ?? page
    }

    // MARK: Geometry

    /// Normalised /Rotate (0, 90, 180, 270).
    public static func rotation(of page: CGPDFPage) -> Int {
        ((Int(page.rotationAngle) % 360) + 360) % 360
    }

    /// The page's size as displayed (crop box with rotation applied), in points.
    public static func displaySize(of page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        return rotation(of: page) % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }

    /// Maps page space (PDF user space) to display space scaled by `scale`.
    public static func displayTransform(for page: CGPDFPage, scale: CGFloat = 1) -> CGAffineTransform {
        let box = page.getBoxRect(.cropBox)
        let size = displaySize(of: page)
        let w = size.width, h = size.height
        var t = CGAffineTransform(scaleX: scale, y: scale)
        switch rotation(of: page) {
        case 90: t = t.translatedBy(x: 0, y: h).rotated(by: -.pi / 2)
        case 180: t = t.translatedBy(x: w, y: h).rotated(by: .pi)
        case 270: t = t.translatedBy(x: w, y: 0).rotated(by: .pi / 2)
        default: break
        }
        return t.translatedBy(x: -box.minX, y: -box.minY)
    }

    // MARK: Rendering

    /// Renders a page to an opaque bitmap at `dpi` (72 = 1 px per point). Annotations are drawn too.
    public static func image(of page: PDFPage, dpi: CGFloat, background: CGColor = CGColor(gray: 1, alpha: 1)) throws -> CGImage {
        guard let cg = page.pageRef else { throw ToolFailure("Couldn't read a page of this PDF.") }
        let scale = dpi / 72
        let size = displaySize(of: cg)
        let pw = max(1, Int((size.width * scale).rounded())), ph = max(1, Int((size.height * scale).rounded()))
        guard pw * ph <= 400_000_000 else {
            throw ToolFailure("This page is too large to render at \(Int(dpi)) DPI.", suggestion: "Choose a lower DPI.")
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ToolFailure("Not enough memory to render this page.", suggestion: "Choose a lower DPI.")
        }
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.interpolationQuality = .high
        draw(page, in: ctx, transform: displayTransform(for: cg, scale: scale))
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't render a page of this PDF.") }
        return image
    }

    /// Draws page content and its annotations' appearances using `transform` (page → context space).
    public static func draw(_ page: PDFPage, in ctx: CGContext, transform: CGAffineTransform, includeAnnotations: Bool = true) {
        guard let cg = page.pageRef else { return }
        ctx.saveGState()
        ctx.concatenate(transform)
        let box = cg.getBoxRect(.cropBox)
        ctx.clip(to: box)
        ctx.drawPDFPage(cg)
        if includeAnnotations {
            for annotation in page.annotations where annotation.shouldDisplay {
                annotation.draw(with: .cropBox, in: ctx)
            }
        }
        ctx.restoreGState()
    }

    /// Re-draws a page into a new one-page PDF in display space (rotation baked in, /Rotate 0),
    /// then lets `overlay` draw on top in display coordinates (points, origin bottom-left).
    /// Used by Sign PDF and Make PDF Searchable. Links on that page are not kept.
    /// Keep the returned document alive until its page has been inserted elsewhere.
    public static func redraw(_ page: PDFPage, overlay: (CGContext, CGSize) throws -> Void) throws -> PDFDocument {
        guard let cg = page.pageRef else { throw ToolFailure("Couldn't read a page of this PDF.") }
        let size = displaySize(of: cg)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw ToolFailure("Couldn't create a PDF page.") }
        var box = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create a PDF page.") }
        ctx.beginPDFPage(nil)
        draw(page, in: ctx, transform: displayTransform(for: cg))
        try overlay(ctx, size)
        ctx.endPDFPage()
        ctx.closePDF()
        guard let doc = PDFDocument(data: data as Data), doc.pageCount == 1 else {
            throw ToolFailure("Couldn't rebuild a page of this PDF.")
        }
        return doc
    }

    /// Replaces page `index` of `doc` with the single page of `replacement`.
    public static func replacePage(at index: Int, in doc: PDFDocument, with replacement: PDFDocument) {
        guard let page = replacement.page(at: 0) else { return }
        doc.removePage(at: index)
        doc.insert(copy(page), at: index)
    }

    /// Whether the page already has real (selectable) text.
    public static func hasText(_ page: PDFPage) -> Bool {
        let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.count >= 3
    }
}
