import AppKit
import CoreGraphics
import Foundation
import FitCore

/// Lorem Ipsum & Placeholders: dummy text (paragraphs, sentences or words) as plain text, Word, RTF
/// or a web page, and grey placeholder images at the sizes asked for, each labelled with its size.
/// Needs no files: the app's Make button adds a small request file (like QR Code Maker's typed
/// codes) holding any sizes typed there; a dropped .txt of sizes works too.
public struct PlaceholderMakerTool: FileTool {
    public struct Options: ToolOptions {
        /// "paragraphs", "sentences", "words" or "none".
        public var text: String = "paragraphs"
        public var count: Int = 5
        /// Start with “Lorem ipsum dolor sit amet…”.
        public var startWithLorem: Bool = true
        /// "txt", "docx", "rtf" or "html".
        public var textFormat: String = "txt"
        /// Image sizes like "1200x630, 300x250" (also read from the request or a dropped list).
        public var imageSizes: String = ""
        /// "png" or "jpeg".
        public var imageFormat: String = "png"
        public var background: String = "#CCCCCC"
        public var labelColour: String = "#555555"
        /// Write the size in the middle of each image.
        public var label: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var word = Options(); word.textFormat = "docx"
            var html = Options(); html.textFormat = "html"; html.count = 3
            var words = Options(); words.text = "words"; words.count = 100
            var social = Options(); social.text = "none"; social.imageSizes = "1200x630, 1080x1080, 1080x1920"
            var banners = Options(); banners.text = "none"; banners.imageSizes = "728x90, 300x250, 160x600, 320x50"
            return [
                ToolPreset("Lorem ipsum", detail: "Five paragraphs of plain text", Options()),
                ToolPreset("Word document", detail: "Five paragraphs in a .docx", word),
                ToolPreset("Web page", detail: "Three paragraphs as HTML", html),
                ToolPreset("100 words", detail: "One paragraph of exactly 100 words", words),
                ToolPreset("Social images", detail: "1200×630, 1080×1080 and 1080×1920 placeholders", social),
                ToolPreset("Web banners", detail: "Leaderboard, rectangle, skyscraper and mobile banner", banners),
            ]
        }
    }

    /// Requests made in the app are saved as small files with this extension (their text: sizes).
    public static let typedExtension = "placeholders"
    static let listExtensions: Set<String> = ["txt", "text", "csv", typedExtension]
    /// Largest placeholder image, in pixels (about 200 MB of memory while drawing).
    static let maxPixels = 50_000_000

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "placeholder-maker",
        name: "Lorem Ipsum & Placeholders",
        summary: "Make lorem ipsum text as plain text, Word or HTML, and placeholder images at any size for mock-ups.",
        categories: [.files],
        accepts: [.other],
        keywords: ["lorem ipsum", "lorem ipsum generator", "dummy text", "placeholder", "placeholder image", "filler text",
                   "mock-up", "mockup", "sample text", "generator", "make"],
        pickerRank: 90
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.listExtensions.contains(ext) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a list of sizes. Use the Make button, or drop a .txt of sizes like 1200x630.")
        }
        let textKind = o.text.lowercased()
        let unit = LoremIpsum.Unit(rawValue: textKind)
        guard unit != nil || textKind == "none" else {
            throw ToolFailure("“\(o.text)” isn't a kind of text.", suggestion: "Use paragraphs, sentences, words or none.")
        }
        let format = o.textFormat.lowercased()
        guard ["txt", "docx", "rtf", "html"].contains(format) else {
            throw ToolFailure("“\(o.textFormat)” isn't a text format this tool saves.", suggestion: "Use txt, docx, rtf or html.")
        }
        let imageFormat: ImageFormat
        switch o.imageFormat.lowercased() {
        case "png": imageFormat = .png
        case "jpeg", "jpg": imageFormat = .jpeg
        default: throw ToolFailure("“\(o.imageFormat)” isn't an image format this tool saves.", suggestion: "Use png or jpeg.")
        }
        guard (1...1_000).contains(o.count) else { throw ToolFailure("How many must be between 1 and 1000.") }

        // Sizes from the options and from the request or list.
        var sizes = try PlaceholderSizes.parse(o.imageSizes)
        let data: Data
        do { data = try Data(contentsOf: input) } catch { throw ToolFailure.unreadable(input) }
        let listed = CSV.decode(data)?.text ?? ""
        for size in try PlaceholderSizes.parse(listed) where !sizes.contains(size) { sizes.append(size) }

        guard unit != nil || !sizes.isEmpty else {
            throw ToolSkip("Nothing to make: choose some text, or type image sizes like 1200x630.")
        }
        let typed = WebLinks.isTyped(input) || ext == Self.typedExtension
        let base = typed ? "Lorem Ipsum" : input.deletingPathExtension().lastPathComponent

        var files: [ProducedFile] = []
        var notes: [String] = []
        var copyText: String?
        if let unit {
            let paragraphs = LoremIpsum.make(unit, count: o.count, startWithLorem: o.startWithLorem)
            let url = job.scratchFile(ext: format)
            try await MainActor.run { try Self.write(paragraphs, as: format, title: "Lorem ipsum", to: url) }
            files.append(ProducedFile(url: url, preferredName: "\(base).\(format)"))
            let words = LoremIpsum.wordCount(paragraphs)
            notes.append("\(paragraphs.count) paragraph\(paragraphs.count == 1 ? "" : "s"), \(words) word\(words == 1 ? "" : "s").")
            copyText = paragraphs.joined(separator: "\n\n")
        }
        job.progress(0.2)

        if !sizes.isEmpty {
            guard let background = ImageToolSupport.color(from: o.background) else {
                throw ToolFailure("“\(o.background)” isn't a colour.", suggestion: "Use a colour like #CCCCCC.")
            }
            guard let ink = ImageToolSupport.color(from: o.labelColour) else {
                throw ToolFailure("“\(o.labelColour)” isn't a colour.", suggestion: "Use a colour like #555555.")
            }
            for (i, size) in sizes.enumerated() {
                try Task.checkCancellation()
                guard size.width * size.height <= Self.maxPixels else {
                    throw ToolFailure("\(size.label) is too big for a placeholder image.", suggestion: "Keep it under 50 megapixels.")
                }
                let image = try Self.placeholder(size, background: background, ink: ink, label: o.label)
                let url = job.scratchFile(ext: imageFormat.fileExtension)
                try ImageIOSupport.write(image, to: url, format: imageFormat, quality: imageFormat.isLossy ? 0.9 : nil)
                files.append(ProducedFile(url: url, preferredName: "Placeholder \(size.width)x\(size.height).\(imageFormat.fileExtension)"))
                job.progress(0.2 + 0.8 * Double(i + 1) / Double(sizes.count))
            }
            notes.append("\(sizes.count) placeholder image\(sizes.count == 1 ? "" : "s"): \(sizes.map(\.label).joined(separator: ", ")).")
        }
        return ToolProduct(files: files, notes: notes, text: copyText,
                           detail: [unit.map { _ in format.uppercased() }, sizes.isEmpty ? nil : imageFormat.title].compactMap { $0 }.joined(separator: " · "))
    }

    /// On the main actor: AppKit's document writers (and `DocumentSupport`) need it.
    @MainActor
    static func write(_ paragraphs: [String], as format: String, title: String, to url: URL) throws {
        switch format {
        case "txt":
            try DocumentSupport.write(paragraphs.joined(separator: "\n\n") + "\n", to: url)
        case "html":
            try DocumentSupport.write(LoremIpsum.html(paragraphs, title: title), to: url)
        default:
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 10
            style.lineHeightMultiple = 1.15
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont(name: "Helvetica", size: 12) ?? NSFont.systemFont(ofSize: 12),
                .paragraphStyle: style,
            ]
            let text = NSAttributedString(string: paragraphs.joined(separator: "\n"), attributes: attributes)
            let data = try DocumentSupport.data(text, type: format == "docx" ? .officeOpenXML : .rtf, title: title)
            try DocumentSupport.write(data, to: url)
        }
    }

    /// A flat image with its size written in the middle, as large as fits.
    static func placeholder(_ size: PlaceholderSizes.Size, background: CGColor, ink: CGColor, label: Bool) throws -> CGImage {
        guard let ctx = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ToolFailure("Not enough memory for a \(size.label) image.")
        }
        let w = CGFloat(size.width), h = CGFloat(size.height)
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        if label {
            let text = size.label
            // Start from a size relative to the shorter side, then shrink until it fits the width.
            var fontSize = max(6, min(w, h) / 5)
            var line = PDFPageOverlay.line(text, fontSize: fontSize, color: ink)
            var m = PDFPageOverlay.metrics(line)
            if m.width > w * 0.8 {
                fontSize = max(4, fontSize * w * 0.8 / max(m.width, 1))
                line = PDFPageOverlay.line(text, fontSize: fontSize, color: ink)
                m = PDFPageOverlay.metrics(line)
            }
            if m.width <= w && m.ascent + m.descent <= h {
                let origin = CGPoint(x: (w - m.width) / 2, y: (h - (m.ascent + m.descent)) / 2 + m.descent)
                PDFPageOverlay.draw(line, at: origin, in: ctx)
            }
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw the \(size.label) image.") }
        return image
    }
}
