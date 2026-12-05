import CoreGraphics
import Foundation
import FitCore
import Vision

/// Redact Image: reads the text in a screenshot or photo on this Mac (Vision), finds emails,
/// phone numbers, card numbers and words you type (the same matcher as Redact PDF), and covers
/// each with a black box, pixels or a blur, or covers an area you choose. The result is read again
/// before it's saved; if anything asked for can still be read, nothing is saved.
public struct RedactImageTool: FileTool {
    public struct Options: ToolOptions {
        /// "text" covers every match of the patterns and words below; "area" covers one box.
        public var mode: String = "text"
        public var emails: Bool = true
        public var phoneNumbers: Bool = true
        public var cardNumbers: Bool = true
        /// Words or phrases to cover, separated by commas or new lines.
        public var terms: String = ""
        public var matchCase: Bool = false
        public var wholeWords: Bool = false
        /// "black", "pixelate" or "blur".
        public var style: String = "black"
        /// Area mode: the box as fractions of the image, measured from its top-left corner.
        public var areaX: Double = 0
        public var areaY: Double = 0
        public var areaWidth: Double = 1
        public var areaHeight: Double = 0.1
        /// BCP-47 codes for reading the text; empty = detect automatically.
        public var languages: [String] = []
        public var metadata: MetadataPolicy = .stripAll
        public var quality: Double = 0.92

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var words = Options(); words.emails = false; words.phoneNumbers = false; words.cardNumbers = false
            var pixelate = Options(); pixelate.style = "pixelate"
            var top = Options(); top.mode = "area"; top.areaHeight = 0.08
            return [
                ToolPreset("Personal details", detail: "Emails, phone and card numbers", Options()),
                ToolPreset("Words I type", detail: "Names, numbers, phrases", words),
                ToolPreset("Pixelate details", detail: "Pixels instead of black boxes", pixelate),
                ToolPreset("Top strip", detail: "Cover the top of each screenshot", top),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "redact-image",
        name: "Redact Image",
        summary: "Black out emails, phone numbers and words in screenshots and photos, or any area you choose.",
        categories: [.images],
        accepts: [.image],
        keywords: ["redact", "black out", "censor", "hide text", "screenshots", "email", "phone number", "card number",
                   "privacy", "pixelate", "personal data", "gdpr"],
        pickerRank: 60,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let mode = o.mode.lowercased()
        guard ["text", "area"].contains(mode) else {
            throw ToolFailure("“\(o.mode)” isn't a redaction mode.", suggestion: "Use text or area.")
        }
        let style = try ObscureStyle(option: o.style)
        let loaded = try ImageIOSupport.load(input)
        let image = loaded.image
        let size = CGSize(width: image.width, height: image.height)
        job.progress(0.1)

        var rects: [CGRect] = []
        var notes: [String] = []
        var result: CGImage
        if mode == "area" {
            guard o.areaWidth > 0, o.areaHeight > 0, o.areaX >= 0, o.areaY >= 0, o.areaX < 1, o.areaY < 1 else {
                throw ToolFailure("The area to cover is empty or off the image.", suggestion: "Give it a width and height above 0.")
            }
            let w = min(o.areaWidth, 1 - o.areaX) * size.width
            let h = min(o.areaHeight, 1 - o.areaY) * size.height
            rects = [CGRect(x: o.areaX * size.width, y: size.height - o.areaY * size.height - h, width: w, height: h)]
            result = try ImageObscuring.apply(style, to: image, regions: rects.map { ObscureRegion(rect: $0, oval: false) })
            notes.append("Covered the area.")
        } else {
            let matcher = try RedactionMatcher(terms: o.terms, matchCase: o.matchCase, wholeWords: o.wholeWords,
                                               emails: o.emails, phoneNumbers: o.phoneNumbers, cardNumbers: o.cardNumbers)
            rects = try Self.matches(of: matcher, in: image, languages: o.languages)
            try Task.checkCancellation()
            guard !rects.isEmpty else {
                throw ToolSkip("Nothing to redact: none of those details or words could be read in this image.")
            }
            let found = rects.count
            job.progress(0.5)
            result = try ImageObscuring.apply(style, to: image, regions: rects.map { ObscureRegion(rect: $0, oval: false) })
            // Read the result again. Anything still readable is covered too, once; after that, nothing is saved.
            for pass in 0..<2 {
                try Task.checkCancellation()
                let left = try Self.matches(of: matcher, in: result, languages: o.languages)
                if left.isEmpty { break }
                guard pass == 0 else {
                    throw ToolFailure("Some of what you asked to hide could still be read after redacting, so nothing was saved.",
                                      suggestion: style == .black ? "Cover an area instead." : "Try black boxes, or cover an area instead.")
                }
                rects += left
                result = try ImageObscuring.apply(style, to: image, regions: rects.map { ObscureRegion(rect: $0, oval: false) })
            }
            notes.append("Covered \(found) match\(found == 1 ? "" : "es").")
            notes.append("Only text this Mac can read is found: check handwriting, tiny or blurry text yourself.")
        }
        job.progress(0.85)
        if style != .black {
            notes.append("Pixelated or blurred text can sometimes be guessed back. Use black boxes for anything sensitive.")
        }

        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-redacted", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(result, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        return ToolProduct(file: out, notes: notes, detail: "\(rects.count) area\(rects.count == 1 ? "" : "s") · \(style.rawValue.capitalized)")
    }

    /// Boxes around every match in the image's text, in pixels (origin bottom-left), padded a little.
    static func matches(of matcher: RedactionMatcher, in image: CGImage, languages: [String]) throws -> [CGRect] {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        // Language correction would "fix" emails and numbers, so it's off: the exact characters matter here.
        let observations = try VisionText.observations(image, languages: languages, fast: false, languageCorrection: false)
        var rects: [CGRect] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            for range in matcher.ranges(in: text) {
                guard let r = Range(range, in: text) else { continue }
                let box = (try? candidate.boundingBox(for: r))?.boundingBox ?? observation.boundingBox
                var rect = CGRect(x: box.minX * w, y: box.minY * h, width: box.width * w, height: box.height * h)
                let pad = max(2, rect.height * 0.18)
                rect = rect.insetBy(dx: -pad, dy: -pad)
                rects.append(rect)
            }
        }
        return rects
    }
}
