import CoreGraphics
import FitCore
import Foundation
import ImageIO

/// Edit GIF: crop, resize, speed up or slow down, reverse or boomerang an animated GIF, split it
/// into PNG frames, or turn an animated WebP or PNG into a GIF. ImageIO reads the frames (as they
/// show, each one whole); the GIF is written by our own encoder (`GIFEncoder`, the one Compress
/// GIF uses) with one palette for the whole animation; the timing comes from `AnimationEdits`.
public struct EditGIFTool: FileTool {
    public struct Options: ToolOptions {
        /// "none", "trim" (cut plain borders), "1:1", "16:9", "9:16", "4:5" or "4:3" from the middle.
        public var crop: String = "none"
        /// Width at most, in pixels; 0 keeps it.
        public var maxWidth: Int = 0
        /// 0.25 (four times slower) to 4 (four times faster).
        public var speed: Double = 1
        /// "forward", "reverse" or "boomerang".
        public var direction: String = "forward"
        /// "gif", or "frames" for a folder of PNGs.
        public var output: String = "gif"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var crop = Options(); crop.crop = "1:1"
            var resize = Options(); resize.maxWidth = 480
            var fast = Options(); fast.speed = 2
            var reverse = Options(); reverse.direction = "reverse"
            var frames = Options(); frames.output = "frames"
            return [
                ToolPreset("Crop", detail: "A square from the middle", crop),
                ToolPreset("Resize to 480 px", detail: "Smaller for chats and posts", resize),
                ToolPreset("2× speed", detail: "Plays twice as fast", fast),
                ToolPreset("Reverse", detail: "Plays backwards", reverse),
                ToolPreset("Split into frames", detail: "Every frame as a PNG", frames),
                ToolPreset("WebP to GIF", detail: "Animated WebP or PNG as a GIF", Options()),
            ]
        }
    }

    static let extensions: Set<String> = ["gif", "webp", "png", "apng"]
    static let crops: Set<String> = ["none", "trim", "1:1", "16:9", "9:16", "4:5", "4:3"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "edit-gif",
        name: "Edit GIF",
        summary: "Crop, resize, speed up, reverse or split a GIF into frames, or turn an animated WebP into a GIF.",
        categories: [.images],
        accepts: [.image],
        keywords: ["gif", "edit gif", "crop gif", "resize gif", "reverse gif", "gif speed", "speed up gif", "slow down gif",
                   "boomerang", "gif splitter", "gif to png", "gif frames", "webp to gif", "apng to gif", "animated webp"],
        pickerRank: 46,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard Self.extensions.contains(input.pathExtension.lowercased()) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a GIF. Edit GIF works on GIFs and animated WebP and PNG files.")
        }
        let crop = o.crop.lowercased()
        guard Self.crops.contains(crop) else {
            throw ToolFailure("“\(o.crop)” isn't a crop.", suggestion: "Use none, trim, 1:1, 16:9, 9:16, 4:5 or 4:3.")
        }
        guard o.maxWidth == 0 || (16...4_000).contains(o.maxWidth) else {
            throw ToolFailure("The width must be between 16 and 4000 pixels, or 0 to keep it.")
        }
        guard (0.25...4).contains(o.speed) else {
            throw ToolFailure("The speed goes from 0.25× (slower) to 4× (faster).")
        }
        guard let direction = AnimationEdits.Direction(rawValue: o.direction.lowercased()) else {
            throw ToolFailure("“\(o.direction)” isn't a direction.", suggestion: "Use forward, reverse or boomerang.")
        }
        let output = o.output.lowercased()
        guard ["gif", "frames"].contains(output) else {
            throw ToolFailure("“\(o.output)” isn't something Edit GIF makes.", suggestion: "Use gif or frames.")
        }

        let source = try AnimationSource(url: input)
        let isGIF = source.isGIF
        if !isGIF && source.count < 2 && output == "gif" {
            throw ToolSkip("“\(input.lastPathComponent)” is a still picture, not an animation. Use Convert Images for still pictures.")
        }
        let changesTiming = abs(o.speed - 1) > 0.001 || direction != .forward
        if isGIF && output == "gif" && crop == "none" && (o.maxWidth == 0 || o.maxWidth >= source.width) && !changesTiming {
            throw ToolSkip("Nothing to change: pick a crop, a smaller width, a speed or a direction.")
        }
        if changesTiming && source.count < 2 {
            throw ToolSkip("“\(input.lastPathComponent)” has only one frame, so there's no speed or direction to change.")
        }

        // The part of each frame to keep (pixels, from the top-left).
        var rect = AnimationEdits.Rect(x: 0, y: 0, width: source.width, height: source.height)
        var notes: [String] = []
        switch crop {
        case "none": break
        case "trim":
            var bounds: AnimationEdits.Rect?
            for i in 0..<source.count {
                try Task.checkCancellation()
                if let frame = source.frame(i) { bounds = AnimationEdits.union(bounds, try Self.contentBounds(frame)) }
                job.progress(Double(i + 1) / Double(source.count) * 0.15)
            }
            guard let bounds else { throw ToolSkip("Every frame is one plain colour, so there's nothing to trim to.") }
            if bounds == rect {
                if !changesTiming && o.maxWidth == 0 && output == "gif" && isGIF {
                    throw ToolSkip("There's no plain border around this GIF to trim.")
                }
                notes.append("There was no plain border to trim.")
            }
            rect = bounds
        default:
            rect = AnimationEdits.centreCrop(width: source.width, height: source.height, aspect: crop) ?? rect
        }
        let size = AnimationEdits.scaled(width: rect.width, height: rect.height, maxWidth: o.maxWidth)
        let canvas = try FrameCanvas(width: size.width, height: size.height, crop: rect, sourceWidth: source.width, sourceHeight: source.height)

        if output == "frames" {
            return try splitFrames(source, canvas: canvas, input: input, job: job)
        }

        let schedule = AnimationEdits.schedule(delays: source.delays, speed: o.speed, direction: direction)
        let out = job.output(for: input, suffix: isGIF ? "-edited" : "", ext: "gif")
        try Self.encode(source, schedule: schedule, canvas: canvas, to: out) { f in job.progress(0.15 + f * 0.85) }
        job.progress(1)

        var summary = "\(size.width)×\(size.height)"
        if source.count > 1 {
            summary += " · \(schedule.count) frame\(schedule.count == 1 ? "" : "s") · \(TimeCode.format(AnimationEdits.duration(schedule)))"
        }
        notes.insert(summary, at: 0)
        if schedule.count < source.count && direction != .boomerang {
            notes.append("Some frames were merged: GIFs can't show a frame for less than 0.02 seconds.")
        }
        if !isGIF { notes.append("GIFs have at most 256 colours, so smooth gradients may look a little banded.") }
        return ToolProduct(file: out, notes: notes, detail: summary)
    }

    /// Every frame, cropped and sized, as numbered PNGs in a folder.
    func splitFrames(_ source: AnimationSource, canvas: FrameCanvas, input: URL, job: ToolJob<Options>) throws -> ToolProduct {
        let base = input.deletingPathExtension().lastPathComponent
        let folder = job.workDirectory.appendingPathComponent("frames-\(UUID().uuidString)", isDirectory: true)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            throw ToolFailure("Couldn't create a folder for the frames.", suggestion: "Check the disk has free space.")
        }
        var written = 0
        for i in 0..<source.count {
            try Task.checkCancellation()
            guard let frame = source.frame(i) else {
                throw ToolFailure("Frame \(i + 1) of “\(input.lastPathComponent)” couldn't be read.", suggestion: "The file may be damaged; check it plays in Preview.")
            }
            canvas.draw(frame)
            guard let image = canvas.context.makeImage() else { throw ToolFailure("Couldn't draw frame \(i + 1).") }
            try ImageIOSupport.write(image, to: folder.appendingPathComponent(AnimationEdits.frameName(i + 1, of: source.count)), format: .png)
            written += 1
            job.progress(0.15 + Double(i + 1) / Double(source.count) * 0.85)
        }
        let timing = source.delays.map { String(format: "%.2f", $0) }
        var notes = ["\(written) frame\(written == 1 ? "" : "s") as PNG, \(canvas.width)×\(canvas.height)."]
        if Set(timing).count == 1, let t = timing.first { notes.append("Each frame shows for \(t) seconds.") }
        return ToolProduct(files: [ProducedFile(url: folder, preferredName: "\(base) frames")], notes: notes, detail: "PNG frames")
    }

    /// Two passes over the frames: count the colours to choose one palette, then encode.
    static func encode(_ source: AnimationSource, schedule: [(index: Int, delay: Double)], canvas: FrameCanvas, to url: URL,
                       progress: ProgressSink) throws {
        let used = Array(Set(schedule.map(\.index))).sorted()
        var histogram = GIFPalette.Histogram()
        let pixels = canvas.pixels
        let sampleStep = max(1, Int((Double(canvas.width * canvas.height * used.count) / 3_000_000).squareRoot().rounded(.up)))
        for (n, index) in used.enumerated() {
            try Task.checkCancellation()
            try canvas.draw(source, index)
            histogram.add(rgba: pixels, width: canvas.width, height: canvas.height, bytesPerRow: canvas.bytesPerRow, step: sampleStep)
            progress(Double(n + 1) / Double(used.count) * 0.3)
        }
        var settings = GIFEncoder.Settings()
        settings.dither = histogram.colourCount > 256
        settings.tolerance = 0
        settings.loopCount = source.loopCount
        settings.transparency = histogram.sawTransparency
        let encoder = GIFEncoder(width: canvas.width, height: canvas.height, palette: histogram.palette(maxColours: 256), settings: settings)
        for (n, step) in schedule.enumerated() {
            try Task.checkCancellation()
            try canvas.draw(source, step.index)
            encoder.add(rgba: pixels, bytesPerRow: canvas.bytesPerRow, delay: step.delay)
            progress(0.3 + Double(n + 1) / Double(schedule.count) * 0.7)
        }
        do {
            try encoder.finish().write(to: url)
        } catch {
            throw ToolFailure("Couldn't save the GIF.", suggestion: "Check the disk has free space.")
        }
    }

    /// The part of a frame that isn't plain border.
    static func contentBounds(_ frame: CGImage) throws -> AnimationEdits.Rect? {
        guard let ctx = CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8, bytesPerRow: frame.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else {
            throw ToolFailure("Not enough memory to read this GIF.")
        }
        ctx.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        let count = frame.width * frame.height * 4
        let buffer = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count)
        return AnimationEdits.contentBounds(rgba: buffer, width: frame.width, height: frame.height, bytesPerRow: frame.width * 4)
    }
}

