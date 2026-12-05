import CoreGraphics
import Foundation
import FitCore
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// PDF to PowerPoint: one slide per page, sized to the page's shape. Each page is drawn as the
/// slide's background picture, so it looks exactly like the PDF; with "Editable text" the text is
/// also placed in text boxes where it sat (PDFKit's lines with their size, weight, colour and
/// font), and covered on the picture underneath so it isn't there twice. Written by our own
/// `PPTXWriter` in FitCore; opens in PowerPoint, Keynote and Google Slides.
public struct PDFToPowerPointTool: FileTool {
    public struct Options: ToolOptions {
        /// Put the text in text boxes you can edit, over the page picture.
        public var editableText: Bool = false
        /// Picture resolution in DPI.
        public var resolution: Int = 200
        public var pages: String = "all"
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<PDFToPowerPointTool.Options>] {
            var editable = Options(); editable.editableText = true
            var small = Options(); small.resolution = 120
            return [
                ToolPreset("Pictures only", detail: "Looks identical to the PDF", Options()),
                ToolPreset("Editable text", detail: "Text in boxes you can change", editable),
                ToolPreset("Smaller file", detail: "Pictures at 120 DPI, for email", small),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "pdf-to-powerpoint",
        name: "PDF to PowerPoint",
        summary: "Turn a PDF into PowerPoint slides, one per page, with text you can edit if you like.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["pdf to ppt", "pdf to pptx", "pdf to powerpoint", "powerpoint", "pptx", "ppt", "slides", "keynote",
                   "presentation", "google slides", "deck"],
        pickerRank: 45,
        maxParallel: 2
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard (72...300).contains(o.resolution) else { throw ToolFailure("The resolution must be between 72 and 300 DPI.") }
        let doc = try PDFSupport.open(job.input, password: o.password.isEmpty ? nil : o.password)
        let targets = Array(Set(try PageSelection.pages(o.pages, pageCount: doc.pageCount))).sorted()
        guard let firstRef = doc.page(at: targets[0] - 1)?.pageRef else { throw ToolFailure("Couldn't read the first page of this PDF.") }

        // Every slide in a deck has one size: the first page's. Other shapes are fitted inside it.
        let base = PDFSupport.displaySize(of: firstRef)
        let slide = PPTXWriter.slideSize(width: Double(base.width), height: Double(base.height))
        var dpi = CGFloat(o.resolution)
        if max(base.width, base.height) * dpi / 72 > 6_000 { dpi = 6_000 * 72 / max(base.width, base.height) }
        let pxPerPt = dpi / 72
        let canvas = CGSize(width: (base.width * pxPerPt).rounded(), height: (base.height * pxPerPt).rounded())

        var slides: [PPTXWriter.Slide] = []
        var textPages = 0, noText = 0, rotated = 0, boxes = 0
        for (i, number) in targets.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: number - 1), let ref = page.pageRef else { continue }
            let size = PDFSupport.displaySize(of: ref)
            let fit = min(base.width / size.width, base.height / size.height)
            let offset = CGPoint(x: (base.width - size.width * fit) / 2, y: (base.height - size.height * fit) / 2)

