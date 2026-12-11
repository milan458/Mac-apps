import CoreGraphics
import FitCore
import Foundation
import ImageIO
import simd
import Vision

/// Image to SVG: turns a logo, icon or drawing into a scalable SVG. The picture is boiled down to
/// a few flat colours (`Vectorize.quantise`, our own k-means, in FitCore), each colour's shape is
/// traced with Vision's contour detection, and the outlines are simplified (Ramer–Douglas–Peucker)
/// and fitted with smooth Bézier curves before the SVG is written (all in FitCore). Shapes are
/// stacked largest first so neighbouring colours never show a gap. potrace (GPL) isn't used.
public struct ImageToSVGTool: FileTool {
    public struct Options: ToolOptions {
        /// "colour", or "lineart" for black ink only.
        public var style: String = "colour"
        /// How many flat colours (2…32), background included.
        public var colours: Int = 4
        /// "low" (smoothest, smallest file), "medium" or "high" (follows every bump).
        public var detail: String = "medium"
        /// "remove" leaves the background see-through; "keep" draws it.
        public var background: String = "remove"
        /// Curves where the outline is round; off gives straight lines only.
        public var smooth: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var lineArt = Options(); lineArt.style = "lineart"
            var detailed = Options(); detailed.colours = 16; detailed.detail = "high"; detailed.background = "keep"
            return [
                ToolPreset("Logo", detail: "A few flat colours, see-through background", Options()),
                ToolPreset("Black and white line art", detail: "Drawings, signatures and scans", lineArt),
                ToolPreset("Detailed", detail: "16 colours, more shapes", detailed),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "image-to-svg",
        name: "Image to SVG",
        summary: "Turn a logo, icon or drawing into a scalable SVG with clean shapes in a few colours.",
        categories: [.images],
        accepts: [.image],
        keywords: ["svg", "png to svg", "image to svg", "jpg to svg", "vectorize", "vectorise", "vector", "trace", "image trace",
                   "logo", "convert to vector", "scalable", "line art", "cricut"],
        pickerRank: 58,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let style = o.style.lowercased()
        guard ["colour", "color", "lineart"].contains(style) else {
            throw ToolFailure("“\(o.style)” isn't a style.", suggestion: "Use colour or lineart.")
        }
        guard (2...32).contains(o.colours) else {
            throw ToolFailure("An SVG here can have 2 to 32 colours.", suggestion: "Pick a number in that range.")
        }
        let background = o.background.lowercased()
        guard ["remove", "keep"].contains(background) else {
            throw ToolFailure("“\(o.background)” isn't a choice for the background.", suggestion: "Use remove or keep.")
        }
        let maxSide: Int
        switch o.detail.lowercased() {
        case "low": maxSide = 1000
        case "medium": maxSide = 1400
        case "high": maxSide = 2000
        default: throw ToolFailure("“\(o.detail)” isn't a level of detail.", suggestion: "Use low, medium or high.")
        }

        let loaded = try ImageIOSupport.load(input, maxPixelSize: maxSide)
        let width = loaded.width, height = loaded.height
        let rgba = try Self.straightRGBA(loaded.image)
        job.progress(0.1)
        try Task.checkCancellation()

        let quantised: Vectorize.Quantised
        var skip: Int?
        if style == "lineart" {
            quantised = Vectorize.blackAndWhite(rgba: rgba, width: width, height: height)
            if background == "remove" { skip = 1 }
        } else {
            quantised = Vectorize.quantise(rgba: rgba, width: width, height: height, colours: o.colours)
            if background == "remove" { skip = quantised.borderColour }
        }
        job.progress(0.3)
        guard let tolerance = Vectorize.tolerance(detail: o.detail, longSide: max(width, height)) else {
            throw ToolFailure("“\(o.detail)” isn't a level of detail.")
        }

        let layers = Vectorize.layers(quantised, skip: skip)
        guard !layers.isEmpty else {
            throw ToolSkip("Nothing to trace: “\(input.lastPathComponent)” is see-through or a single plain colour.")
        }
        var svgLayers: [Vectorize.Layer] = []
        var outlines = 0
        for (n, layer) in layers.enumerated() {
            try Task.checkCancellation()
            let traced = try Self.trace(layer.mask, width: width, height: height, epsilon: tolerance.epsilon,
                                        minArea: tolerance.minArea, smooth: o.smooth)
            outlines += traced.count
            if !traced.path.isEmpty {
                svgLayers.append(Vectorize.Layer(fill: quantised.palette[layer.colour], path: traced.path))
            }
            job.progress(0.3 + Double(n + 1) / Double(layers.count) * 0.65)
        }
        guard !svgLayers.isEmpty else {
            throw ToolSkip("No shapes were big enough to trace in “\(input.lastPathComponent)”. Try the Detailed preset.")
        }
        let svg = Vectorize.svg(width: width, height: height, layers: svgLayers, title: input.deletingPathExtension().lastPathComponent)
        let out = job.output(for: input, suffix: "", ext: "svg")
        do { try Data(svg.utf8).write(to: out) } catch {
            throw ToolFailure("Couldn't save the SVG.", suggestion: "Check the disk has free space.")
        }
        job.progress(1)

        let colourCount = svgLayers.count
        var notes = ["\(colourCount) colour\(colourCount == 1 ? "" : "s"), \(outlines) outline\(outlines == 1 ? "" : "s"), \(width)×\(height)."]
        if max(loaded.image.width, loaded.image.height) < 400 {
            notes.append("The picture is small, so curves follow its pixels. A bigger original gives smoother shapes.")
        }
        if outlines > 4_000 {
            notes.append("That's a lot of shapes, so the SVG is large. Fewer colours or less detail make it lighter.")
        }
        return ToolProduct(file: out, notes: notes, detail: "\(colourCount) colours · Vision contours")
    }

