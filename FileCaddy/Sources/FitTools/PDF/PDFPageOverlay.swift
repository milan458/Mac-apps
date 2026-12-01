import CoreGraphics
import CoreText
import Foundation
import FitCore
import PDFKit

/// Shared by the tools that rebuild pages with something drawn on top (Add Page Numbers,
/// Fill & Flatten Forms): redraw a page in display space, put its web links back, and draw
/// short labels as real (selectable) vector text.
enum PDFPageOverlay {
    /// An annotation's subtype without the leading slash ("Link", "Widget", "Popup").
    static func subtype(_ annotation: PDFAnnotation) -> String {
        (annotation.type ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// The web address a link annotation opens, if it opens one.
    static func webURL(of annotation: PDFAnnotation) -> URL? {
        if let url = annotation.url { return url }
        return (annotation.action as? PDFActionURL)?.url
    }

    /// Redraws page `index` of `doc` (content and annotation appearances, see PDFSupport.redraw)
    /// with `overlay` on top, replaces it in place, and re-adds its web links.
    /// Returns how many links to other places in the document couldn't be kept.
    /// The replacement documents go in `keepAlive`; keep it until the document has been written.
    @discardableResult
    static func rebuild(_ index: Int, in doc: PDFDocument, keepAlive: inout [PDFDocument],
                        overlay: (CGContext, CGSize) throws -> Void = { _, _ in }) throws -> Int {
        guard let page = doc.page(at: index), let cg = page.pageRef else {
            throw ToolFailure("Couldn't read page \(index + 1) of this PDF.")
        }
        let transform = PDFSupport.displayTransform(for: cg)
        var links: [(CGRect, URL)] = []
        var dropped = 0
        for annotation in page.annotations where subtype(annotation) == "Link" {
            if let url = webURL(of: annotation) {
                links.append((annotation.bounds.applying(transform), url))
            } else {
                dropped += 1
            }
        }
        let rebuilt = try PDFSupport.redraw(page, overlay: overlay)
        keepAlive.append(rebuilt)
        PDFSupport.replacePage(at: index, in: doc, with: rebuilt)
        if let newPage = doc.page(at: index) {
            for (rect, url) in links where rect.width > 0 && rect.height > 0 {
                let link = PDFAnnotation(bounds: rect, forType: .link, withProperties: nil)
                link.url = url
                newPage.addAnnotation(link)
            }
        }
        return dropped
    }

    // MARK: Text

    static func line(_ text: String, fontSize: CGFloat, color: CGColor = CGColor(gray: 0, alpha: 1)) -> CTLine {
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
    }

    /// Width, ascent and descent of a line of text, in points.
    static func metrics(_ line: CTLine) -> (width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        return (width, ascent, descent)
    }

    /// Draws `line` with its baseline starting at `origin` (display space, origin bottom-left).
    static func draw(_ line: CTLine, at origin: CGPoint, in ctx: CGContext) {
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
