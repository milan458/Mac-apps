import CoreGraphics
import CoreText
import Foundation
import FitCore

/// Split Image: cuts a picture into a grid of tiles (an Instagram 3×3 grid, a 3-across carousel,
/// any rows × columns), or into pages to print it large across sheets of A4 or Letter with an
/// overlap for gluing (one PDF). The grid and page maths are `ImageTiling` in FitCore; pixels are
/// copied exactly, never resampled, for the tiles.
public struct SplitImageTool: FileTool {
    public struct Options: ToolOptions {
        /// "grid" for tiles, "poster" for printed pages.
        public var mode: String = "grid"
        public var rows: Int = 3
        public var columns: Int = 3
        /// "any" divides the picture as it is; "square" or "portrait" (4:5) crop it around the
        /// centre first so every tile has that shape.
        public var tileShape: String = "square"
        /// "reading" names tiles by row and column; "post" numbers them in the order to post them
        /// on Instagram (bottom right first).
        public var numbering: String = "post"
        /// "keep", "jpeg" or "png".
        public var format: String = "keep"
        public var quality: Double = 0.95
        /// Poster: "a4" or "letter".
        public var paper: String = "a4"
        /// Poster: how many pages wide.
        public var pagesAcross: Int = 3
        /// Poster: millimetres each page repeats of the next, for gluing.
        public var overlap: Int = 10
        /// Poster: blank edge on each page (most printers can't print to the edge).
        public var margin: Int = 8

        public init() {}