    /// 8-bit RGBA with straight (not premultiplied) alpha, row 0 at the top.
    static func straightRGBA(_ image: CGImage) throws -> [UInt8] {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { throw ToolFailure("Not enough memory to read this picture.") }
        for p in stride(from: 0, to: bytes.count, by: 4) {
            let a = Int(bytes[p + 3])
            guard a > 0 && a < 255 else { continue }
            for c in 0..<3 { bytes[p + c] = UInt8(min(255, Int(bytes[p + c]) * 255 / a)) }
        }
        return bytes
    }

    /// Traces one colour's shape with Vision and returns its outlines as one SVG path. The mask is
    /// drawn black on white with a white margin, so a shape touching the edge still has an outline.
    static func trace(_ mask: [Bool], width: Int, height: Int, epsilon: Double, minArea: Double, smooth: Bool) throws -> (path: String, count: Int) {
        let pad = 2
        let pw = width + 2 * pad, ph = height + 2 * pad
        var grey = [UInt8](repeating: 255, count: pw * ph)
        for y in 0..<height {
            let row = (y + pad) * pw + pad
            for x in 0..<width where mask[y * width + x] { grey[row + x] = 0 }
        }
        guard let provider = CGDataProvider(data: Data(grey) as CFData),
              let image = CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: pw,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw ToolFailure("Not enough memory to trace this picture.")
        }
        let request = VNDetectContoursRequest()
        request.contrastAdjustment = 1
        request.maximumImageDimension = min(max(pw, ph), 4_096)
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ToolFailure("Shape tracing isn't available on this Mac right now.",
                              suggestion: "Try again after restarting FileCaddy. (\(error.localizedDescription))")
        }
        guard let observation = request.results?.first else { return ("", 0) }

        var path = ""
        var count = 0
        func add(_ contour: VNContour) {
            // Vision's points are fractions of the picture from the bottom-left; SVG's are pixels from the top-left.
            let points = contour.normalizedPoints.map { p in
                Vectorize.Point(Double(p.x) * Double(pw) - Double(pad), (1 - Double(p.y)) * Double(ph) - Double(pad))
            }
            let simplified = Vectorize.simplifyClosed(points, epsilon: epsilon)
            if simplified.count >= 3, abs(Vectorize.area(simplified)) >= minArea {
                path += Vectorize.pathData(simplified, smooth: smooth)
                count += 1
            }
            for child in contour.childContours { add(child) }
        }
        for contour in observation.topLevelContours { add(contour) }
        return (path, count)
    }
}
