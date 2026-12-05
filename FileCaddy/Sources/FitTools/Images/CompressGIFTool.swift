import CoreGraphics
import Foundation
import FitCore
import ImageIO
import UniformTypeIdentifiers

/// Compress GIF: re-encodes an animated GIF with our own encoder (`GIFEncoder` in FitCore): one
/// palette for the whole animation, only the pixels that change between frames, tiny changes
/// ignored at higher strengths, optionally fewer frames (each kept frame shows for longer, so it
/// plays as long as before) and a smaller size. With a size limit it narrows the GIF until it fits,
/// then drops frames and colours. ImageIO only reads the original.
public struct CompressGIFTool: FileTool {
    public struct Options: ToolOptions {
        /// "light" (256 colours, every change kept), "balanced" (128) or "strong" (64, small changes ignored).
        public var level: String = "balanced"
        /// Overrides the strength's number of colours (2…256).
        public var colours: Int?
        /// "all", "half" (every other frame) or "third".
        public var frames: String = "all"
        /// Width at most, in pixels; 0 keeps it.
        public var maxWidth: Int = 0
        /// Optional size target ("discord-emoji", "2MB").
        public var fitUnder: String?
        /// Ordered dithering: smoother gradients with few colours, but a bigger file (off by
        /// default, as in gifsicle). Never used when every colour fits in the palette.
        public var dither: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var light = Options(); light.level = "light"
            var strong = Options(); strong.level = "strong"
            var discord = Options(); discord.fitUnder = "discord-emoji"; discord.maxWidth = 128
            var slack = Options(); slack.fitUnder = "slack-emoji"; slack.maxWidth = 128
            var small = Options(); small.level = "strong"; small.frames = "half"; small.maxWidth = 480
            return [
                ToolPreset("Balanced", detail: "Smaller, looks the same", Options()),
                ToolPreset("Light", detail: "All colours, every frame", light),
                ToolPreset("Strong", detail: "Fewer colours, smallest at full size", strong),
                ToolPreset("Small and quick", detail: "480 px, every other frame", small),
                ToolPreset("Discord emoji", detail: "128 px, under 256 KB", discord),
                ToolPreset("Slack emoji", detail: "128 px, under 128 KB", slack),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "compress-gif",
        name: "Compress GIF",
        summary: "Shrink animated GIFs, or fit them under a limit such as a chat app's emoji size.",
        categories: [.images],
        accepts: [.image],
        outputMustBeSmaller: true,
        keywords: ["gif", "animated", "shrink", "smaller", "optimise", "optimize", "emoji", "sticker", "discord", "slack", "reduce"],
        pickerRank: 45,
        maxParallel: 2
    )

    struct Plan {
        var width: Int
        var colours: Int
        var step: Int
        var tolerance: Double
        var dither: Bool
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard input.pathExtension.lowercased() == "gif" else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a GIF. For other images use Compress Images.")
        }
        let source = try GIFSource(url: input)
        let level: (colours: Int, tolerance: Double)
        switch o.level.lowercased() {
        case "light": level = (256, 0)
        case "balanced": level = (128, 6)
        case "strong": level = (64, 16)
        default: throw ToolFailure("“\(o.level)” isn't a strength.", suggestion: "Use light, balanced or strong.")
        }
        if let c = o.colours, !(2...256).contains(c) {
            throw ToolFailure("A GIF can have 2 to 256 colours.", suggestion: "Pick a number in that range, or leave it empty.")
        }
        let step: Int
        switch o.frames.lowercased() {
        case "all": step = 1
        case "half": step = 2
        case "third": step = 3
        default: throw ToolFailure("“\(o.frames)” isn't a choice of frames.", suggestion: "Use all, half or third.")
        }
        guard o.maxWidth == 0 || (16...4_000).contains(o.maxWidth) else {
            throw ToolFailure("The width must be between 16 and 4000 pixels, or 0 to keep it.")
        }
        let fullWidth = o.maxWidth > 0 ? min(o.maxWidth, source.width) : source.width
        var plan = Plan(width: fullWidth, colours: o.colours ?? level.colours, step: source.count > 1 ? step : 1,
                        tolerance: level.tolerance, dither: o.dither)
        let output = job.output(for: input, suffix: "-compressed", ext: "gif")
        var notes: [String] = []

