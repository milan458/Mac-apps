import AppKit
import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Make PDF Fillable: turns a flat form (a PDF printed from Word, or a scan) into one people can
/// type into. Each page is rendered and searched for blanks: drawn lines and boxes and small
/// squares in the picture, runs of "____" and "[ ]" in the text (`FormFieldDetection`, FitCore).
/// Each becomes a PDFKit text field or checkbox named after its nearest label. The fields found
/// are listed in the result so they can be checked, and "List the blanks only" saves nothing.
public struct MakePDFFillableTool: FileTool {
    public struct Options: ToolOptions {
        public var checkboxes: Bool = true
        /// Lines and runs of underscores become text fields.
        public var lines: Bool = true
        /// Drawn boxes become text fields.
        public var boxes: Bool = true
        /// Only list what would become a field; save nothing.
        public var previewOnly: Bool = false
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var textOnly = Options(); textOnly.checkboxes = false
            var preview = Options(); preview.previewOnly = true
            return [
                ToolPreset("Text fields and checkboxes", detail: "Every blank, line, box and tick box", Options()),
                ToolPreset("Text fields only", detail: "Leave tick boxes as they are", textOnly),
                ToolPreset("List the blanks only", detail: "See what would become a field, save nothing", preview),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "make-pdf-fillable", name: "Make PDF Fillable",
                       summary: "Turn a flat PDF form into one people can type into: blanks, boxes and tick boxes become fields.",
                       categories: [.pdf], accepts: [.pdf],
                       keywords: ["make pdf fillable", "fillable pdf", "form", "fields", "create form", "fillable form", "text field",
                                  "checkbox", "acroform", "interactive"],
                       pickerRank: 50, maxParallel: 2)
    }

    /// A field found on a page.
    struct Found {
        let page: Int
        let field: FormFieldDetection.Field
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let doc = try PDFSupport.open(input, password: o.password.isEmpty ? nil : o.password)
        let count = doc.pageCount
        guard o.checkboxes || o.lines || o.boxes else {
            throw ToolFailure("All kinds of field are turned off.", suggestion: "Turn on lines, boxes or checkboxes.")
        }
        let existing = (0..<count).reduce(0) { n, i in
            n + (doc.page(at: i)?.annotations.filter { PDFPageOverlay.subtype($0) == "Widget" }.count ?? 0)
        }
        if existing > 0 {
            throw ToolSkip("“\(input.lastPathComponent)” is already fillable (it has \(existing) form field\(existing == 1 ? "" : "s")). Fill & Flatten Forms works with it.")
        }

        var options = FormFieldDetection.Options()
        options.checkboxes = o.checkboxes
        options.lines = o.lines
        options.boxes = o.boxes

        var found: [Found] = []
        var readPages = 0
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = doc.page(at: index) else { continue }
            let (bitmap, mapping, image) = try Self.render(page)
            var words = Self.words(on: page)
            if words.isEmpty, let image {
                words = Self.recognisedWords(image, pageBox: mapping.pageBox)
                if !words.isEmpty { readPages += 1 }
            }
            for f in FormFieldDetection.fields(bitmap: bitmap, mapping: mapping, words: words, options: options) {
                found.append(Found(page: index, field: f))
            }
            job.progress(0.85 * Double(index + 1) / Double(count))
        }
        guard !found.isEmpty else {
            throw ToolSkip("No blanks were found in “\(input.lastPathComponent)”: no lines, boxes or tick boxes to fill in.")
        }

        let names = FormFieldDetection.names(for: found.map(\.field))
        let report = found.enumerated().map { k, f in
            "Page \(f.page + 1) · \(f.field.kind == .checkbox ? "Checkbox" : "Text field") · \(names[k])"
        }.joined(separator: "\n")
        let texts = found.filter { $0.field.kind == .text }.count
        let ticks = found.count - texts
        let pages = Set(found.map(\.page)).count
        var summary = "Found \(DocumentSupport.plural(texts, "text field"))"
        if o.checkboxes { summary += " and \(ticks) checkbox\(ticks == 1 ? "" : "es")" }
        summary += " on \(DocumentSupport.plural(pages, "page"))."
        var notes = [summary]
        if readPages > 0 { notes.append("\(DocumentSupport.plural(readPages, "page")) had no text, so labels were read with Live Text.") }

        if o.previewOnly {
            notes.append("Nothing was saved. Turn off “List the blanks only” to make the fillable PDF.")
            return ToolProduct(notes: notes, text: report, detail: "Line and box detection · PDFKit")
        }

