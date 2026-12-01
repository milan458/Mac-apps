import CoreGraphics
import Foundation
import FitCore

/// Resize Images: by long edge, percentage, fit inside a box, or fill (crop) an exact size.
/// Never upscales unless asked.
public struct ResizeImagesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Longest side becomes `longEdge` pixels.
            case longEdge
            /// Scale by `percent`.
            case percent
            /// Fit inside `width`×`height`, aspect kept.
            case fit
            /// Exactly `width`×`height`, cropped from the centre.
            case fill
        }

        public var mode: Mode = .longEdge
        public var longEdge: Int = 1600
        public var percent: Double = 50
        public var width: Int = 1920
        public var height: Int = 1080
        public var allowUpscale: Bool = false
        public var quality: Double = 0.9
        public var metadata: MetadataPolicy = .keep

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var web = Options(); web.mode = .longEdge; web.longEdge = 1600
            var email = Options(); email.mode = .longEdge; email.longEdge = 1024
            var retina = Options(); retina.mode = .percent; retina.percent = 50
            var hd = Options(); hd.mode = .fit; hd.width = 1920; hd.height = 1080
            var square = Options(); square.mode = .fill; square.width = 1080; square.height = 1080
            var thumb = Options(); thumb.mode = .longEdge; thumb.longEdge = 400
            return [
                ToolPreset("Web 1600", detail: "Long edge 1600 px", web),
                ToolPreset("Email 1024", detail: "Long edge 1024 px", email),
                ToolPreset("Retina 2x", detail: "Half size, for @2x screenshots", retina),
                ToolPreset("Full HD", detail: "Fit inside 1920×1080", hd),
                ToolPreset("Square 1080", detail: "1080×1080, cropped", square),
                ToolPreset("Thumbnail", detail: "Long edge 400 px", thumb),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "resize-images", name: "Resize Images",
                       summary: "Make images a set width, height or percentage.",
                       categories: [.images], accepts: [.image], isFree: true,
                       keywords: ["scale", "dimensions", "pixels", "smaller", "retina", "crop"],
                       pickerRank: 30)
    }

    /// Target size for a source of `w`×`h`, or nil when nothing would change.
    static func targetSize(width w: Int, height h: Int, options o: Options) -> (w: Int, h: Int, crop: Bool)? {
        let sw = Double(w), sh = Double(h)
        var scale: Double
        switch o.mode {
        case .longEdge: scale = Double(max(o.longEdge, 1)) / max(sw, sh)
        case .percent: scale = max(o.percent, 0.1) / 100
        case .fit: scale = min(Double(max(o.width, 1)) / sw, Double(max(o.height, 1)) / sh)
        case .fill:
            let tw = max(o.width, 1), th = max(o.height, 1)
            if !o.allowUpscale && (tw > w || th > h) {
                // Crop to the aspect at the largest size that doesn't upscale.
                let s = min(sw / Double(tw), sh / Double(th))
                let cw = max(1, Int((Double(tw) * s).rounded(.down))), ch = max(1, Int((Double(th) * s).rounded(.down)))
                return (cw == w && ch == h) ? nil : (cw, ch, true)
            }
            return (tw == w && th == h) ? nil : (tw, th, true)
        }
        if !o.allowUpscale { scale = min(scale, 1) }
        let nw = max(1, Int((sw * scale).rounded())), nh = max(1, Int((sh * scale).rounded()))
        return (nw == w && nh == h) ? nil : (nw, nh, false)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let loaded = try ImageIOSupport.load(input)
        guard let t = Self.targetSize(width: loaded.width, height: loaded.height, options: o) else {
            throw ToolSkip("Already \(loaded.width)×\(loaded.height) px or smaller; images aren't enlarged unless you allow it.")
        }
        job.progress(0.4)
        let image: CGImage
        if t.crop {
            guard let ctx = ImageIOSupport.bitmapContext(width: t.w, height: t.h, like: loaded.image) else {
                throw ToolFailure("Not enough memory to resize this image.")
            }
            let s = max(Double(t.w) / Double(loaded.width), Double(t.h) / Double(loaded.height))
            let dw = Double(loaded.width) * s, dh = Double(loaded.height) * s
            ctx.interpolationQuality = .high
            ctx.draw(loaded.image, in: CGRect(x: (Double(t.w) - dw) / 2, y: (Double(t.h) - dh) / 2, width: dw, height: dh))
            guard let made = ctx.makeImage() else { throw ToolFailure("Couldn't resize this image.") }
            image = made
        } else {
            guard let made = ImageIOSupport.resized(loaded.image, width: t.w, height: t.h) else {
                throw ToolFailure("Not enough memory to resize this image.")
            }
            image = made
        }
        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-\(t.w)x\(t.h)", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(image, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        return ToolProduct(file: out, detail: "\(loaded.width)×\(loaded.height) → \(t.w)×\(t.h)")
    }
}
