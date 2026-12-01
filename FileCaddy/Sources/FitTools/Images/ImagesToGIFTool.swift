import CoreGraphics
import Foundation
import FitCore
import ImageIO

/// Images to GIF: many images, in the order they were added, become one animated GIF.
/// Uses the Video to GIF writer; with a size cap it shrinks the frames, then the colours, until it fits.
public struct ImagesToGIFTool: FileTool {
    public struct Options: ToolOptions {
        /// Seconds each image stays on screen.
        public var frameDelay: Double = 0.5
        /// Loop forever; off plays it once.
        public var loop: Bool = true
        /// Width of the GIF at most, in pixels (never enlarged).
        public var maxWidth: Int = 800
        /// Optional size target ("discord", "5MB"): the size, then the colours, are reduced until it fits.
        public var fitUnder: String?
        /// Output file name without extension. Empty = named after the first image.
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ delay: Double, _ width: Int) -> Options { var o = Options(); o.frameDelay = delay; o.maxWidth = width; return o }
            var discord = Options(); discord.fitUnder = "discord"
            return [
                ToolPreset("Slideshow", detail: "1 second each, 800 px", make(1, 800)),
                ToolPreset("Quick", detail: "Half a second each, 800 px", make(0.5, 800)),
                ToolPreset("Animation", detail: "10 frames a second, 480 px", make(0.1, 480)),
                ToolPreset("Discord 20 MB", detail: "Fit under Discord's limit", discord),
            ]
        }
    }

    /// GIFs this long stop being a sensible file; the frames would be better as a video.
    static let maxFrames = 600

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "images-to-gif",
        name: "Images to GIF",
        summary: "Turn a set of images into one animated GIF, in the order you add them.",
        categories: [.images],
        accepts: [.image],
        mode: .combine,
        keywords: ["gif", "animated", "animation", "slideshow", "frames", "flipbook", "png to gif", "jpg to gif", "loop"],
        pickerRank: 45
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let inputs = job.inputs
        guard inputs.count >= 2 else {
            throw ToolFailure("Images to GIF needs at least two images.", suggestion: "Add more images; each becomes one frame.")
        }
        guard inputs.count <= Self.maxFrames else {
            throw ToolFailure("That's \(inputs.count) images; a GIF can have at most \(Self.maxFrames) here.",
                              suggestion: "Use fewer images, or make a video instead.")
        }
        guard o.frameDelay >= 0.02 && o.frameDelay <= 60 else {
            throw ToolFailure("Each image must show for between 0.02 and 60 seconds.")
        }
        guard o.maxWidth >= 16 && o.maxWidth <= 4_000 else {
            throw ToolFailure("The GIF width must be between 16 and 4000 pixels.")
        }

        // The canvas takes the first image's shape; other shapes are fitted inside it on white.
        guard let first = ImageIOSupport.pixelSize(inputs[0]), first.width > 0, first.height > 0 else {
            throw ToolFailure.unreadable(inputs[0])
        }
        let aspect = Double(first.height) / Double(first.width)
        let width = min(o.maxWidth, first.width)

        let fileName: String = {
            let name = o.outputName.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return OutputNaming.sanitize(name) + ".gif" }
            let isGIF = inputs[0].pathExtension.lowercased() == "gif"
            return OutputNaming.fileName(for: inputs[0], suffix: isGIF ? "-animated" : "", ext: "gif")
        }()
        let output = job.output(named: fileName)
        func describe(_ w: Int, colours: Int?) -> String {
            let h = max(1, Int((Double(w) * aspect).rounded()))
            var s = "\(inputs.count) frames · \(w)×\(h) · \(Self.seconds(o.frameDelay)) each"
            if let colours { s += " · \(colours) colours" }
            return s
        }

        guard let targetText = o.fitUnder, !targetText.trimmingCharacters(in: .whitespaces).isEmpty else {
            try await Self.render(inputs, to: output, width: width, aspect: aspect, delay: o.frameDelay, loop: o.loop,
                                  levels: nil, progress: job.progress)
            return ToolProduct(file: output, notes: [describe(width, colours: nil)])
        }

        guard let target = SizeTargets.resolve(targetText) else {
            throw ToolFailure("“\(targetText)” isn't a size.", suggestion: "Use a size like 5MB, or a preset like discord.")
        }
        // First the size: largest width that fits, from the original images each time.
        let maxAttempts = 4
        let passes = PassProgress(passes: maxAttempts + 2, sink: job.progress)
        let minWidth = Double(min(120, width))
        let outcome = try await FitUnderSearch.run(
            limit: target.budget, range: minWidth...Double(width), initialGuess: Double(width),
            maxAttempts: maxAttempts, closeEnough: 0.8
        ) { w in
            let attempt = job.scratchFile(ext: "gif")
            try await Self.render(inputs, to: attempt, width: Int(w.rounded()), aspect: aspect, delay: o.frameDelay, loop: o.loop,
                                  levels: nil, progress: passes.sinkForCurrentPass)
            passes.nextPass()
            return FitCandidate(url: attempt, parameter: w)
        }
        var best = outcome.best
        var fits = outcome.fits
        var colours: Int?

        // Then the colours: fewer distinct colours compress much better in a GIF.
        if !fits {
            let w = Int(best.parameter.rounded())
            for levels in [6, 4] {
                let attempt = job.scratchFile(ext: "gif")
                try await Self.render(inputs, to: attempt, width: w, aspect: aspect, delay: o.frameDelay, loop: o.loop,
                                      levels: levels, progress: passes.sinkForCurrentPass)
                passes.nextPass()
                let bytes = ByteSize.of(attempt)
                if bytes < best.bytes {
                    try? FileManager.default.removeItem(at: best.url)
                    best = FitCandidate(url: attempt, bytes: bytes, parameter: best.parameter)
                    colours = levels * levels * levels
                } else {
                    try? FileManager.default.removeItem(at: attempt)
                }
                if bytes <= target.budget { fits = true; break }
            }
        }

        try FileManager.default.moveItem(at: best.url, to: output)
        var notes = [describe(Int(best.parameter.rounded()), colours: colours)]
        if !fits {
            notes.append("Couldn't get under \(target.label): the smallest was \(ByteSize.format(best.bytes)). Try fewer images.")
        }
        return ToolProduct(file: output, notes: notes)
    }

    static func seconds(_ s: Double) -> String {
        abs(s - s.rounded()) < 0.001 ? "\(Int(s.rounded())) s" : String(format: "%g s", s)
    }

    /// Writes the GIF: each image fitted onto a `width`-wide canvas, optionally posterized to
    /// `levels` steps per channel (fewer colours, smaller file).
    static func render(_ inputs: [URL], to url: URL, width: Int, aspect: Double, delay: Double, loop: Bool,
                       levels: Int?, progress: ProgressSink) async throws {
        let height = max(1, Int((Double(width) * aspect).rounded()))
        let writer = try GIFWriter(url: url, frames: inputs.count, loop: loop)
        for (i, input) in inputs.enumerated() {
            try Task.checkCancellation()
            let loaded = try ImageIOSupport.load(input, maxPixelSize: max(width, height) * 2)
            guard let frame = canvas(loaded.image, width: width, height: height, levels: levels) else {
                throw ToolFailure("Couldn't draw “\(input.lastPathComponent)” into the GIF.")
            }
            writer.add(frame, delay: delay)
            progress(Double(i + 1) / Double(inputs.count) * 0.95)
        }
        try writer.finish()
        progress(1)
    }

    /// The image scaled to fit inside width×height, centred on white.
    static func canvas(_ image: CGImage, width: Int, height: Int, levels: Int?) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let scale = min(Double(width) / Double(image.width), Double(height) / Double(image.height))
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: (Double(width) - w) / 2, y: (Double(height) - h) / 2, width: w, height: h))

        if let levels, levels >= 2, let data = ctx.data {
            let step = 255.0 / Double(levels - 1)
            var table = [UInt8](repeating: 0, count: 256)
            for v in 0..<256 { table[v] = UInt8(min(255, (Double(v) / step).rounded() * step)) }
            let buffer = data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * height)
            for y in 0..<height {
                let row = y * ctx.bytesPerRow
                for x in 0..<width {
                    let o = row + x * 4
                    buffer[o] = table[Int(buffer[o])]
                    buffer[o + 1] = table[Int(buffer[o + 1])]
                    buffer[o + 2] = table[Int(buffer[o + 2])]
                }
            }
        }
        return ctx.makeImage()
    }
}
