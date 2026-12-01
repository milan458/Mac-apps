import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Redact PDF: removes text for good, not just covers it. Every page with something to redact is
/// rendered to an image with black boxes burned in, and that image replaces the page, so nothing
/// under a box survives (no text layer, no hidden objects). Pages without redactions stay as they
/// were. Before saving, the result is searched again; if anything can still be found, nothing is saved.
public struct RedactPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "text" redacts every match of the words and patterns below; "pages" blacks out whole
        /// pages; "area" blacks out the same box on each chosen page.
        public var mode: String = "text"
        /// Words or phrases to remove, separated by commas or new lines.
        public var terms: String = ""
        public var matchCase: Bool = false
        /// Only whole words: "Ann" doesn't match "Annual".
        public var wholeWords: Bool = false
        public var emails: Bool = false
        public var phoneNumbers: Bool = false
        public var cardNumbers: Bool = false
        /// Pages to search, or to black out in pages and area modes ("all", "1-3, 7").
        public var pages: String = "all"
        /// Area mode: the box as fractions of the page, measured from its top-left corner.
        public var areaX: Double = 0
        public var areaY: Double = 0
        public var areaWidth: Double = 1
        public var areaHeight: Double = 0.1
        /// Resolution redacted pages are rendered at.
        public var dpi: Int = 200
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<RedactPDFTool.Options>] {
            var personal = Options(); personal.emails = true; personal.phoneNumbers = true; personal.cardNumbers = true
            var page = Options(); page.mode = "pages"; page.pages = "1"
            var header = Options(); header.mode = "area"; header.areaHeight = 0.12
            return [
                ToolPreset("Words I type", detail: "Names, numbers, phrases", Options()),
                ToolPreset("Personal details", detail: "Emails, phone and card numbers", personal),
                ToolPreset("Whole pages", detail: "Black out pages", page),
                ToolPreset("Page header", detail: "Top of every page", header),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "redact-pdf",
        name: "Redact PDF",
        summary: "Black out words, personal details or whole pages, and remove the text underneath for good.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["redact", "black out", "censor", "hide text", "remove text", "privacy", "gdpr", "personal data"],
        pickerRank: 40,
        maxParallel: 2
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let mode = opts.mode.lowercased()
        guard ["text", "pages", "area"].contains(mode) else {
            throw ToolFailure("“\(opts.mode)” isn't a redaction mode.", suggestion: "Use text, pages or area.")
        }
        guard (100...600).contains(opts.dpi) else {
            throw ToolFailure("\(opts.dpi) DPI is out of range.", suggestion: "Use 150 to 300.")
        }
        let matcher: Matcher? = try mode == "text" ? Matcher(opts) : nil

        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let targets = Array(Set(try PageSelection.pages(opts.pages, pageCount: count))).sorted()

        // What to black out on each page index.
        var plan: [Int: Redaction] = [:]
        var matches = 0
        var otherRemovals = 0
        switch mode {
        case "pages":
            for number in targets { plan[number - 1] = .wholePage }
        case "area":
            guard opts.areaWidth > 0, opts.areaHeight > 0, opts.areaX >= 0, opts.areaY >= 0,
                  opts.areaX < 1, opts.areaY < 1 else {
                throw ToolFailure("The area to black out is empty or off the page.", suggestion: "Give it a width and height above 0.")
            }
            for number in targets {
                guard let page = doc.page(at: number - 1), let cg = page.pageRef else { continue }
                let size = PDFSupport.displaySize(of: cg)
                let w = min(opts.areaWidth, 1 - opts.areaX) * size.width
                let h = min(opts.areaHeight, 1 - opts.areaY) * size.height
                let display = CGRect(x: opts.areaX * size.width, y: size.height - opts.areaY * size.height - h, width: w, height: h)
                plan[number - 1] = .boxes([display.applying(PDFSupport.displayTransform(for: cg).inverted())])
            }
        default:
            guard let matcher else { break }
            let pdfKitHits = Self.pdfKitSearch(matcher, in: doc)
            for (i, number) in targets.enumerated() {
                try Task.checkCancellation()
                let index = number - 1
                guard let page = doc.page(at: index) else { continue }
                // Comments and form fields that contain a match go too.
                for annotation in page.annotations where PDFPageOverlay.subtype(annotation) != "Link" {
                    let text = [annotation.contents, annotation.widgetStringValue].compactMap { $0 }.joined(separator: "\n")
                    if !text.isEmpty, !matcher.ranges(in: text).isEmpty {
                        page.removeAnnotation(annotation)
                        otherRemovals += 1
                    }
                }
                let found = Self.locate(matcher, on: page, pdfKitHits: pdfKitHits)
                if found.count > 0 {
                    matches += found.count
                    plan[index] = found.wholePage ? .wholePage : .boxes(found.rects)
                }
                job.progress(Double(i + 1) / Double(targets.count) * 0.3)
            }
            otherRemovals += Self.scrubMetadata(doc, matcher: matcher)
            guard !plan.isEmpty || otherRemovals > 0 else {
                throw ToolSkip("Nothing to redact: none of those words or patterns are in this PDF.")
            }
        }

        // Replace each page that has a redaction with an image of itself, boxes burned in.
        let dpi = CGFloat(opts.dpi)
        var keepAlive: [PDFDocument] = []
        let pagesToRedact = plan.keys.sorted()
        for (i, index) in pagesToRedact.enumerated() {
            try Task.checkCancellation()
            guard let page = doc.page(at: index), let redaction = plan[index] else { continue }
            let replacement = try Self.redactedPage(page, redaction, dpi: dpi)
            keepAlive.append(replacement)
            PDFSupport.replacePage(at: index, in: doc, with: replacement)
            job.progress(0.3 + Double(i + 1) / Double(max(1, pagesToRedact.count)) * 0.6)
        }

        let out = job.output(for: job.input, suffix: "-redacted", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count

        // Never hand back a file that still contains what was asked to be removed.
        if let matcher {
            guard let check = PDFDocument(url: out) else { throw ToolFailure("The redacted PDF didn't open again, so it wasn't saved.") }
            let hits = Self.pdfKitSearch(matcher, in: check)
            for index in 0..<check.pageCount {
                guard let page = check.page(at: index) else { continue }
                if Self.locate(matcher, on: page, pdfKitHits: hits).count > 0 {
                    throw ToolFailure("Page \(index + 1) still had text matching what you asked to remove, so nothing was saved.",
                                      suggestion: "Try Whole pages mode for that page.")
                }
            }
        }

        let n = pagesToRedact.count
        var notes: [String] = []
        switch mode {
        case "text":
            if matches > 0 { notes.append("Removed \(matches) match\(matches == 1 ? "" : "es") on \(n) page\(n == 1 ? "" : "s").") }
            if otherRemovals > 0 { notes.append("Also removed \(otherRemovals) comment\(otherRemovals == 1 ? "" : "s"), field\(otherRemovals == 1 ? "" : "s") or document detail\(otherRemovals == 1 ? "" : "s") that matched.") }
        case "pages": notes.append("Blacked out \(n) page\(n == 1 ? "" : "s").")
        default: notes.append("Blacked out the area on \(n) page\(n == 1 ? "" : "s").")
        }
        if n > 0 {
            notes.append("Redacted pages are now images at \(opts.dpi) DPI, so nothing under the boxes can be recovered, and their text can't be selected. Other pages are unchanged.")
        }
        return ToolProduct(file: out, notes: notes, detail: "Redacted pages rendered at \(opts.dpi) DPI")
    }

    // MARK: Finding matches

    /// Compiled search for the words and built-in patterns.
    struct Matcher {
        var expressions: [NSRegularExpression] = []
        var cardExpression: NSRegularExpression?
        var phoneDetector: NSDataDetector?
        /// Plain terms for PDFKit's own search, used as a second check (not with whole words).
        var plainTerms: [String] = []
        var findOptions: NSString.CompareOptions = []

        init(_ opts: Options) throws {
            let terms = opts.terms
                .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == "\r" || $0 == ";" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let caseOption: NSRegularExpression.Options = opts.matchCase ? [] : [.caseInsensitive]
            for term in terms {
                // Any run of spaces in a phrase also matches a line break in the PDF's text.
                var pattern = term.split(whereSeparator: { $0.isWhitespace })
                    .map { NSRegularExpression.escapedPattern(for: String($0)) }
                    .joined(separator: "\\s+")
                if opts.wholeWords { pattern = "(?<![\\p{L}\\p{N}_])" + pattern + "(?![\\p{L}\\p{N}_])" }
                expressions.append(try NSRegularExpression(pattern: pattern, options: caseOption))
            }
            if !opts.wholeWords { plainTerms = terms }
            findOptions = opts.matchCase ? [] : [.caseInsensitive]
            if opts.emails {
                expressions.append(try NSRegularExpression(pattern: "[A-Z0-9._%+-]+@[A-Z0-9-]+(?:\\.[A-Z0-9-]+)*\\.[A-Z]{2,}",
                                                           options: [.caseInsensitive]))
            }
            if opts.cardNumbers {
                cardExpression = try NSRegularExpression(pattern: "(?<!\\d)\\d(?:[ -]?\\d){12,18}(?!\\d)")
            }
            if opts.phoneNumbers {
                phoneDetector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
            }
            guard !expressions.isEmpty || cardExpression != nil || phoneDetector != nil else {
                throw ToolFailure("Nothing to look for.", suggestion: "Type words to redact, or turn on emails, phone numbers or card numbers.")
            }
        }

        func ranges(in text: String) -> [NSRange] {
            let ns = text as NSString
            let all = NSRange(location: 0, length: ns.length)
            var result: [NSRange] = []
            for expression in expressions {
                result += expression.matches(in: text, range: all).map(\.range)
            }
            if let cardExpression {
                for m in cardExpression.matches(in: text, range: all) {
                    let digits = ns.substring(with: m.range).filter(\.isNumber).compactMap { $0.wholeNumberValue }
                    if (13...19).contains(digits.count) && Self.luhn(digits) { result.append(m.range) }
                }
            }
            if let phoneDetector {
                for m in phoneDetector.matches(in: text, range: all) {
                    let digits = ns.substring(with: m.range).filter(\.isNumber).count
                    if digits >= 7 { result.append(m.range) }
                }
            }
            return result.filter { $0.length > 0 }
        }

        static func luhn(_ digits: [Int]) -> Bool {
            var sum = 0
            for (i, d) in digits.reversed().enumerated() {
                if i % 2 == 1 {
                    let x = d * 2
                    sum += x > 9 ? x - 9 : x
                } else {
                    sum += d
                }
            }
            return sum % 10 == 0
        }
    }

    enum Redaction {
        case wholePage
        /// Boxes in page space.
        case boxes([CGRect])
    }

    /// PDFKit's own search for the plain terms, run once over the whole document.
    static func pdfKitSearch(_ matcher: Matcher, in doc: PDFDocument) -> [PDFSelection] {
        matcher.plainTerms.flatMap { doc.findString($0, withOptions: matcher.findOptions) }
    }

    /// Matches on one page and the boxes that cover them, in page space. `wholePage` when a match
    /// was found in the text but couldn't be located, so the safe thing is to black out the page.
    static func locate(_ matcher: Matcher, on page: PDFPage, pdfKitHits: [PDFSelection]) -> (count: Int, rects: [CGRect], wholePage: Bool) {
        var rects: [CGRect] = []
        var count = 0
        var wholePage = false
        let text = page.string ?? ""
        for range in matcher.ranges(in: text) {
            count += 1
            guard let selection = page.selection(for: range) else { wholePage = true; continue }
            let boxes = Self.boxes(of: selection, on: page)
            if boxes.isEmpty { wholePage = true }
            rects += boxes
        }
        // PDFKit's own search as a second check, for text its page string splits differently.
        for selection in pdfKitHits where selection.pages.contains(page) {
            let boxes = Self.boxes(of: selection, on: page)
            if boxes.isEmpty { wholePage = true; count += 1; continue }
            if !boxes.contains(where: { box in rects.contains { $0.intersects(box) } }) { count += 1 }
            rects += boxes
        }
        return (count, rects, wholePage)
    }

    /// One slightly padded box per line of a selection.
    static func boxes(of selection: PDFSelection, on page: PDFPage) -> [CGRect] {
        let lines = selection.selectionsByLine()
        return (lines.isEmpty ? [selection] : lines).compactMap { line -> CGRect? in
            let r = line.bounds(for: page)
            guard !r.isNull, !r.isEmpty, r.width.isFinite, r.height.isFinite else { return nil }
            return r.insetBy(dx: -1.5, dy: -max(1.5, r.height * 0.12))
        }
    }

    /// Clears document details (title, author…) and renames bookmarks that contain a match.
    static func scrubMetadata(_ doc: PDFDocument, matcher: Matcher) -> Int {
        var removed = 0
        var attributes = doc.documentAttributes ?? [:]
        for (key, value) in attributes {
            if let s = value as? String, !matcher.ranges(in: s).isEmpty {
                attributes.removeValue(forKey: key)
                removed += 1
            }
        }
        if removed > 0 { doc.documentAttributes = attributes }
        func walk(_ item: PDFOutline) {
            for i in 0..<item.numberOfChildren {
                guard let child = item.child(at: i) else { continue }
                if let label = child.label, !matcher.ranges(in: label).isEmpty {
                    child.label = "Redacted"
                    removed += 1
                }
                walk(child)
            }
        }
        if let root = doc.outlineRoot { walk(root) }
        return removed
    }

    // MARK: Burning in

    /// A one-page PDF holding an image of `page` with black boxes burned in, or a plain black page.
    static func redactedPage(_ page: PDFPage, _ redaction: Redaction, dpi: CGFloat) throws -> PDFDocument {
        guard let cg = page.pageRef else { throw ToolFailure("Couldn't read a page of this PDF.") }
        let size = PDFSupport.displaySize(of: cg)
        let pageRect = CGRect(origin: .zero, size: size)
        guard case .boxes(let boxes) = redaction else {
            return try blackPage(size: size)
        }
        let scale = dpi / 72
        let pw = max(1, Int((size.width * scale).rounded())), ph = max(1, Int((size.height * scale).rounded()))
        guard pw * ph <= 400_000_000 else {
            throw ToolFailure("This page is too large to redact at \(Int(dpi)) DPI.", suggestion: "Choose a lower resolution.")
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ToolFailure("Not enough memory to redact this page.", suggestion: "Choose a lower resolution.")
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.interpolationQuality = .high
        let transform = PDFSupport.displayTransform(for: cg, scale: scale)
        PDFSupport.draw(page, in: ctx, transform: transform)
        ctx.saveGState()
        ctx.concatenate(transform)
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        for box in boxes { ctx.fill(box) }
        ctx.restoreGState()
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't render a page of this PDF.") }
        return try PDFImageHelpers.imagePageDocument(image, pageSize: size, imageRect: pageRect)
    }

    static func blackPage(size: CGSize) throws -> PDFDocument {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw ToolFailure("Couldn't create a PDF page.") }
        var box = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create a PDF page.") }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(box)
        ctx.endPDFPage()
        ctx.closePDF()
        guard let doc = PDFDocument(data: data as Data), doc.pageCount == 1 else { throw ToolFailure("Couldn't create a PDF page.") }
        return doc
    }
}
