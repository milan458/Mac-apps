import CoreGraphics
import CoreText
import Foundation
import FitCore
import PDFKit

/// Edit PDF: type text on a page, add a picture, white out a mistake (and type the correction on
/// top), highlight, or draw a box, oval or line, at a chosen place on chosen pages. Saved as a new,
/// flattened PDF: each edited page is redrawn with Fill & Flatten Forms' engine (`PDFPageOverlay`)
/// and the additions burned in as vector drawing and real, selectable text, so they look the same
/// in every viewer and can't be moved or deleted. Positions work like Sign PDF and Redact Image's
/// area: fractions of the page from its top-left corner.
public struct EditPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "text", "image", "whiteout", "highlight", "rectangle", "ellipse" or "line".
        public var add: String = "text"
        /// Pages: "1", "1-3, 7", "last", "all".
        public var pages: String = "1"
        /// The area, as fractions of the page from its top-left corner. A line runs from the
        /// area's top-left to its bottom-right corner (height 0 for a level line).
        public var x: Double = 0.1
        public var y: Double = 0.1
        public var width: Double = 0.5
        public var height: Double = 0.05
        /// Text: what to write (several lines allowed), and how.
        public var text: String = ""
        public var fontSize: Int = 14
        /// "sans", "serif" or "mono".
        public var font: String = "sans"
        public var bold: Bool = false
        /// Text, outlines and lines.
        public var color: String = "#000000"
        /// Text: paint a box of `fillColor` under it first, to cover what was there.
        public var coverFirst: Bool = false
        /// White-out, highlight, filled shapes and the box under text.
        public var fillColor: String = "#FFFFFF"
        /// Rectangles and ovals: fill them with `fillColor`.
        public var filled: Bool = false
        public var lineWidth: Double = 2
        /// Image: the picture to add (PNG with transparency, JPG, HEIC…). Its height follows its shape.
        public var imagePath: String = ""
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var fix = Options(); fix.coverFirst = true; fix.height = 0.03
            var whiteout = Options(); whiteout.add = "whiteout"
            var image = Options(); image.add = "image"; image.width = 0.3
            var highlight = Options(); highlight.add = "highlight"; highlight.fillColor = "#FFE600"; highlight.height = 0.025
            var box = Options(); box.add = "rectangle"; box.color = "#D0021B"
            var line = Options(); line.add = "line"; line.height = 0
            return [
                ToolPreset("Add text", detail: "Type on the page", Options()),
                ToolPreset("Fix a mistake", detail: "White out the old words and type new ones on top", fix),
                ToolPreset("White out", detail: "Cover part of the page with white", whiteout),
                ToolPreset("Add a picture", detail: "A logo, stamp or photo", image),
                ToolPreset("Highlight", detail: "A yellow marker over part of the page", highlight),
                ToolPreset("Draw a box", detail: "A red box around something", box),
                ToolPreset("Draw a line", detail: "A level line, to underline or strike out", line),
            ]
        }
    }

    static let kinds = ["text", "image", "whiteout", "highlight", "rectangle", "ellipse", "line"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "edit-pdf",
        name: "Edit PDF",
        summary: "Add text or a picture to a PDF, white out a mistake, highlight, or draw a box or line, and save a new copy.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["edit pdf", "add text to pdf", "add image to pdf", "type on pdf", "white out", "whiteout", "correct pdf",
                   "annotate", "highlight", "draw", "text box", "stamp", "logo", "pdf editor"],
        pickerRank: 40
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let kind = o.add.lowercased()
        guard Self.kinds.contains(kind) else {
            throw ToolFailure("“\(o.add)” isn't something Edit PDF adds.", suggestion: "Use \(Self.kinds.joined(separator: ", ")).")
        }
        for (label, value) in [("left edge", o.x), ("top edge", o.y), ("width", o.width), ("height", o.height)] {
            guard value.isFinite, (0...1).contains(value) else {
                throw ToolFailure("The \(label) must be between 0 and 1 of the page.")
            }
        }
        guard o.width > 0 else { throw ToolFailure("The width must be more than 0.") }
        guard (1...400).contains(o.fontSize) else { throw ToolFailure("The text size must be between 1 and 400 points.") }
        guard o.lineWidth > 0, o.lineWidth <= 100 else { throw ToolFailure("The line width must be between 0 and 100 points.") }
        guard let color = ImageToolSupport.color(from: o.color) else {
            throw ToolFailure("“\(o.color)” isn't a colour.", suggestion: "Use a colour like #000000.")
        }
        guard let fill = ImageToolSupport.color(from: o.fillColor) else {
            throw ToolFailure("“\(o.fillColor)” isn't a colour.", suggestion: "Use a colour like #FFFFFF.")
        }
        let text = o.text.replacingOccurrences(of: "\r\n", with: "\n")
        if kind == "text" && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ToolFailure("There's no text to add.", suggestion: "Type the words in Text.")
        }
        if ["whiteout", "highlight"].contains(kind) || (kind != "line" && kind != "text" && kind != "image") {
            guard o.height > 0 else { throw ToolFailure("The height must be more than 0.") }
        }
        var picture: CGImage?
        if kind == "image" {
            let path = (o.imagePath as NSString).expandingTildeInPath
            guard !path.isEmpty else { throw ToolFailure("No picture chosen.", suggestion: "Choose the picture to add in Picture.") }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ToolFailure("Couldn't find the picture “\(url.lastPathComponent)”.", suggestion: "Choose it again.")
            }
            picture = try ImageIOSupport.load(url, maxPixelSize: 4_000).image
        }

        let doc = try PDFSupport.open(job.input, password: o.password.isEmpty ? nil : o.password)
        let count = doc.pageCount
        let targets = Array(Set(try PageSelection.pages(o.pages, pageCount: count))).sorted()

        var keepAlive: [PDFDocument] = []
        var droppedLinks = 0
        var flattenedFields = 0
        var overflow = false
        for (i, number) in targets.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: number - 1) else { continue }
            flattenedFields += page.annotations.filter {
                let type = PDFPageOverlay.subtype($0)
                return type != "Link" && type != "Popup"
            }.count
            // Open comment bubbles would be burned in too; only their icons and markup should be.
            for annotation in page.annotations where PDFPageOverlay.subtype(annotation) == "Popup" {
                page.removeAnnotation(annotation)
            }
            droppedLinks += try PDFPageOverlay.rebuild(number - 1, in: doc, keepAlive: &keepAlive) { ctx, size in
                let area = Self.area(o, page: size)
                switch kind {
                case "text":
                    if Self.drawText(text, options: o, color: color, cover: o.coverFirst ? fill : nil, in: area, page: size, ctx: ctx) {
                        overflow = true
                    }
                case "image":
                    if let picture { Self.drawImage(picture, in: area, page: size, ctx: ctx) }
                case "whiteout":
                    ctx.setFillColor(fill)
                    ctx.fill(area)
                case "highlight":
                    ctx.saveGState()
                    ctx.setBlendMode(.multiply)
                    ctx.setFillColor(fill.copy(alpha: 0.45) ?? fill)
                    ctx.fill(area)
                    ctx.restoreGState()
                case "line":
                    ctx.saveGState()
                    ctx.setStrokeColor(color)
                    ctx.setLineWidth(CGFloat(o.lineWidth))
                    ctx.setLineCap(.round)
                    ctx.move(to: CGPoint(x: area.minX, y: area.maxY))
                    ctx.addLine(to: CGPoint(x: area.maxX, y: area.minY))
                    ctx.strokePath()
                    ctx.restoreGState()
                default:
                    Self.drawShape(kind, in: area, options: o, color: color, fill: fill, ctx: ctx)
                }
            }
            job.progress(Double(i + 1) / Double(targets.count) * 0.9)
        }

        let out = job.output(for: job.input, suffix: "-edited", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        let what: String
        switch kind {
        case "text": what = o.coverFirst ? "Corrected text" : "Text"
        case "image": what = "The picture"
        case "whiteout": what = "White-out"
        case "highlight": what = "Highlighting"
        case "line": what = "A line"
        case "ellipse": what = "An oval"
        default: what = "A box"
        }
        let pagesText = targets.count == 1 ? "page \(targets[0])" : "\(targets.count) pages"
        var notes = ["\(what) added on \(pagesText) and flattened into the page. The original is unchanged."]
        if kind == "whiteout" || (kind == "text" && o.coverFirst) {
            notes.append("White-out hides what's under it, but that text can still be copied or found by search. To remove it for good, use Redact PDF.")
        }
        if overflow { notes.append("The text runs past the bottom of the page; choose a smaller size or move it up.") }
        if kind == "highlight" && o.fillColor.uppercased() == "#FFFFFF" {
            notes.append("A white highlight doesn't show; choose a colour in Fill colour.")
        }
        if flattenedFields > 0 {
            notes.append("Form fields and comments on the edited pages are now part of the page and can't be changed.")
        }
        if droppedLinks > 0 {
            notes.append("\(droppedLinks) link\(droppedLinks == 1 ? "" : "s") to other pages no longer work; web links still do.")
        }
        return ToolProduct(file: out, notes: notes, detail: "Flattened · \(count) page\(count == 1 ? "" : "s")")
    }

    /// The options' area on a page of `page` size, in display space (points, origin bottom-left),
    /// kept on the page.
    static func area(_ o: Options, page: CGSize) -> CGRect {
        let w = CGFloat(o.width) * page.width
        let h = CGFloat(o.height) * page.height
        let left = min(max(CGFloat(o.x) * page.width, 0), max(0, page.width - w))
        let top = min(max(CGFloat(o.y) * page.height, 0), max(0, page.height - h))
        return CGRect(x: left, y: page.height - top - h, width: w, height: h)
    }

    static func font(_ o: Options) -> CTFont {
        let name: String
        switch o.font.lowercased() {
        case "serif": name = o.bold ? "Times-Bold" : "Times-Roman"
        case "mono": name = o.bold ? "Courier-Bold" : "Courier"
        default: name = o.bold ? "Helvetica-Bold" : "Helvetica"
        }
        return CTFontCreateWithName(name as CFString, CGFloat(o.fontSize), nil)
    }

    /// Lays `text` out in the area's width from its top edge down (wrapping long lines), with an
    /// optional cover box under it. Returns true when it runs off the bottom of the page.
    @discardableResult
    static func drawText(_ text: String, options o: Options, color: CGColor, cover: CGColor?, in area: CGRect, page: CGSize,
                         ctx: CGContext) -> Bool {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(o),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let setter = CTFramesetterCreateWithAttributedString(string as CFAttributedString)
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil,
                                                                  CGSize(width: area.width, height: .greatestFiniteMagnitude), nil)
        let textHeight = ceil(fitted.height)
        let top = area.maxY
        if let cover {
            // Cover the area asked for, or the text's own height if that's taller.
            let coverHeight = max(area.height, textHeight + 2)
            ctx.setFillColor(cover)
            ctx.fill(CGRect(x: area.minX - 1, y: top - coverHeight, width: area.width + 2, height: coverHeight))
        }
        let frameRect = CGRect(x: area.minX, y: top - textHeight, width: area.width, height: textHeight)
        let path = CGPath(rect: frameRect, transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        ctx.saveGState()
        ctx.textMatrix = .identity
        CTFrameDraw(frame, ctx)
        ctx.restoreGState()
        return top - textHeight < 0
    }

    /// The picture at the area's width (or less, if it would run off the page), its shape kept,
    /// its top at the area's top.
    static func drawImage(_ image: CGImage, in area: CGRect, page: CGSize, ctx: CGContext) {
        let aspect = CGFloat(image.height) / CGFloat(max(image.width, 1))
        var w = area.width
        var h = w * aspect
        if h > area.maxY {
            h = area.maxY
            w = h / aspect
        }
        let rect = CGRect(x: area.minX, y: area.maxY - h, width: w, height: h)
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }

    static func drawShape(_ kind: String, in area: CGRect, options o: Options, color: CGColor, fill: CGColor, ctx: CGContext) {
        let inset = area.insetBy(dx: CGFloat(o.lineWidth) / 2, dy: CGFloat(o.lineWidth) / 2)
        let rect = inset.width > 0 && inset.height > 0 ? inset : area
        ctx.saveGState()
        ctx.setLineWidth(CGFloat(o.lineWidth))
        ctx.setStrokeColor(color)
        ctx.setFillColor(fill)
        if kind == "ellipse" { ctx.addEllipse(in: rect) } else { ctx.addRect(rect) }
        ctx.drawPath(using: o.filled ? .fillStroke : .stroke)
        ctx.restoreGState()
    }
}
