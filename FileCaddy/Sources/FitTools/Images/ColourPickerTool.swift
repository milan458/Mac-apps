import CoreGraphics
import Foundation
import FitCore

/// Colour Picker & Palette: the dominant colours of a picture (k-means in Lab, `ColourPalette` in
/// FitCore) as hex, RGB and HSL, a swatch image, CSS variables or JSON; and for a single colour
/// (picked on screen in the app with the system's colour sampler, or typed) every way to write it.
public struct ColourPickerTool: FileTool {
    public struct Options: ToolOptions {
        /// How many colours a palette has.
        public var colours: Int = 6
        /// "txt" (a report), "css" (custom properties), "json", or "none".
        public var saveAs: String = "txt"
        /// Also save a swatch PNG of the palette.
        public var swatch: Bool = true
        /// Leave out pixels that are nearly transparent (logos, cut-outs).
        public var ignoreTransparent: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var css = Options(); css.saveAs = "css"; css.swatch = false
            var json = Options(); json.saveAs = "json"; json.swatch = false
            var average = Options(); average.colours = 1; average.swatch = false
            var big = Options(); big.colours = 12
            return [
                ToolPreset("Palette of 6", detail: "A report and a swatch image", Options()),
                ToolPreset("CSS variables", detail: "--colour-1 … for a style sheet", css),
                ToolPreset("JSON", detail: "Hex, RGB, HSL and share of each colour", json),
                ToolPreset("Average colour", detail: "The one colour the picture is mostly", average),
                ToolPreset("Large palette", detail: "12 colours and a swatch image", big),
            ]
        }
    }

    /// Colours picked or typed in the app are saved as small files with this extension.
    public static let typedExtension = "colour"
    static let textExtensions: Set<String> = ["txt", "text", typedExtension]
    /// Pictures are scaled down to this before counting: plenty for a palette, and quick.
    static let sampleSide = 200

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "colour-picker",
        name: "Colour Picker & Palette",
        summary: "Get the main colours of a picture as hex, RGB and HSL, a swatch, CSS or JSON, or convert a colour you pick on screen.",
        categories: [.images],
        accepts: [.image, .other],
        keywords: ["color picker", "colour picker", "color picker from image", "palette", "color palette", "hex", "rgb", "hsl",
                   "hex to rgb", "eyedropper", "dominant colours", "css", "swatch", "color"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let ext = input.pathExtension.lowercased()
        let saveAs = o.saveAs.lowercased()
        guard ["txt", "css", "json", "none"].contains(saveAs) else {
            throw ToolFailure("“\(o.saveAs)” isn't a format this tool saves.", suggestion: "Use txt, css, json or none.")
        }
        guard (1...16).contains(o.colours) else { throw ToolFailure("A palette can have 1 to 16 colours.") }

        if FileKind.of(input) != .image {
            guard Self.textExtensions.contains(ext) else {
                throw ToolSkip("“\(name)” isn't a picture or a colour. Colour Picker reads images, and colours picked or typed in the app.")
            }
            return try colours(in: input, job: job)
        }

        let loaded = try ImageIOSupport.load(input, maxPixelSize: Self.sampleSide)
        let pixels = try Self.pixels(of: loaded.image, ignoreTransparent: o.ignoreTransparent)
        guard !pixels.isEmpty else { throw ToolSkip("“\(name)” is completely transparent, so it has no colours.") }
        job.progress(0.3)
        let palette = ColourPalette.dominant(pixels, count: o.colours)
        guard !palette.isEmpty else { throw ToolSkip("No colours were found in “\(name)”.") }
        job.progress(0.8)

        var files: [ProducedFile] = []
        let base = input.deletingPathExtension().lastPathComponent
        let report = ColourPalette.report(palette, title: name)
        switch saveAs {
        case "txt": files.append(try Self.save(report, ext: "txt", name: "\(base) palette", job: job))
        case "css": files.append(try Self.save(ColourPalette.css(palette), ext: "css", name: "\(base) palette", job: job))
        case "json": files.append(try Self.save(ColourPalette.json(palette), ext: "json", name: "\(base) palette", job: job))
        default: break
        }
        if o.swatch {
            let url = job.scratchFile(ext: "png")
            try ImageIOSupport.write(try Self.swatch(palette), to: url, format: .png)
            files.append(ProducedFile(url: url, preferredName: "\(base) palette.png"))
        }
        var notes = ["\(palette.count) colour\(palette.count == 1 ? "" : "s"): \(palette.map(\.colour.hex).joined(separator: ", "))."]
        if palette.count < o.colours {
            notes.append("This picture only has \(palette.count) distinct colour\(palette.count == 1 ? "" : "s").")
        }
        if files.isEmpty { notes.append("Nothing saved: the colours are in the result, ready to copy.") }
        return ToolProduct(files: files, notes: notes, text: palette.map(\.colour.hex).joined(separator: "\n"),
                           detail: "k-means in Lab · \(pixels.count) pixels sampled")
    }

    /// A colour picked on screen or typed (or a .txt of them, one per line): every way to write each.
    func colours(in input: URL, job: ToolJob<Options>) throws -> ToolProduct {
        let data: Data
        do { data = try Data(contentsOf: input) } catch { throw ToolFailure.unreadable(input) }
        guard let text = CSV.decode(data)?.text else { throw ToolFailure("“\(input.lastPathComponent)” isn't text.") }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” is empty.") }
        var blocks: [String] = []
        var found: [RGBColour] = []
        for line in lines {
            guard let colour = RGBColour(parsing: line) else {
                throw ToolFailure("“\(line)” isn't a colour FileCaddy can read.",
                                  suggestion: "Use a hex code like #1E90FF, rgb(30, 144, 255) or hsl(210, 100%, 56%).")
            }
            found.append(colour)
            blocks.append(([colour.hex] + colour.describe().dropFirst().map { "  " + $0 }).joined(separator: "\n"))
        }
        let report = blocks.joined(separator: "\n\n")
        var files: [ProducedFile] = []
        // A typed or picked colour is shown, not saved; a dropped list gets a report file too.
        if !WebLinks.isTyped(input) && input.pathExtension.lowercased() != Self.typedExtension {
            files.append(try Self.save(report + "\n", ext: "txt", name: "\(input.deletingPathExtension().lastPathComponent) colours", job: job))
        }
        let notes = found.count == 1 ? ["\(found[0].hex) · \(found[0].cssRGB) · \(found[0].cssHSL)"] : ["Converted \(found.count) colours."]
        return ToolProduct(files: files, notes: notes, text: report, detail: "sRGB")
    }

    static func save(_ text: String, ext: String, name: String, job: ToolJob<Options>) throws -> ProducedFile {
        let url = job.scratchFile(ext: ext)
        do { try Data(text.utf8).write(to: url) } catch {
            throw ToolFailure("Couldn't write the \(ext.uppercased()) file.", suggestion: "Check your disk has free space.")
        }
        return ProducedFile(url: url, preferredName: "\(name).\(ext)")
    }

    /// The picture's pixels in sRGB (un-premultiplied), skipping nearly transparent ones if asked.
    static func pixels(of image: CGImage, ignoreTransparent: Bool) throws -> [RGBColour] {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else {
            throw ToolFailure("Not enough memory to read this picture.")
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var out: [RGBColour] = []
        out.reserveCapacity(w * h)
        for i in 0..<(w * h) {
            let a = Int(bytes[i * 4 + 3])
            if a < 128 && ignoreTransparent { continue }
            if a == 0 { continue }
            func channel(_ v: UInt8) -> Int { min(255, (Int(v) * 255 + a / 2) / a) }
            out.append(RGBColour(r: channel(bytes[i * 4]), g: channel(bytes[i * 4 + 1]), b: channel(bytes[i * 4 + 2])))
        }
        return out
    }

    /// One equal column per colour, most used first, with its hex code and share written on it in
    /// black or white, whichever reads better.
    static func swatch(_ palette: [PaletteEntry]) throws -> CGImage {
        let column = 200, height = 300
        let width = column * palette.count
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ToolFailure("Couldn't draw the swatch.")
        }
        for (i, entry) in palette.enumerated() {
            let c = entry.colour
            ctx.setFillColor(ImageToolSupport.srgb(CGFloat(c.r) / 255, CGFloat(c.g) / 255, CGFloat(c.b) / 255))
            ctx.fill(CGRect(x: i * column, y: 0, width: column, height: height))
            let t = c.readableText
            let ink = ImageToolSupport.srgb(CGFloat(t.r) / 255, CGFloat(t.g) / 255, CGFloat(t.b) / 255)
            let hex = PDFPageOverlay.line(c.hex, fontSize: 26, color: ink)
            let hm = PDFPageOverlay.metrics(hex)
            PDFPageOverlay.draw(hex, at: CGPoint(x: CGFloat(i * column) + (CGFloat(column) - hm.width) / 2, y: 40), in: ctx)
            let share = PDFPageOverlay.line(ColourPalette.percent(entry.share), fontSize: 18, color: ink)
            let sm = PDFPageOverlay.metrics(share)
            PDFPageOverlay.draw(share, at: CGPoint(x: CGFloat(i * column) + (CGFloat(column) - sm.width) / 2, y: 16), in: ctx)
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw the swatch.") }
        return image
    }
}
