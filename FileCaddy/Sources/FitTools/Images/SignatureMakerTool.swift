import CoreGraphics
import Foundation
import FitCore

/// Signature Maker: a photo or scan of a signature on paper becomes a clean signature with a
/// transparent background, cropped to the ink, in black, blue or its own colour, and optionally
/// fitted to a form's upload size and file-size limit. The lighting is evened out, the ink found
/// with Otsu's threshold, given soft edges and cleared of specks (`SignatureInk` in FitCore).
///
/// Vision's foreground mask isn't used: it looks for objects, and lifts the whole sheet of paper
/// rather than thin pen strokes. The PNG can be used straight away in Sign PDF (its Signature option).
public struct SignatureMakerTool: FileTool {
    public struct Options: ToolOptions {
        /// "black", "blue" or "keep" (the ink's own colour).
        public var ink: String = "black"
        /// Canvas size in pixels; 0 and 0 keeps the cropped ink's own size, one of them scales to it.
        public var width: Int = 0
        public var height: Int = 0
        /// File-size limit in KB; 0 for none.
        public var maxKB: Int = 0
        /// "png" (transparent) or "jpeg" (on white, for forms that want JPG).
        public var format: String = "png"
        /// 0…1: higher keeps fainter strokes (pencil, light pen), lower drops more of the paper.
        public var strength: Double = 0.5
        /// Clear dust and paper grain.
        public var removeSpecks: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var blue = Options(); blue.ink = "blue"
            var form = Options(); form.width = 140; form.height = 60; form.maxKB = 20; form.format = "jpeg"
            var wide = Options(); wide.width = 300; wide.height = 100
            var keep = Options(); keep.ink = "keep"
            var faint = Options(); faint.strength = 0.75
            return [
                ToolPreset("Transparent PNG", detail: "Black ink, cropped, no background", Options()),
                ToolPreset("Blue ink", detail: "Transparent, in pen blue", blue),
                ToolPreset("Form upload 140×60", detail: "JPG on white, under 20 KB", form),
                ToolPreset("Wide 300×100", detail: "Transparent PNG at 300×100 px", wide),
                ToolPreset("Keep ink colour", detail: "The pen's own colour", keep),
                ToolPreset("Faint or pencil", detail: "Keeps lighter strokes", faint),
            ]
        }
    }

    /// Photos are read at most this big: plenty for a signature, and quick.
    static let maxSide = 2_400

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "signature-maker",
        name: "Signature Maker",
        summary: "Turn a photo of your signature on paper into a clean, transparent PNG, sized for forms if you like.",
        categories: [.images],
        accepts: [.image],
        keywords: ["signature", "signature generator", "signature resize", "transparent signature", "sign", "e-signature",
                   "remove background", "ink", "scan signature", "signature png", "form upload", "20 kb"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let ink = o.ink.lowercased()
        guard ["black", "blue", "keep"].contains(ink) else {
            throw ToolFailure("“\(o.ink)” isn't an ink colour.", suggestion: "Use black, blue or keep.")
        }
        let format: ImageFormat
        switch o.format.lowercased() {
        case "png": format = .png
        case "jpeg", "jpg": format = .jpeg
        default: throw ToolFailure("“\(o.format)” isn't a format Signature Maker saves.", suggestion: "Use png or jpeg.")
        }
        guard (0...4_000).contains(o.width), (0...4_000).contains(o.height) else {
            throw ToolFailure("The width and height must be between 0 and 4000 pixels.")
        }
        guard o.maxKB >= 0 else { throw ToolFailure("The file-size limit can't be negative.") }

        let loaded = try ImageIOSupport.load(input, maxPixelSize: Self.maxSide)
        let w = loaded.image.width, h = loaded.image.height
        guard w >= 16, h >= 16 else { throw ToolSkip("“\(name)” is too small to find a signature in.") }
        let rgba = try Self.rgba(loaded.image)
        job.progress(0.2)

        // Brightness (transparent parts count as white paper), lighting evened out, ink found.
        var brightness = [UInt8](repeating: 255, count: w * h)
        for i in 0..<(w * h) {
            let a = Int(rgba[i * 4 + 3])
            let r = Int(rgba[i * 4]), g = Int(rgba[i * 4 + 1]), b = Int(rgba[i * 4 + 2])
            // Premultiplied over white: c + (255 − a).
            let luma = (299 * r + 587 * g + 114 * b) / 1_000 + (255 - a)
            brightness[i] = UInt8(min(255, luma))
        }
        let even = SignatureInk.evenLighting(brightness, width: w, height: h)
        let threshold = SignatureInk.threshold(for: even, strength: o.strength)
        var alpha = SignatureInk.alpha(brightness: even, threshold: threshold)
        var specks = 0
        if o.removeSpecks {
            specks = SignatureInk.removeSpecks(&alpha, width: w, height: h, minArea: max(4, w * h / 250_000))
        }
        job.progress(0.5)
        guard let box = SignatureInk.bounds(alpha, width: w, height: h) else {
            throw ToolSkip("No signature was found in “\(name)”: it looks like blank paper. Try a closer, sharper photo, or raise Strength.")
        }
        let coverage = Double(alpha.reduce(0) { $0 + ($1 > 127 ? 1 : 0) }) / Double(w * h)
        var notes: [String] = []
        if coverage > 0.35 {
            notes.append("Over a third of the picture came out as ink. If it looks wrong, photograph the signature on plain white paper in even light, or lower Strength.")
        }

        // Crop to the ink with a little room around it, and colour it.
        let pad = max(2, max(box.width, box.height) * 3 / 100)
        let x0 = max(0, box.x - pad), y0 = max(0, box.y - pad)
        let x1 = min(w, box.x + box.width + pad), y1 = min(h, box.y + box.height + pad)
        let cw = x1 - x0, ch = y1 - y0
        var pixels = [UInt8](repeating: 0, count: cw * ch * 4)
        let fixed: (Int, Int, Int)? = ink == "black" ? (0, 0, 0) : ink == "blue" ? (16, 52, 140) : nil
        for y in 0..<ch {
            for x in 0..<cw {
                let src = (y0 + y) * w + (x0 + x)
                let a = Int(alpha[src])
                guard a > 0 else { continue }
                var r: Int, g: Int, b: Int
                if let fixed {
                    (r, g, b) = fixed
                } else {
                    // The pen's own colour, un-premultiplied and darkened to full strength.
                    let sa = max(1, Int(rgba[src * 4 + 3]))
                    r = min(255, Int(rgba[src * 4]) * 255 / sa)
                    g = min(255, Int(rgba[src * 4 + 1]) * 255 / sa)
                    b = min(255, Int(rgba[src * 4 + 2]) * 255 / sa)
                    let peak = max(r, g, b, 1)
                    let scale = min(1.0, 160.0 / Double(peak))
                    r = Int(Double(r) * scale); g = Int(Double(g) * scale); b = Int(Double(b) * scale)
                }
                let at = (y * cw + x) * 4
                pixels[at] = UInt8(r * a / 255)
                pixels[at + 1] = UInt8(g * a / 255)
                pixels[at + 2] = UInt8(b * a / 255)
                pixels[at + 3] = UInt8(a)
            }
        }
        let cropped = try Self.image(pixels, width: cw, height: ch)
        job.progress(0.7)

        // Size for the form, then the file-size limit.
        var canvas = Self.canvasSize(ink: (cw, ch), width: o.width, height: o.height)
        let fixedCanvas = o.width > 0 && o.height > 0
        var quality = 0.92
        let output = job.output(for: input, suffix: "-signature", ext: format.fileExtension)
        var attempt = 0
        while true {
            let image = try Self.place(cropped, inkSize: (cw, ch), canvas: canvas, fixed: fixedCanvas)
            try ImageIOSupport.write(image, to: output, format: format, quality: format.isLossy ? quality : nil)
            let bytes = ByteSize.of(output)
            guard o.maxKB > 0, bytes > Int64(o.maxKB) * 1_000 else { break }
            attempt += 1
            if format == .jpeg && quality > 0.35 {
                quality -= 0.1
            } else if !fixedCanvas && canvas.0 > 60 && canvas.1 > 20 {
                canvas = (max(1, canvas.0 * 85 / 100), max(1, canvas.1 * 85 / 100))
            } else {
                notes.append("Couldn't get it under \(o.maxKB) KB; it's \(ByteSize.format(bytes)). Try JPG, or a smaller size.")
                break
            }
            if attempt > 30 { break }
            try Task.checkCancellation()
        }
        job.progress(1)

        let finalSize = Self.canvasSize(ink: (cw, ch), width: o.width, height: o.height)
        let shown = fixedCanvas ? finalSize : canvas
        notes.insert("Ink lifted off the paper and cropped: \(shown.0) × \(shown.1) px\(format == .png ? ", transparent background" : " on white").", at: 0)
        if specks > 0 { notes.append("Cleared \(specks) speck\(specks == 1 ? "" : "s") of dust.") }
        notes.append("Use it in Sign PDF: choose this file as the Signature.")
        return ToolProduct(file: output, notes: notes, detail: "\(ink == "keep" ? "Own ink colour" : ink.capitalized + " ink") · \(format.title)")
    }

    /// The picture as premultiplied RGBA bytes in sRGB, top row first.
    static func rgba(_ image: CGImage) throws -> [UInt8] {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { throw ToolFailure("Not enough memory to read this picture.") }
        return bytes
    }

    /// Premultiplied RGBA bytes (top row first) as an image.
    static func image(_ pixels: [UInt8], width: Int, height: Int) throws -> CGImage {
        var copy = pixels
        let made: CGImage? = copy.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
        guard let made else { throw ToolFailure("Couldn't build the signature image.") }
        return made
    }

    /// The canvas for the options: both sides given → exactly that; one side → scaled to it; none → the ink's size.
    static func canvasSize(ink: (Int, Int), width: Int, height: Int) -> (Int, Int) {
        switch (width > 0, height > 0) {
        case (true, true): return (width, height)
        case (true, false): return (width, max(1, Int((Double(ink.1) * Double(width) / Double(max(1, ink.0))).rounded())))
        case (false, true): return (max(1, Int((Double(ink.0) * Double(height) / Double(max(1, ink.1))).rounded())), height)
        default: return ink
        }
    }

    /// Draws the cropped signature on a transparent canvas: centred inside a small margin when the
    /// canvas is a fixed form size, else filling it.
    static func place(_ image: CGImage, inkSize: (Int, Int), canvas: (Int, Int), fixed: Bool) throws -> CGImage {
        guard let ctx = CGContext(data: nil, width: canvas.0, height: canvas.1, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ToolFailure("Not enough memory for a \(canvas.0) × \(canvas.1) signature.")
        }
        ctx.interpolationQuality = .high
        let rect: CGRect
        if fixed {
            let margin = max(2, min(canvas.0, canvas.1) / 20)
            let r = SignatureInk.fit(width: inkSize.0, height: inkSize.1, canvasWidth: canvas.0, canvasHeight: canvas.1, margin: margin)
            // `fit` measures from the top; Core Graphics from the bottom.
            rect = CGRect(x: r.x, y: canvas.1 - r.y - r.height, width: r.width, height: r.height)
        } else {
            rect = CGRect(x: 0, y: 0, width: canvas.0, height: canvas.1)
        }
        ctx.draw(image, in: rect)
        guard let out = ctx.makeImage() else { throw ToolFailure("Couldn't draw the signature.") }
        return out
    }
}
