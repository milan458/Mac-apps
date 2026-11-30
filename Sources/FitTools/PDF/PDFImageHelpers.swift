import CoreGraphics
import Foundation
import FitCore
import ImageIO
import PDFKit

/// Small helpers shared by the PDF tools: JPEG-backed images (so Core Graphics embeds them
/// as DCT streams instead of large Flate ones) and one-page image PDFs.
enum PDFImageHelpers {
    /// Encodes to JPEG in memory. Transparent images are flattened onto white first.
    static func jpegData(_ image: CGImage, quality: Double) -> Data? {
        var img = image
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: break
        default: img = ImageIOSupport.flatten(image, onto: CGColor(red: 1, green: 1, blue: 1, alpha: 1)) ?? image
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: min(max(quality, 0.05), 1)]
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// A CGImage whose backing data is JPEG; drawing it into a PDF context embeds the JPEG bytes.
    static func jpegBackedImage(_ image: CGImage, quality: Double) -> CGImage? {
        guard let data = jpegData(image, quality: quality),
              let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A one-page PDF of `pageSize` points with `image` drawn in `imageRect` on white.
    static func imagePageDocument(_ image: CGImage, pageSize: CGSize, imageRect: CGRect) throws -> PDFDocument {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw ToolFailure("Couldn't create a PDF page.") }
        var box = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create a PDF page.") }
        ctx.beginPDFPage(nil)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: imageRect)
        ctx.endPDFPage()
        ctx.closePDF()
        guard let doc = PDFDocument(data: data as Data), doc.pageCount == 1 else {
            throw ToolFailure("Couldn't create a PDF page from an image.")
        }
        return doc
    }

    /// Page sizes in points.
    static let a4 = CGSize(width: 595.28, height: 841.89)
    static let letter = CGSize(width: 612, height: 792)

    /// Page size for an image: "a4", "letter" (turned landscape for landscape images) or "fit"
    /// (the image's own size at its DPI, scaled down to at most twice A4).
    static func pageSize(_ name: String, imageWidth: Int, imageHeight: Int, dpi: Double = 72) -> CGSize {
        let landscape = imageWidth > imageHeight
        switch name.lowercased() {
        case "a4": return landscape ? CGSize(width: a4.height, height: a4.width) : a4
        case "letter": return landscape ? CGSize(width: letter.height, height: letter.width) : letter
        default:
            let d = dpi > 0 ? dpi : 72
            var w = Double(imageWidth) * 72 / d, h = Double(imageHeight) * 72 / d
            let maxSide = 1684.0
            let scale = min(1, maxSide / max(w, h, 1))
            w *= scale; h *= scale
            return CGSize(width: max(1, w), height: max(1, h))
        }
    }

    /// Aspect-fit `imageSize` inside `page` minus `margin`, centred.
    static func fitRect(imageWidth: Int, imageHeight: Int, in page: CGSize, margin: Double) -> CGRect {
        let m = max(0, min(margin, Double(min(page.width, page.height)) / 2 - 1))
        let avail = CGRect(x: m, y: m, width: page.width - 2 * m, height: page.height - 2 * m)
        let scale = min(avail.width / CGFloat(imageWidth), avail.height / CGFloat(imageHeight))
        let w = CGFloat(imageWidth) * scale, h = CGFloat(imageHeight) * scale
        return CGRect(x: avail.midX - w / 2, y: avail.midY - h / 2, width: w, height: h)
    }

    /// DPI recorded in an image file (72 when absent).
    static func dpi(of url: URL) -> Double {
        let props = ImageIOSupport.properties(url)
        return (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
    }
}
