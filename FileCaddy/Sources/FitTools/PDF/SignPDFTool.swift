import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Sign PDF: stamps a signature image (transparent PNG) onto a page and flattens it into that page.
/// The UI provides drawn/typed/imported signatures as a PNG and the placement.
public struct SignPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// Path to the signature image (transparent PNG works best).
        public var signatureImagePath: String = ""
        /// Page(s) to sign: "last", "1", "all", "1, 3".
        public var page: String = "last"
        /// Placement, as fractions of the displayed page measured from its TOP-left corner:
        /// the signature's left edge, its top edge, and its width.
        public var x: Double = 0.58
        public var y: Double = 0.80
        public var width: Double = 0.30
        public var password: String = ""

        public init() {}
    }

    public let descriptor = ToolDescriptor(
        id: "sign-pdf",
        name: "Sign PDF",
        summary: "Place your signature on a PDF and save a signed copy.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["signature", "sign", "esign", "initials"],
        pickerRank: 40
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let path = (opts.signatureImagePath as NSString).expandingTildeInPath
        guard !path.isEmpty else {
            throw ToolFailure("No signature chosen.", suggestion: "Draw, type or import a signature first.")
        }
        let sigURL = URL(fileURLWithPath: path)
        guard FileManager.default.isReadableFile(atPath: sigURL.path) else {
            throw ToolFailure("Couldn't find the signature image “\(sigURL.lastPathComponent)”.", suggestion: "Choose the signature again.")
        }
        let signature = try ImageIOSupport.load(sigURL).image
        guard opts.width > 0 && opts.width <= 1 else {
            throw ToolFailure("The signature width must be between 0 and 1 of the page width.")
        }

        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let targets = Array(Set(try PageSelection.pages(opts.page, pageCount: count))).sorted()

        var keepAlive: [PDFDocument] = []
        for (i, number) in targets.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: number - 1) else { continue }
            let rebuilt = try PDFSupport.redraw(page) { ctx, size in
                let w = CGFloat(opts.width) * size.width
                let h = w * CGFloat(signature.height) / CGFloat(max(signature.width, 1))
                var left = CGFloat(opts.x) * size.width
                var top = CGFloat(opts.y) * size.height
                left = min(max(left, 0), max(0, size.width - w))
                top = min(max(top, 0), max(0, size.height - h))
                let rect = CGRect(x: left, y: size.height - top - h, width: w, height: h)
                ctx.saveGState()
                ctx.interpolationQuality = .high
                ctx.draw(signature, in: rect)
                ctx.restoreGState()
            }
            keepAlive.append(rebuilt)
            PDFSupport.replacePage(at: number - 1, in: doc, with: rebuilt)
            job.progress(Double(i + 1) / Double(targets.count) * 0.9)
        }

        let out = job.output(for: job.input, suffix: "-signed", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        let pagesText = targets.count == 1 ? "page \(targets[0])" : "\(targets.count) pages"
        return ToolProduct(file: out, notes: ["Signed \(pagesText). The original is unchanged."])
    }
}