        if let targetText = o.fitUnder, !targetText.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let target = SizeTargets.resolve(targetText) else {
                throw ToolFailure("“\(targetText)” isn't a size.", suggestion: "Use a size like 2MB or 256KB, or a preset like discord-emoji.")
            }
            let maxAttempts = 4
            let passes = PassProgress(passes: maxAttempts + 3, sink: job.progress)
            let minWidth = Double(min(fullWidth, 48))
            let base = plan
            let outcome = try await FitUnderSearch.run(
                limit: target.budget, range: minWidth...Double(fullWidth), initialGuess: Double(fullWidth),
                maxAttempts: maxAttempts, closeEnough: 0.8
            ) { w in
                var p = base
                p.width = Int(w.rounded())
                let attempt = job.scratchFile(ext: "gif")
                try Self.encode(source, plan: p, to: attempt, progress: passes.sinkForCurrentPass)
                passes.nextPass()
                return FitCandidate(url: attempt, parameter: w)
            }
            var best = outcome.best
            var fits = outcome.fits
            plan.width = Int(best.parameter.rounded())
            // Still too big at the smallest width: fewer frames, then fewer colours.
            if !fits {
                let tries: [(step: Int, colours: Int, tolerance: Double)] = [
                    (plan.step * 2, plan.colours, max(plan.tolerance, 16)),
                    (plan.step * 2, min(plan.colours, 48), 24),
                    (plan.step * 3, min(plan.colours, 24), 32),
                ]
                for t in tries {
                    var p = plan
                    p.step = source.count > 1 ? t.step : 1
                    p.colours = t.colours
                    p.tolerance = t.tolerance
                    let attempt = job.scratchFile(ext: "gif")
                    try Self.encode(source, plan: p, to: attempt, progress: passes.sinkForCurrentPass)
                    passes.nextPass()
                    let bytes = ByteSize.of(attempt)
                    if bytes < best.bytes {
                        try? FileManager.default.removeItem(at: best.url)
                        best = FitCandidate(url: attempt, bytes: bytes, parameter: best.parameter)
                        plan = p
                    } else {
                        try? FileManager.default.removeItem(at: attempt)
                    }
                    if bytes <= target.budget { fits = true; break }
                }
            }
            try FileManager.default.moveItem(at: best.url, to: output)
            if !fits {
                notes.append("Couldn't get under \(target.label): the smallest was \(ByteSize.format(best.bytes)). Try a shorter GIF.")
            }
        } else {
            try Self.encode(source, plan: plan, to: output, progress: job.progress)
        }