        for (k, f) in found.enumerated() {
            guard let page = doc.page(at: f.page) else { continue }
            page.addAnnotation(Self.widget(for: f.field, name: names[k]))
        }
        let out = job.output(for: input, suffix: "-fillable", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        // Read it back: every field must still be there.
        guard let check = PDFDocument(url: out) else { throw ToolFailure("The fillable PDF didn't open again, so it wasn't saved.") }
        if check.isLocked, !o.password.isEmpty { _ = check.unlock(withPassword: o.password) }
        let saved = (0..<check.pageCount).reduce(0) { n, i in
            n + (check.page(at: i)?.annotations.filter { PDFPageOverlay.subtype($0) == "Widget" }.count ?? 0)
        }
        guard check.isLocked || saved == found.count else {
            throw ToolFailure("Only \(saved) of \(found.count) fields were saved in the PDF, so it wasn't kept.",
                              suggestion: "Try “Text fields only”, or save the PDF again from Preview first.")
        }
        notes.append("Check the fields in Preview before sending: names come from the nearest label, and a blank can be missed or a line mistaken for one.")
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: report, detail: "Line and box detection · PDFKit fields")
    }

    // MARK: Pages

    /// The page in grey at about 144 dpi, in page space (no rotation), with how pixels map to points.
    static func render(_ page: PDFPage) throws -> (FormFieldDetection.Bitmap, FormFieldDetection.Mapping, CGImage?) {
        guard let cg = page.pageRef else { throw ToolFailure("Couldn't read a page of this PDF.") }
        let box = page.bounds(for: .cropBox)
        guard box.width > 1, box.height > 1 else { throw ToolFailure("A page of this PDF has no size.") }
        var scale: CGFloat = 2
        while box.width * scale * box.height * scale > 30_000_000, scale > 0.5 { scale /= 1.5 }
        let w = max(1, Int((box.width * scale).rounded())), h = max(1, Int((box.height * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw ToolFailure("Not enough memory to look at this page.")
        }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: CGFloat(w) / box.width, y: CGFloat(h) / box.height)
        ctx.translateBy(x: -box.minX, y: -box.minY)
        ctx.clip(to: box)
        ctx.drawPDFPage(cg)
        guard let data = ctx.data else { throw ToolFailure("Couldn't look at a page of this PDF.") }
        let stride = ctx.bytesPerRow
        let source = data.bindMemory(to: UInt8.self, capacity: stride * h)
        var pixels = [UInt8](repeating: 255, count: w * h)
        pixels.withUnsafeMutableBufferPointer { dst in
            for row in 0..<h {
                for x in 0..<w { dst[row * w + x] = source[row * stride + x] }
            }
        }
        let pageBox = FormFieldDetection.Box(x: Double(box.minX), y: Double(box.minY), width: Double(box.width), height: Double(box.height))
        let mapping = FormFieldDetection.Mapping(scale: Double(CGFloat(w) / box.width), pageBox: pageBox)
        return (FormFieldDetection.Bitmap(width: w, height: h, pixels: pixels), mapping, ctx.makeImage())
    }

    /// The page's own text as words with their places.
    static func words(on page: PDFPage) -> [FormFieldDetection.Word] {
        guard let string = page.string, !string.isEmpty else { return [] }
        // Whitespace-separated runs, split where a run of underscores starts or ends ("Name:____"),
        // each placed with PDFKit's own selection box (single characters' boxes can be empty).
        let ns = string as NSString
        let spaces = CharacterSet.whitespacesAndNewlines
        func isSpace(_ unit: unichar) -> Bool { Unicode.Scalar(unit).map { spaces.contains($0) } ?? false }
        var out: [FormFieldDetection.Word] = []
        let n = min(ns.length, 60_000)
        var i = 0
        while i < n {
            let first = ns.character(at: i)
            if isSpace(first) { i += 1; continue }
            let start = i
            let underscore = first == 95
            while i < n, !isSpace(ns.character(at: i)), (ns.character(at: i) == 95) == underscore { i += 1 }
            let range = NSRange(location: start, length: i - start)
            guard let selection = page.selection(for: range) else { continue }
            let r = selection.bounds(for: page)
            guard r.width > 0, r.height > 0, r.height < 200 else { continue }
            out.append(FormFieldDetection.Word(ns.substring(with: range),
                                               FormFieldDetection.Box(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height))))
        }
        return out
    }

    /// Words read with Live Text (Vision) from a page that has no text of its own, placed by
    /// sharing each line's width between its words by length.
    static func recognisedWords(_ image: CGImage, pageBox: FormFieldDetection.Box) -> [FormFieldDetection.Word] {
        guard let lines = try? VisionText.recognize(image) else { return [] }
        var out: [FormFieldDetection.Word] = []
        for line in lines {
            let b = line.box
            let x0 = pageBox.x + Double(b.minX) * pageBox.width
            let y0 = pageBox.y + Double(b.minY) * pageBox.height
            let width = Double(b.width) * pageBox.width
            let height = Double(b.height) * pageBox.height
            let parts = line.text.split(separator: " ").map(String.init)
            let letters = max(1, parts.reduce(0) { $0 + $1.count } + parts.count - 1)
            var x = x0
            for p in parts {
                let w = width * Double(p.count) / Double(letters)
                out.append(FormFieldDetection.Word(p, FormFieldDetection.Box(x: x, y: y0, width: w, height: height)))
                x += w + width / Double(letters)
            }
        }
        return out
    }

    /// A PDFKit widget for a found field.
    static func widget(for field: FormFieldDetection.Field, name: String) -> PDFAnnotation {
        let rect = CGRect(x: field.box.x, y: field.box.y, width: field.box.width, height: field.box.height)
        let annotation = PDFAnnotation(bounds: rect, forType: .widget, withProperties: nil)
        let border = PDFBorder()
        border.lineWidth = 0
        annotation.border = border
        annotation.backgroundColor = NSColor.clear
        switch field.kind {
        case .checkbox:
            annotation.widgetFieldType = .button
            annotation.widgetControlType = .checkBoxControl
            annotation.buttonWidgetState = .offState
            annotation.fontColor = NSColor.black
        case .text:
            annotation.widgetFieldType = .text
            annotation.widgetStringValue = ""
            annotation.font = NSFont.systemFont(ofSize: min(12, max(7, rect.height * 0.62)))
            annotation.fontColor = NSColor.black
            annotation.isMultiline = rect.height >= 30
        }
        // Named last: setting the field type gives the widget a default name ("text0").
        annotation.fieldName = name
        return annotation
    }
}