            var lines: [PPTXWriter.Line] = []
            if o.editableText {
                if PDFSupport.rotation(of: ref) != 0 {
                    rotated += 1
                } else {
                    lines = PDFTextReader.lines(on: page)
                    if lines.isEmpty { noText += 1 } else { textPages += 1 }
                }
            }
            // Lines in base-page points.
            let placed = lines.map { l -> PPTXWriter.Line in
                var m = l
                m.x = l.x * Double(fit) + Double(offset.x)
                m.top = l.top * Double(fit) + Double(offset.y)
                m.width = l.width * Double(fit)
                m.height = l.height * Double(fit)
                m.runs = l.runs.map { var r = $0; r.size *= Double(fit); return r }
                return m
            }
            let picture = try Self.picture(of: page, dpi: dpi * fit, canvas: canvas, at: CGPoint(x: offset.x * pxPerPt, y: offset.y * pxPerPt),
                                           coverText: placed, pxPerPt: Double(pxPerPt))
            // Text boxes in slide points.
            var textBoxes = PPTXWriter.textBoxes(placed)
            if slide.scale != 1 {
                textBoxes = textBoxes.map { b in
                    var s = b
                    s.x *= slide.scale; s.y *= slide.scale; s.width *= slide.scale; s.height *= slide.scale
                    s.lineSpacing = b.lineSpacing.map { $0 * slide.scale }
                    s.lines = b.lines.map { $0.map { var r = $0; r.size *= slide.scale; return r } }
                    return s
                }
            }
            boxes += textBoxes.count
            slides.append(PPTXWriter.Slide(picture: picture, pictureType: "jpeg", textBoxes: textBoxes))
            job.progress(Double(i + 1) / Double(targets.count) * 0.9)
        }
        guard !slides.isEmpty else { throw ToolFailure("Couldn't read any pages of this PDF.") }

        let title = job.input.deletingPathExtension().lastPathComponent
        let data = try PPTXWriter.write(slides, width: slide.width, height: slide.height, title: title)
        let out = job.output(for: job.input, suffix: "", ext: "pptx")
        do { try data.write(to: out) } catch { throw ToolFailure("Couldn't save the PowerPoint file.", suggestion: "Check your disk has free space.") }
        // Read it back before calling it done.
        guard let check = try? PackageZipReader(url: out), check.entries.filter({ $0.name.hasPrefix("ppt/slides/slide") }).count == slides.count else {
            throw ToolFailure("The PowerPoint file didn't come out right, so it wasn't saved.")
        }
        job.progress(1)

        var notes = ["\(DocumentSupport.plural(slides.count, "slide")), \(Int(base.width.rounded())) × \(Int(base.height.rounded())) pt like the PDF's pages."]
        if o.editableText {
            notes.append("\(boxes) text box\(boxes == 1 ? "" : "es") you can edit, over a picture of each page with the text taken out.")
            if noText > 0 {
                notes.append("\(DocumentSupport.plural(noText, "page")) had no text to edit (scans or pictures); run Make PDF Searchable first to get their text.")
            }
            if rotated > 0 { notes.append("\(DocumentSupport.plural(rotated, "turned page")) kept as pictures only.") }
            notes.append("Fonts that aren't on this Mac are replaced, so check line lengths where text sits close to pictures.")
        }
        let mode = o.editableText ? "Editable text" : "Pictures only"
        return ToolProduct(file: out, notes: notes, detail: "\(mode) · \(Int(dpi)) DPI")
    }

    /// The page drawn into a slide-shaped canvas (white where the page doesn't fill it), with the
    /// text areas painted over in the colour around them when the text goes in text boxes. JPEG.
    static func picture(of page: PDFPage, dpi: CGFloat, canvas: CGSize, at origin: CGPoint,
                        coverText lines: [PPTXWriter.Line], pxPerPt: Double) throws -> Data {
        let rendered = try PDFSupport.image(of: page, dpi: dpi)
        let w = Int(canvas.width), h = Int(canvas.height)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else {
            throw ToolFailure("Not enough memory to draw the slides.", suggestion: "Choose a lower resolution.")
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        let rw = CGFloat(rendered.width), rh = CGFloat(rendered.height)
        ctx.draw(rendered, in: CGRect(x: origin.x, y: CGFloat(h) - origin.y - rh, width: rw, height: rh))

        if !lines.isEmpty {
            let pixels = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
            func color(at x: Int, _ yTop: Int) -> (Int, Int, Int)? {
                guard x >= 0, x < w, yTop >= 0, yTop < h else { return nil }
                let o = yTop * w * 4 + x * 4
                return (Int(pixels[o]), Int(pixels[o + 1]), Int(pixels[o + 2]))
            }
            // Sample every rectangle's surroundings before painting any, so boxes that touch don't
            // pick up each other's fill.
            var fills: [(CGRect, CGColor)] = []
            for line in lines {
                let x0 = Int((line.x * pxPerPt).rounded(.down)) - 2, x1 = Int(((line.x + line.width) * pxPerPt).rounded(.up)) + 2
                let y0 = Int((line.top * pxPerPt).rounded(.down)) - 2, y1 = Int((line.top + line.height) * pxPerPt) + 2
                var rs: [Int] = [], gs: [Int] = [], bs: [Int] = []
                let stepX = max(1, (x1 - x0) / 40)
                var x = x0
                while x <= x1 {
                    for y in [y0 - 1, y1 + 1] { if let c = color(at: x, y) { rs.append(c.0); gs.append(c.1); bs.append(c.2) } }
                    x += stepX
                }
                for y in stride(from: y0, through: y1, by: max(1, (y1 - y0) / 8)) {
                    for x in [x0 - 1, x1 + 1] { if let c = color(at: x, y) { rs.append(c.0); gs.append(c.1); bs.append(c.2) } }
                }
                guard !rs.isEmpty else { continue }
                func median(_ v: [Int]) -> CGFloat { CGFloat(v.sorted()[v.count / 2]) / 255 }
                let fill = CGColor(colorSpace: space, components: [median(rs), median(gs), median(bs), 1]) ?? CGColor(red: 1, green: 1, blue: 1, alpha: 1)
                fills.append((CGRect(x: x0, y: h - y1, width: x1 - x0, height: y1 - y0), fill))
            }
            for (rect, fill) in fills {
                ctx.setFillColor(fill)
                ctx.fill(rect)
            }
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw a slide.") }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ToolFailure("Couldn't encode a slide picture.")
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.88,
                                                 kCGImagePropertyDPIWidth: Double(dpi), kCGImagePropertyDPIHeight: Double(dpi)] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ToolFailure("Couldn't encode a slide picture.") }
        return out as Data
    }
}
