import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Crop PDF: sets each page's crop box, either by trimming white margins automatically (found by
/// rendering the page) or by fixed amounts per edge. Nothing is deleted: the content outside the
/// crop box is only hidden, so the pages stay sharp and the text stays selectable.
public struct CropPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" trims white space around the content; "margins" trims the amounts below.
        public var mode: String = "auto"
        /// Margins mode: "points" (72 = 1 inch) or "percent" of the page's width or height.
        public var unit: String = "points"
        public var top: Int = 36
        public var bottom: Int = 36
        public var left: Int = 36
        public var right: Int = 36
        /// Auto mode: white space to leave around the content, in points.
        public var padding: Int = 12
        /// Pages to crop ("all", "1-3, 7").
        public var pages: String = "all"
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<CropPDFTool.Options>] {
            var snug = Options(); snug.padding = 4
            var half = Options(); half.mode = "margins"; half.unit = "points"
            var tenth = Options(); tenth.mode = "margins"; tenth.unit = "percent"
            tenth.top = 10; tenth.bottom = 10; tenth.left = 10; tenth.right = 10
            return [
                ToolPreset("Trim white margins", detail: "Finds the content", Options()),
                ToolPreset("Trim tightly", detail: "Almost no border", snug),
                ToolPreset("Half an inch each side", detail: "36 pt", half),
                ToolPreset("10% each side", tenth),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "crop-pdf",
        name: "Crop PDF",
        summary: "Trim the white margins or a set amount off the edges of PDF pages.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["crop", "trim", "margins", "white space", "cut edges"],
        pickerRank: 45
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let auto: Bool
        switch opts.mode.lowercased() {
        case "auto": auto = true
        case "margins": auto = false
        default: throw ToolFailure("“\(opts.mode)” isn't a crop mode.", suggestion: "Use auto or margins.")
        }
        let percent = opts.unit.lowercased() == "percent"
        if !auto {
            guard [opts.top, opts.bottom, opts.left, opts.right].allSatisfy({ $0 >= 0 }) else {
                throw ToolFailure("Margins can't be negative.")
            }
            if percent {
                guard opts.top + opts.bottom < 95, opts.left + opts.right < 95 else {
                    throw ToolFailure("Those margins would cut away the whole page.", suggestion: "Keep each pair of opposite edges under 95% together.")
                }
            }
            if opts.top + opts.bottom + opts.left + opts.right == 0 {
                throw ToolSkip("Nothing to crop: every margin is 0.")
            }
        }

        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let targets = Array(Set(try PageSelection.pages(opts.pages, pageCount: count))).sorted()

        var changed = 0
        var blank = 0
        for (i, number) in targets.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: number - 1), let cg = page.pageRef else { continue }
            let size = PDFSupport.displaySize(of: cg)
            let keep: CGRect
            if auto {
                guard let content = try Self.contentBounds(of: page) else { blank += 1; continue }
                let pad = CGFloat(max(0, opts.padding))
                keep = content.insetBy(dx: -pad, dy: -pad).intersection(CGRect(origin: .zero, size: size))
            } else {
                let scaleX = percent ? size.width / 100 : 1, scaleY = percent ? size.height / 100 : 1
                let l = CGFloat(opts.left) * scaleX, r = CGFloat(opts.right) * scaleX
                let t = CGFloat(opts.top) * scaleY, b = CGFloat(opts.bottom) * scaleY
                guard l + r < size.width - 9, t + b < size.height - 9 else {
                    throw ToolFailure("Those margins are bigger than page \(number) (\(Int(size.width)) × \(Int(size.height)) pt).",
                                      suggestion: "Use smaller margins, or switch to percent.")
                }
                keep = CGRect(x: l, y: b, width: size.width - l - r, height: size.height - t - b)
            }
            guard keep.width >= 1, keep.height >= 1 else { blank += 1; continue }
            // Back from display space (what you see) to the page's own coordinates.
            let old = page.bounds(for: .cropBox)
            let crop = keep.applying(PDFSupport.displayTransform(for: cg).inverted()).standardized
            if abs(crop.minX - old.minX) < 0.5 && abs(crop.minY - old.minY) < 0.5
                && abs(crop.width - old.width) < 0.5 && abs(crop.height - old.height) < 0.5 { continue }
            page.setBounds(crop, for: .cropBox)
            changed += 1
            job.progress(Double(i + 1) / Double(targets.count) * 0.9)
        }
        guard changed > 0 else {
            throw ToolSkip(auto ? "Nothing to trim: the content already reaches the edges, or the pages are blank."
                                : "Nothing to crop on the chosen pages.")
        }

        let out = job.output(for: job.input, suffix: "-cropped", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        var notes = ["Cropped \(changed) page\(changed == 1 ? "" : "s")."]
        if blank > 0 { notes.append("\(blank) blank page\(blank == 1 ? " was" : "s were") left as \(blank == 1 ? "it was" : "they were").") }
        notes.append("The trimmed edges are hidden, not deleted, so the text stays sharp and selectable.")
        return ToolProduct(file: out, notes: notes)
    }

    /// The box around everything that isn't (nearly) white, in display space, or nil for a blank page.
    /// Rendered in gray at 72 DPI, so one pixel is one point.
    static func contentBounds(of page: PDFPage, threshold: UInt8 = 245) throws -> CGRect? {
        guard let cg = page.pageRef else { throw ToolFailure("Couldn't read a page of this PDF.") }
        let size = PDFSupport.displaySize(of: cg)
        let scale: CGFloat = max(size.width, size.height) > 5000 ? 5000 / max(size.width, size.height) : 1
        let w = max(1, Int((size.width * scale).rounded(.up))), h = max(1, Int((size.height * scale).rounded(.up)))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = ctx.data else {
            throw ToolFailure("Not enough memory to look at this page.")
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        PDFSupport.draw(page, in: ctx, transform: PDFSupport.displayTransform(for: cg, scale: scale))
        let pixels = data.bindMemory(to: UInt8.self, capacity: w * h)
        var minX = w, maxX = -1, minRow = h, maxRow = -1
        for row in 0..<h {
            let base = row * w
            var rowMin = -1, rowMax = -1
            for x in 0..<w where pixels[base + x] < threshold {
                if rowMin < 0 { rowMin = x }
                rowMax = x
            }
            guard rowMin >= 0 else { continue }
            minX = min(minX, rowMin); maxX = max(maxX, rowMax)
            minRow = min(minRow, row); maxRow = max(maxRow, row)
        }
        guard maxX >= 0 else { return nil }
        // Row 0 of the bitmap is the top of the page; display space has its origin at the bottom.
        let x0 = CGFloat(minX) / scale, x1 = CGFloat(maxX + 1) / scale
        let yTop = size.height - CGFloat(minRow) / scale
        let yBottom = size.height - CGFloat(maxRow + 1) / scale
        return CGRect(x: x0, y: max(0, yBottom), width: x1 - x0, height: yTop - max(0, yBottom))
    }
}
