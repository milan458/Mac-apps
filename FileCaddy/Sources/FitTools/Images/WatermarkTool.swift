import CoreGraphics
import CoreText
import Foundation
import FitCore
import PDFKit

/// Watermark: stamps text or a logo onto many images or PDFs at once, in a corner, the centre, or
/// tiled diagonally across the whole picture. Images keep their format, colour profile and
/// metadata; PDF pages keep their text and vector content.
public struct WatermarkTool: FileTool {
    public struct Options: ToolOptions {
        public enum Kind: String, Codable, Sendable, CaseIterable {
            case text, logo
        }

        public enum Position: String, Codable, Sendable, CaseIterable {
            case bottomRight, bottomLeft, topRight, topLeft, center
            /// Repeated diagonally across the whole image or page.
            case tiled
        }

        public var kind: Kind = .text
        public var text: String = ""
        /// Text height as a percentage of the image's shorter side.
        public var textSize: Int = 5
        /// "#RRGGBB", "white" or "black".
        public var color: String = "#FFFFFF"
        /// Path to the logo image (PNG with transparency works best).
        public var logoPath: String = ""
        /// Logo's longer side as a percentage of the image's shorter side.
        public var logoSize: Int = 20
        public var position: Position = .bottomRight
        /// 0…1.
        public var opacity: Double = 0.6
        /// Distance from the edges as a percentage of the shorter side.
        public var margin: Int = 3
        /// For JPG and HEIC, which have to be saved again.
        public var quality: Double = 0.92
        public var metadata: MetadataPolicy = .keep
        /// Only for password-protected PDFs.
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var credit = Options(); credit.text = "©"; credit.position = .bottomRight; credit.opacity = 0.7
            var draft = Options(); draft.text = "DRAFT"; draft.position = .tiled; draft.opacity = 0.15
            draft.color = "#FF0000"; draft.textSize = 8
            var confidential = Options(); confidential.text = "CONFIDENTIAL"; confidential.position = .center
            confidential.opacity = 0.25; confidential.color = "#000000"; confidential.textSize = 10
            var logo = Options(); logo.kind = .logo; logo.position = .bottomRight; logo.opacity = 0.8
            return [
                ToolPreset("Photo credit", detail: "Small text in the corner; add your name", credit),
                ToolPreset("Logo in the corner", detail: "Choose your logo file", logo),
                ToolPreset("Draft, tiled", detail: "Faint red DRAFT across the whole page", draft),
                ToolPreset("Confidential", detail: "Large grey text in the centre", confidential),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "watermark", name: "Watermark",
                       summary: "Add a text or logo watermark to many images or PDFs at once.",
                       categories: [.images, .pdf], accepts: [.image, .pdf],
                       keywords: ["watermark", "logo", "copyright", "stamp", "brand", "protect", "draft", "confidential", "overlay"],
                       pickerRank: 50)
    }

    /// What gets drawn: text (with its colour) or a logo image.
    enum Mark {
        case text(String, CGColor)
        case logo(CGImage)
    }