        let height = Self.height(for: plan.width, source: source)
        let kept = GIFTiming.keepEvery(plan.step, delays: source.delays).count
        var summary = "\(plan.width)×\(height) · \(min(plan.colours, 255)) colours"
        if source.count > 1 { summary += " · \(kept == source.count ? "\(kept)" : "\(kept) of \(source.count)") frames" }
        notes.insert(summary, at: 0)
        return ToolProduct(file: output, notes: notes, detail: summary)
    }

    static func height(for width: Int, source: GIFSource) -> Int {
        max(1, Int((Double(width) * Double(source.height) / Double(max(1, source.width))).rounded()))
    }

    /// Two passes over the frames: count the colours to choose the palette, then encode.
    static func encode(_ source: GIFSource, plan: Plan, to url: URL, progress: ProgressSink) throws {
        let width = max(1, plan.width)
        let height = Self.height(for: width, source: source)
        let kept = GIFTiming.keepEvery(plan.step, delays: source.delays)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else {
            throw ToolFailure("Not enough memory to compress this GIF.")
        }
        ctx.interpolationQuality = .high
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let byteCount = ctx.bytesPerRow * height
        let pixels = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: byteCount), count: byteCount)
        func draw(_ index: Int) throws {
            guard let frame = source.frame(index) else {
                throw ToolFailure("Frame \(index + 1) of this GIF couldn't be read.", suggestion: "The GIF may be damaged; check it plays in Preview.")
            }
            ctx.clear(rect)
            ctx.draw(frame, in: rect)
        }

        var histogram = GIFPalette.Histogram()
        let sampleStep = max(1, Int((Double(width * height * kept.count) / 3_000_000).squareRoot().rounded(.up)))
        for (i, k) in kept.enumerated() {
            try Task.checkCancellation()
            try draw(k.index)
            histogram.add(rgba: pixels, width: width, height: height, bytesPerRow: ctx.bytesPerRow, step: sampleStep)
            progress(Double(i + 1) / Double(kept.count) * 0.3)
        }
        var settings = GIFEncoder.Settings()
        settings.dither = plan.dither && histogram.colourCount > plan.colours
        settings.tolerance = plan.tolerance
        settings.loopCount = source.loopCount
        settings.transparency = histogram.sawTransparency
        let encoder = GIFEncoder(width: width, height: height, palette: histogram.palette(maxColours: plan.colours), settings: settings)
        for (i, k) in kept.enumerated() {
            try Task.checkCancellation()
            try draw(k.index)
            encoder.add(rgba: pixels, bytesPerRow: ctx.bytesPerRow, delay: k.delay)
            progress(0.3 + Double(i + 1) / Double(kept.count) * 0.68)
        }
        do {
            try encoder.finish().write(to: url)
        } catch {
            throw ToolFailure("Couldn't write the compressed GIF.", suggestion: "Check the disk has free space.")
        }
        progress(1)
    }
}

/// An animated GIF opened with ImageIO: its frames (whole, as they show), timings and loop count.
struct GIFSource {
    let source: CGImageSource
    let count: Int
    let width: Int
    let height: Int
    /// Seconds each frame shows.
    let delays: [Double]
    /// 0 = forever, nil = plays once.
    let loopCount: Int?

    init(url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            throw ToolFailure.unreadable(url)
        }
        guard (CGImageSourceGetType(source) as String?) == UTType.gif.identifier else {
            throw ToolFailure("“\(url.lastPathComponent)” isn't really a GIF.", suggestion: "For other images use Compress Images.")
        }
        self.source = source
        count = CGImageSourceGetCount(source)
        let first = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        var w = (first[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        var h = (first[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        if w <= 0 || h <= 0, let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            w = image.width
            h = image.height
        }
        guard w > 0, h > 0 else { throw ToolFailure.unreadable(url) }
        width = w
        height = h
        var delays: [Double] = []
        for i in 0..<count {
            let props = (CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]) ?? [:]
            let gif = (props[kCGImagePropertyGIFDictionary] as? [CFString: Any]) ?? [:]
            let unclamped = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ?? 0
            let clamped = (gif[kCGImagePropertyGIFDelayTime] as? NSNumber)?.doubleValue ?? 0
            // Browsers show frames under 0.02 s for 0.1 s, so do the same.
            let d = unclamped >= 0.02 ? unclamped : (clamped >= 0.02 ? clamped : 0.1)
            delays.append(d)
        }
        self.delays = delays
        let file = (CGImageSourceCopyProperties(source, nil) as? [CFString: Any]) ?? [:]
        let gif = (file[kCGImagePropertyGIFDictionary] as? [CFString: Any]) ?? [:]
        if let loops = (gif[kCGImagePropertyGIFLoopCount] as? NSNumber)?.intValue {
            loopCount = loops
        } else {
            loopCount = count > 1 ? 0 : nil
        }
    }

    func frame(_ index: Int) -> CGImage? {
        CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary)
    }
}
