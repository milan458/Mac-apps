import CoreGraphics
import Foundation
import FitCore

/// Frame & Beautify Images: the "screenshot beautifier" look and other frames, on many images at
/// once: padding on a colour or gradient backdrop with a soft shadow, rounded corners (transparent
/// in a PNG), a border, or a Polaroid-style frame. Core Graphics only.
public struct BeautifyImagesTool: FileTool {
    public struct Options: ToolOptions {
        /// "gradient", "color" or "none" (transparent).
        public var background: String = "gradient"
        /// Backdrop colour for "color".
        public var color: String = "#F2F2F7"
        /// Gradient colours, top-left to bottom-right.
        public var gradientFrom: String = "#6366F1"
        public var gradientTo: String = "#EC4899"
        /// Space around the picture, as a percentage of its shorter side.
        public var padding: Int = 8
        /// Corner radius, as a percentage of the shorter side.
        public var cornerRadius: Int = 3
        /// Border width, as a percentage of the shorter side (0 = none).
        public var borderWidth: Int = 0
        public var borderColor: String = "#FFFFFF"
        /// A deeper bottom edge, as a percentage of the shorter side (a Polaroid's is about 20).
        public var bottomBorder: Int = 0
        public var shadow: Bool = true
        /// "png" (keeps transparent corners) or "jpeg".
        public var format: String = "png"
        public var metadata: MetadataPolicy = .keep
        public var quality: Double = 0.92

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var rounded = Options(); rounded.background = "none"; rounded.padding = 0; rounded.cornerRadius = 4; rounded.shadow = false
            var white = Options(); white.background = "none"; white.padding = 0; white.cornerRadius = 0; white.shadow = false
            white.borderWidth = 3; white.borderColor = "#FFFFFF"; white.format = "jpeg"
            var polaroid = Options(); polaroid.background = "none"; polaroid.padding = 4; polaroid.cornerRadius = 0
            polaroid.borderWidth = 5; polaroid.bottomBorder = 20; polaroid.borderColor = "#FBFBF8"
            var plain = Options(); plain.background = "color"; plain.color = "#F2F2F7"; plain.padding = 6
            return [
                ToolPreset("Screenshot on gradient", detail: "Padding, rounded corners and a shadow", Options()),
                ToolPreset("Rounded corners", detail: "Transparent PNG", rounded),
                ToolPreset("White border", detail: "A plain white frame", white),
                ToolPreset("Polaroid", detail: "White frame, deeper at the bottom", polaroid),
                ToolPreset("Light backdrop", detail: "For docs and slides", plain),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "beautify-images",
        name: "Frame & Beautify Images",
        summary: "Add a border, rounded corners or a gradient backdrop with a shadow to screenshots and photos.",
        categories: [.images],
        accepts: [.image],
        keywords: ["border", "add border to image", "frame", "rounded corners", "round corners", "screenshot beautifier",
                   "backdrop", "background", "shadow", "polaroid", "padding", "mockup", "pretty screenshot"],
        pickerRank: 58
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let background = o.background.lowercased()
        guard ["gradient", "color", "none"].contains(background) else {
            throw ToolFailure("“\(o.background)” isn't a backdrop.", suggestion: "Use gradient, color or none.")
        }
        let format: ImageFormat
        switch o.format.lowercased() {
        case "png": format = .png
        case "jpeg", "jpg": format = .jpeg
        default: throw ToolFailure("“\(o.format)” isn't a format this tool saves.", suggestion: "Use png or jpeg.")
        }
        let loaded = try ImageIOSupport.load(input)
        job.progress(0.3)
        let rendered = try Self.render(loaded.image, options: o, background: background)
        job.progress(0.8)

        let out = job.output(for: input, suffix: "-framed", ext: format.fileExtension)
        var notes: [String] = []
        if format == .jpeg && (background == "none" && (o.cornerRadius > 0 || o.padding > 0)) {
            notes.append("JPG has no transparency, so the see-through parts are white. Choose PNG to keep them clear.")
        }
        try ImageIOSupport.write(rendered, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        return ToolProduct(file: out, notes: notes, detail: "\(rendered.width)×\(rendered.height) · \(format.title)")
    }

    static func clampPercent(_ v: Int, _ most: Int) -> Double { Double(min(max(v, 0), most)) / 100 }

    static func render(_ image: CGImage, options o: Options, background: String) throws -> CGImage {
        let layout = BeautifyLayout.layout(width: image.width, height: image.height, padding: clampPercent(o.padding, 50),
                                           border: clampPercent(o.borderWidth, 30), bottomBorder: clampPercent(o.bottomBorder, 60))
        let W = layout.canvasWidth, H = layout.canvasHeight
        guard W <= 30_000, H <= 30_000, let ctx = ImageIOSupport.bitmapContext(width: W, height: H, like: image) else {
            throw ToolFailure("Not enough memory to frame this image.", suggestion: "Try less padding, or a smaller image.")
        }
        let short = CGFloat(min(image.width, image.height))
        func cg(_ r: VideoLayout.Rect) -> CGRect {
            CGRect(x: r.x, y: Double(H) - r.y - r.height, width: r.width, height: r.height)
        }
        let canvas = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.clear(canvas)
        switch background {
        case "color":
            ctx.setFillColor(ImageToolSupport.color(from: o.color) ?? ImageToolSupport.srgb(0.95, 0.95, 0.97))
            ctx.fill(canvas)
        case "gradient":
            let from = ImageToolSupport.color(from: o.gradientFrom) ?? ImageToolSupport.srgb(0.39, 0.4, 0.95)
            let to = ImageToolSupport.color(from: o.gradientTo) ?? ImageToolSupport.srgb(0.93, 0.28, 0.6)
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [from, to] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        default:
            break
        }

        let framed = cg(layout.framed)
        let picture = cg(layout.image)
        let radius = short * CGFloat(clampPercent(o.cornerRadius, 50))
        let border = framed.minX < picture.minX - 0.5 || framed.maxY > picture.maxY + 0.5
        let outerRadius = min(radius + (border ? picture.minX - framed.minX : 0), min(framed.width, framed.height) / 2)
        let outer = CGPath(roundedRect: framed, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil)
        let innerRadius = min(radius, min(picture.width, picture.height) / 2)
        let inner = CGPath(roundedRect: picture, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil)

        if o.shadow {
            ctx.saveGState()
            let blur = max(4, short * 0.035)
            ctx.setShadow(offset: CGSize(width: 0, height: -blur * 0.35), blur: blur, color: ImageToolSupport.srgb(0, 0, 0, alpha: 0.38))
            ctx.addPath(outer)
            ctx.setFillColor(border ? (ImageToolSupport.color(from: o.borderColor) ?? ImageToolSupport.srgb(1, 1, 1)) : ImageToolSupport.srgb(0, 0, 0))
            ctx.fillPath()
            ctx.restoreGState()
        }
        if border {
            ctx.addPath(outer)
            ctx.setFillColor(ImageToolSupport.color(from: o.borderColor) ?? ImageToolSupport.srgb(1, 1, 1))
            ctx.fillPath()
        }
        ctx.saveGState()
        ctx.addPath(inner)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(image, in: picture)
        ctx.restoreGState()
        guard let out = ctx.makeImage() else { throw ToolFailure("Couldn't frame this image.") }
        return out
    }
}