    static func mark(for o: Options) throws -> Mark {
        switch o.kind {
        case .text:
            let text = o.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw ToolFailure("No watermark text.", suggestion: "Type the text to stamp, e.g. © Your Name.")
            }
            let color = ImageToolSupport.color(from: o.color) ?? CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            return .text(text, color)
        case .logo:
            let path = (o.logoPath as NSString).expandingTildeInPath
            guard !path.isEmpty else {
                throw ToolFailure("No logo chosen.", suggestion: "Choose a logo image; a PNG with a transparent background looks best.")
            }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ToolFailure("Couldn't find the logo “\(url.lastPathComponent)”.", suggestion: "Choose the logo again.")
            }
            return .logo(try ImageIOSupport.load(url).image)
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let mark = try Self.mark(for: job.options)
        if FileKind.of(job.input) == .pdf { return try stampPDF(job, mark: mark) }
        return try stampImage(job, mark: mark)
    }

    // MARK: Images

    private func stampImage(_ job: ToolJob<Options>, mark: Mark) throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let loaded = try ImageIOSupport.load(input)
        job.progress(0.3)
        let w = loaded.width, h = loaded.height
        guard let ctx = ImageIOSupport.bitmapContext(width: w, height: h, like: loaded.image) else {
            throw ToolFailure("Not enough memory to watermark this image.")
        }
        ctx.draw(loaded.image, in: CGRect(x: 0, y: 0, width: w, height: h))
        Self.draw(mark, in: ctx, size: CGSize(width: w, height: h), options: o)
        guard let stamped = ctx.makeImage() else { throw ToolFailure("Couldn't watermark this image.") }
        job.progress(0.7)
        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-watermarked", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(stamped, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        return ToolProduct(file: out, detail: Self.detail(o))
    }

    // MARK: PDFs

    private func stampPDF(_ job: ToolJob<Options>, mark: Mark) throws -> ToolProduct {
        let o = job.options
        let doc = try PDFSupport.open(job.input, password: o.password.isEmpty ? nil : o.password)
        let count = doc.pageCount
        var keepAlive: [PDFDocument] = []
        for i in 0..<count {
            try Task.checkCancellation()
            guard let page = doc.page(at: i) else { continue }
            let rebuilt = try PDFSupport.redraw(page) { ctx, size in
                Self.draw(mark, in: ctx, size: size, options: o)
            }
            keepAlive.append(rebuilt)
            PDFSupport.replacePage(at: i, in: doc, with: rebuilt)
            job.progress(Double(i + 1) / Double(count) * 0.9)
        }
        let out = job.output(for: job.input, suffix: "-watermarked", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        return ToolProduct(file: out, notes: ["Watermarked \(count == 1 ? "1 page" : "\(count) pages"). Links inside the PDF aren't kept."],
                           detail: Self.detail(o))
    }

    static func detail(_ o: Options) -> String {
        let what = o.kind == .text ? "Text" : "Logo"
        let where_: String
        switch o.position {
        case .bottomRight: where_ = "bottom right"
        case .bottomLeft: where_ = "bottom left"
        case .topRight: where_ = "top right"
        case .topLeft: where_ = "top left"
        case .center: where_ = "centre"
        case .tiled: where_ = "tiled"
        }
        return "\(what) · \(where_) · \(ImageToolSupport.percent(min(max(o.opacity, 0), 1))) opacity"
    }

    // MARK: Drawing

    /// Draws the mark in Core Graphics space (origin bottom-left, y up) over a canvas of `size`
    /// (pixels for images, points for PDF pages).
    static func draw(_ mark: Mark, in ctx: CGContext, size: CGSize, options o: Options) {
        let short = min(size.width, size.height)
        let margin = short * CGFloat(min(max(o.margin, 0), 40)) / 100
        ctx.saveGState()
        ctx.setAlpha(CGFloat(min(max(o.opacity, 0), 1)))
        ctx.interpolationQuality = .high

        switch mark {
        case .text(let text, let color):
            let fontSize = max(4, short * CGFloat(min(max(o.textSize, 1), 100)) / 100)
            var line = textLine(text, size: fontSize, color: color)
            var bounds = lineBounds(line)
            // Shrink to fit across the image (with margins) in a corner or the centre.
            let room = size.width - 2 * margin
            if o.position != .tiled && bounds.width > room && room > 0 {
                line = textLine(text, size: fontSize * room / bounds.width, color: color)
                bounds = lineBounds(line)
            }
            let height = bounds.ascent + bounds.descent
            ctx.textMatrix = .identity
            if o.position == .tiled {
                tile(in: ctx, size: size, item: CGSize(width: bounds.width, height: height)) { origin in
                    ctx.textPosition = CGPoint(x: origin.x, y: origin.y + bounds.descent)
                    CTLineDraw(line, ctx)
                }
            } else {
                let origin = place(CGSize(width: bounds.width, height: height), in: size, margin: margin, at: o.position)
                ctx.textPosition = CGPoint(x: origin.x, y: origin.y + bounds.descent)
                CTLineDraw(line, ctx)
            }
        case .logo(let logo):
            let longest = short * CGFloat(min(max(o.logoSize, 1), 100)) / 100
            let lw = CGFloat(logo.width), lh = CGFloat(logo.height)
            let scale = longest / max(lw, lh, 1)
            let item = CGSize(width: max(1, lw * scale), height: max(1, lh * scale))
            if o.position == .tiled {
                tile(in: ctx, size: size, item: item) { origin in
                    ctx.draw(logo, in: CGRect(origin: origin, size: item))
                }
            } else {
                ctx.draw(logo, in: CGRect(origin: place(item, in: size, margin: margin, at: o.position), size: item))
            }
        }
        ctx.restoreGState()
    }

    static func textLine(_ text: String, size: CGFloat, color: CGColor) -> CTLine {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
    }

    static func lineBounds(_ line: CTLine) -> (width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        return (width, ascent, descent)
    }

    /// Bottom-left corner of an item of `item` size placed at `position`.
    static func place(_ item: CGSize, in size: CGSize, margin: CGFloat, at position: Options.Position) -> CGPoint {
        let left = margin, right = size.width - margin - item.width
        let bottom = margin, top = size.height - margin - item.height
        switch position {
        case .bottomRight: return CGPoint(x: right, y: bottom)
        case .bottomLeft: return CGPoint(x: left, y: bottom)
        case .topRight: return CGPoint(x: right, y: top)
        case .topLeft: return CGPoint(x: left, y: top)
        case .center, .tiled: return CGPoint(x: (size.width - item.width) / 2, y: (size.height - item.height) / 2)
        }
    }

    /// Calls `draw` with the bottom-left corner of each copy in a brick pattern turned 30°,
    /// covering the whole canvas.
    static func tile(in ctx: CGContext, size: CGSize, item: CGSize, draw: (CGPoint) -> Void) {
        let stepX = item.width + max(item.height * 2, item.width * 0.5)
        let stepY = item.height * 3
        guard stepX > 0, stepY > 0 else { return }
        let reach = (size.width * size.width + size.height * size.height).squareRoot() / 2 + max(stepX, stepY)
        ctx.saveGState()
        ctx.translateBy(x: size.width / 2, y: size.height / 2)
        ctx.rotate(by: .pi / 6)
        let rows = Int((reach / stepY).rounded(.up)), cols = Int((reach / stepX).rounded(.up))
        for row in -rows...rows {
            let shift = row % 2 == 0 ? 0 : stepX / 2
            for col in -cols...cols {
                draw(CGPoint(x: CGFloat(col) * stepX + shift - item.width / 2, y: CGFloat(row) * stepY - item.height / 2))
            }
        }
        ctx.restoreGState()
    }
}