/// An animated GIF, WebP or PNG opened with ImageIO: its frames, how long each shows, and how
/// often it loops.
struct AnimationSource {
    let source: CGImageSource
    let count: Int
    let width: Int
    let height: Int
    let delays: [Double]
    /// 0 = forever, nil = plays once.
    let loopCount: Int?
    let isGIF: Bool

    init(url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolFailure.unreadable(url)
        }
        self.source = source
        count = CGImageSourceGetCount(source)
        width = first.width
        height = first.height
        isGIF = (CGImageSourceGetType(source) as String?) == "com.compuserve.gif"
        delays = AnimationTiming.normalised((0..<count).map { GIFToVideoTool.delay(source, at: $0) })
        let file = (CGImageSourceCopyProperties(source, nil) as? [CFString: Any]) ?? [:]
        var loops: Int?
        for (dictionary, key) in [(kCGImagePropertyGIFDictionary, kCGImagePropertyGIFLoopCount),
                                  (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPLoopCount),
                                  (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGLoopCount)] {
            if let values = file[dictionary] as? [CFString: Any], let n = (values[key] as? NSNumber)?.intValue { loops = n }
        }
        loopCount = loops ?? (count > 1 ? 0 : nil)
    }

    func frame(_ index: Int) -> CGImage? {
        CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary)
    }
}