        public static var presets: [ToolPreset<SplitImageTool.Options>] {
            var carousel = Options(); carousel.rows = 1; carousel.columns = 3; carousel.numbering = "reading"
            var two = Options(); two.rows = 2; two.columns = 2; two.tileShape = "any"; two.numbering = "reading"
            var a4 = Options(); a4.mode = "poster"
            var letter = Options(); letter.mode = "poster"; letter.paper = "letter"
            return [
                ToolPreset("Instagram grid 3×3", detail: "Square tiles, numbered in posting order", Options()),
                ToolPreset("Carousel 3 across", detail: "A panorama in 3 square slides", carousel),
                ToolPreset("2×2 tiles", detail: "Four equal parts", two),
                ToolPreset("Poster on A4", detail: "3 pages wide, 10 mm overlap", a4),
                ToolPreset("Poster on Letter", detail: "3 pages wide, 10 mm overlap", letter),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "split-image",
        name: "Split Image",
        summary: "Cut a picture into tiles for an Instagram grid or carousel, or into pages to print it large.",
        categories: [.images],
        accepts: [.image],
        keywords: ["split image", "image splitter", "instagram grid", "grid", "tiles", "carousel", "panorama", "poster",
                   "print large", "rasterbator", "cut", "slice", "crop into pieces"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        switch o.mode.lowercased() {
        case "grid": return try grid(job)
        case "poster": return try poster(job)
        default: throw ToolFailure("“\(o.mode)” isn't a way to split.", suggestion: "Use grid or poster.")
        }
    }

    // MARK: Grid

    private func grid(_ job: ToolJob<Options>) throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard (1...20).contains(o.rows), (1...20).contains(o.columns) else {
            throw ToolFailure("Rows and columns must each be between 1 and 20.")
        }
        guard o.rows * o.columns > 1 else { throw ToolFailure("Choose more than one tile.", suggestion: "For example 3 rows and 3 columns.") }
        let shape = o.tileShape.lowercased()
        guard ["any", "square", "portrait"].contains(shape) else {
            throw ToolFailure("“\(o.tileShape)” isn't a tile shape.", suggestion: "Use any, square or portrait.")
        }
        let numbering = o.numbering.lowercased()
        guard ["reading", "post"].contains(numbering) else {
            throw ToolFailure("“\(o.numbering)” isn't a way to number tiles.", suggestion: "Use reading or post.")
        }
        let loaded = try ImageIOSupport.load(input)
        let format = try outputFormat(o, input: input, hasAlpha: loaded.hasAlpha)
        let area = ImageTiling.crop(width: loaded.width, height: loaded.height, rows: o.rows, columns: o.columns,
                                    aspect: ImageTiling.tileAspect(shape))
        let tiles = ImageTiling.grid(area, rows: o.rows, columns: o.columns)
        guard let smallest = tiles.map({ min($0.rect.width, $0.rect.height) }).min(), smallest >= 8 else {
            throw ToolFailure("The picture is too small to cut into \(o.rows * o.columns) tiles.", suggestion: "Use fewer rows and columns.")
        }
        let metadata = ImageIOSupport.metadata(from: loaded.properties, policy: .keep)
        let ext = ImageToolSupport.fileExtension(for: format, input: input)
        var files: [ProducedFile] = []
        let digits = String(tiles.count).count
        for (i, tile) in tiles.enumerated() {
            try Task.checkCancellation()
            let r = tile.rect
            guard let piece = loaded.image.cropping(to: CGRect(x: r.x, y: r.y, width: r.width, height: r.height)) else {
                throw ToolFailure("Couldn't cut tile \(i + 1) out of the picture.")
            }
            let suffix: String
            if numbering == "post" {
                let n = String(tile.postOrder)
                suffix = "-post-" + String(repeating: "0", count: digits - n.count) + n
            } else {
                suffix = "-r\(tile.row)-c\(tile.column)"
            }
            let url = job.output(for: input, suffix: suffix, ext: ext)
            try ImageIOSupport.write(piece, to: url, format: format, quality: format.isLossy ? o.quality : nil, metadata: metadata)
            files.append(ProducedFile(url: url))
            job.progress(Double(i + 1) / Double(tiles.count))
        }
        if numbering == "post" { files.sort { $0.preferredName < $1.preferredName } }
        var notes = ["\(tiles.count) tiles of about \(tiles[0].rect.width)×\(tiles[0].rect.height) px."]
        if area.width != loaded.width || area.height != loaded.height {
            notes.append("Cropped to \(area.width)×\(area.height) around the centre so every tile is \(shape == "square" ? "square" : "4:5").")
        }
        if numbering == "post" { notes.append("Post them in number order, starting with post-1 (the bottom-right tile), so the grid lines up on your profile.") }
        return ToolProduct(files: files, notes: notes, detail: "\(o.rows) × \(o.columns) · \(format.title)")
    }

    private func outputFormat(_ o: Options, input: URL, hasAlpha: Bool) throws -> ImageFormat {
        switch o.format.lowercased() {
        case "keep", "": return ImageToolSupport.keepFormat(for: input, hasAlpha: hasAlpha)
        case "jpeg", "jpg": return .jpeg
        case "png": return .png
        default: throw ToolFailure("“\(o.format)” isn't a format Split Image saves.", suggestion: "Use keep, jpeg or png.")
        }
    }

    // MARK: Poster

    private func poster(_ job: ToolJob<Options>) throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard let paper = PaperSize.named(o.paper), ["a4", "letter", "a3"].contains(paper.id) else {
            throw ToolFailure("“\(o.paper)” isn't a paper size.", suggestion: "Use a4 or letter.")
        }
        guard (1...10).contains(o.pagesAcross) else { throw ToolFailure("Pages across must be between 1 and 10.") }
        guard (0...50).contains(o.overlap), (0...30).contains(o.margin) else {
            throw ToolFailure("The overlap must be 0 to 50 mm and the margin 0 to 30 mm.")
        }
        let loaded = try ImageIOSupport.load(input)
        let plan = ImageTiling.poster(imageWidth: loaded.width, imageHeight: loaded.height, paperWidth: paper.width,
                                      paperHeight: paper.height, across: o.pagesAcross, marginMM: Double(o.margin),
                                      overlapMM: Double(o.overlap))
        guard plan.pages.count <= 100 else {
            throw ToolFailure("That poster would need \(plan.pages.count) pages.", suggestion: "Use fewer pages across.")
        }
        let out = job.output(for: input, suffix: "-poster", ext: "pdf")
        var box = CGRect(x: 0, y: 0, width: plan.pageWidth, height: plan.pageHeight)
        guard let ctx = CGContext(out as CFURL, mediaBox: &box, [kCGPDFContextCreator: "FileCaddy"] as CFDictionary) else {
            throw ToolFailure("Couldn't create the PDF.", suggestion: "Check your disk has free space.")
        }
        let image = loaded.image
        let ph = plan.pageHeight
        let overlapPt = Double(o.overlap) * 72 / 25.4
        for (i, page) in plan.pages.enumerated() {
            try Task.checkCancellation()
            ctx.beginPDFPage(nil)
            // The page's part of the picture, rounded out to whole pixels and kept inside it.
            let s = page.source
            let x0 = max(0, Int(s.x.rounded(.down))), y0 = max(0, Int(s.y.rounded(.down)))
            let x1 = min(image.width, Int((s.x + s.width).rounded(.up))), y1 = min(image.height, Int((s.y + s.height).rounded(.up)))
            let scale = page.destination.width / s.width
            if x1 > x0, y1 > y0, let piece = image.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) {
                let dx = page.destination.x + (Double(x0) - s.x) * scale
                let dyTop = page.destination.y + (Double(y0) - s.y) * scale
                let w = Double(x1 - x0) * scale, h = Double(y1 - y0) * scale
                ctx.saveGState()
                ctx.clip(to: CGRect(x: page.destination.x, y: ph - page.destination.y - page.destination.height,
                                    width: page.destination.width, height: page.destination.height))
                ctx.interpolationQuality = .high
                ctx.draw(piece, in: CGRect(x: dx, y: ph - dyTop - h, width: w, height: h))
                ctx.restoreGState()
            }
            // Dotted lines where the next page's picture starts: trim one sheet there and lay it over the other.
            ctx.saveGState()
            ctx.setStrokeColor(CGColor(gray: 0.45, alpha: 1))
            ctx.setLineWidth(0.5)
            ctx.setLineDash(phase: 0, lengths: [3, 3])
            let d = page.destination
            if page.column < plan.across, overlapPt > 0 {
                let x = d.x + d.width - overlapPt
                ctx.strokeLineSegments(between: [CGPoint(x: x, y: ph - d.y), CGPoint(x: x, y: ph - d.y - d.height)])
            }
            if page.row < plan.down, overlapPt > 0 {
                let y = ph - (d.y + d.height - overlapPt)
                ctx.strokeLineSegments(between: [CGPoint(x: d.x, y: y), CGPoint(x: d.x + d.width, y: y)])
            }
            ctx.restoreGState()
            Self.label("\(page.label)  ·  page \(i + 1) of \(plan.pages.count)  ·  \(plan.across) across, \(plan.down) down",
                       in: ctx, at: CGPoint(x: max(d.x, 12), y: max(4, (ph - d.y - d.height) / 2 - 3)))
            ctx.endPDFPage()
            job.progress(Double(i + 1) / Double(plan.pages.count))
        }
        ctx.closePDF()
        try PDFSupport.verify(out, expectedPages: plan.pages.count)
        let size = "\(Int(plan.widthMM.rounded())) × \(Int(plan.heightMM.rounded())) mm"
        return ToolProduct(file: out, notes: [
            "\(plan.pages.count) pages (\(plan.across) across, \(plan.down) down) make a poster of \(size).",
            "Print at 100% (actual size), trim along the dotted lines, and glue each sheet over the next.",
        ], detail: "Poster · \(paper.name)")
    }

    static func label(_ text: String, in ctx: CGContext, at point: CGPoint) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 7, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.4, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }
}