/// An RGBA canvas that draws each frame cropped and scaled to the output size.
final class FrameCanvas {
    let context: CGContext
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let pixels: UnsafeBufferPointer<UInt8>
    private let drawRect: CGRect

    init(width: Int, height: Int, crop: AnimationEdits.Rect, sourceWidth: Int, sourceHeight: Int) throws {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else {
            throw ToolFailure("Not enough memory to edit this GIF.", suggestion: "Try a smaller width.")
        }
        ctx.interpolationQuality = .high
        context = ctx
        self.width = width
        self.height = height
        bytesPerRow = ctx.bytesPerRow
        pixels = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * height), count: ctx.bytesPerRow * height)
        // The whole frame, placed so the crop fills the canvas (Core Graphics measures from the bottom).
        let sx = Double(width) / Double(max(1, crop.width)), sy = Double(height) / Double(max(1, crop.height))
        drawRect = CGRect(x: -Double(crop.x) * sx, y: -Double(sourceHeight - crop.y - crop.height) * sy,
                          width: Double(sourceWidth) * sx, height: Double(sourceHeight) * sy)
    }

    func draw(_ frame: CGImage) {
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(frame, in: drawRect)
    }

    func draw(_ source: AnimationSource, _ index: Int) throws {
        guard let frame = source.frame(index) else {
            throw ToolFailure("Frame \(index + 1) couldn't be read.", suggestion: "The file may be damaged; check it plays in Preview.")
        }
        draw(frame)
    }
}
