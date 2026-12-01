import AVFoundation
import CoreGraphics
import Foundation
import FitCore
import ImageIO
import UniformTypeIdentifiers

/// Turn a clip into a looping GIF for tickets, READMEs and chats.
public struct VideoToGIFTool: FileTool {
    public struct Options: ToolOptions {
        public var width: Int = 480
        public var fps: Double = 15
        /// Section to use ("0:03", "12.5"); empty = whole clip.
        public var start: String = ""
        public var end: String = ""
        public var loop: Bool = true
        /// Optional size target ("discord", "5MB"): the width is reduced until it fits.
        public var fitUnder: String?

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ w: Int, _ f: Double) -> Options { var o = Options(); o.width = w; o.fps = f; return o }
            var discord = Options(); discord.fitUnder = "discord"
            return [
                ToolPreset("Small (480 px, 15 fps)", detail: "Chats and tickets", make(480, 15)),
                ToolPreset("Medium (640 px, 15 fps)", detail: "READMEs", make(640, 15)),
                ToolPreset("Large (800 px, 24 fps)", detail: "Smooth, bigger file", make(800, 24)),
                ToolPreset("Choppy & tiny (480 px, 10 fps)", detail: "Smallest", make(480, 10)),
                ToolPreset("Discord 20 MB", detail: "Fit under Discord's limit", discord),
            ]
        }
    }

    /// Hard cap so a long clip can't produce a runaway file (a competitor's GIF job made 70 GB).
    static let maxFrames = 900

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "video-to-gif",
        name: "Video to GIF",
        summary: "Turn a clip into a looping GIF at a sensible size.",
        categories: [.video],
        accepts: [.video],
        keywords: ["gif", "animated", "animation", "loop", "readme"],
        pickerRank: 50,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        guard o.width >= 16 && o.width <= 4_000 else { throw ToolFailure("GIF width must be between 16 and 4000 pixels.") }
        let fps = min(max(o.fps, 1), 50)

        var start = try TrimMediaTool.seconds(o.start, label: "start") ?? 0
        var end = try TrimMediaTool.seconds(o.end, label: "end") ?? source.duration
        start = max(0, start)
        end = min(end, source.duration)
        guard end > start else { throw ToolFailure("The end is before the start.") }

        var notes: [String] = []
        var frameCount = Int(((end - start) * fps).rounded(.down))
        if frameCount > Self.maxFrames {
            frameCount = Self.maxFrames
            end = start + Double(frameCount) / fps
            notes.append("GIF limited to the first \(TimeCode.format(end - start)) (\(Self.maxFrames) frames). Trim the clip or lower the frame rate for more.")
        }
        frameCount = max(1, frameCount)
        let width = min(o.width, Int(video.displaySize.width))
        let output = job.output(for: job.input, suffix: "", ext: "gif")

        guard let targetText = o.fitUnder, !targetText.trimmingCharacters(in: .whitespaces).isEmpty else {
            try await Self.render(source, display: video.displaySize, to: output, width: width, fps: fps, start: start,
                                  frames: frameCount, loop: o.loop, progress: job.progress)
            notes.insert("\(width) px · \(Int(fps)) fps · \(frameCount) frames", at: 0)
            return ToolProduct(file: output, notes: notes)
        }

        guard let target = SizeTargets.resolve(targetText) else {
            throw ToolFailure("“\(targetText)” isn't a size.", suggestion: "Use a size like 5MB, or a preset like discord.")
        }
        let maxAttempts = 4
        let passes = PassProgress(passes: maxAttempts, sink: job.progress)
        let outcome = try await FitUnderSearch.run(
            limit: target.budget, range: Double(min(120, width))...Double(width), initialGuess: Double(width),
            maxAttempts: maxAttempts, closeEnough: 0.8
        ) { w in
            let attempt = job.scratchFile(ext: "gif")
            try await Self.render(source, display: video.displaySize, to: attempt, width: Int(w.rounded()), fps: fps, start: start,
                                  frames: frameCount, loop: o.loop, progress: passes.sinkForCurrentPass)
            passes.nextPass()
            return FitCandidate(url: attempt, parameter: w)
        }
        try FileManager.default.moveItem(at: outcome.best.url, to: output)
        notes.insert("\(Int(outcome.best.parameter.rounded())) px · \(Int(fps)) fps · \(frameCount) frames", at: 0)
        if !outcome.fits {
            notes.append("Couldn't get under \(target.label): the smallest was \(ByteSize.format(outcome.best.bytes)). Try a shorter section or a lower frame rate.")
        }
        return ToolProduct(file: output, notes: notes)
    }

    static func render(_ source: MediaSource, display: CGSize, to url: URL, width: Int, fps: Double, start: Double,
                       frames: Int, loop: Bool, progress: ProgressSink) async throws {
        let height = max(1, Int((Double(width) * Double(display.height) / Double(max(1, display.width))).rounded()))
        let generator = frameGenerator(source, maxSize: CGSize(width: width, height: height),
                                       tolerance: CMTime(seconds: 0.5 / fps, preferredTimescale: 600))
        let writer = try GIFWriter(url: url, frames: frames, loop: loop)
        let delay = 1.0 / fps

        // The destination expects exactly `frames` images, so an unreadable frame repeats the previous one.
        var previous: CGImage?
        for i in 0..<frames {
            try Task.checkCancellation()
            let time = CMTime(seconds: start + Double(i) / fps, preferredTimescale: 600)
            let image: CGImage
            do {
                image = try await generator.image(at: time).image
            } catch {
                guard let previous else {
                    throw ToolFailure("Couldn't read frames from “\(source.url.lastPathComponent)”: \(error.localizedDescription)")
                }
                image = previous
            }
            writer.add(image, delay: delay)
            previous = image
            progress(Double(i + 1) / Double(frames) * 0.95)
        }
        try writer.finish()
        progress(1)
    }

    /// An upright frame grabber (rotation applied), at most `maxSize`, within `tolerance` of each
    /// requested time (`.zero` = the exact frame). Shared with Extract Frames.
    static func frameGenerator(_ source: MediaSource, maxSize: CGSize?, tolerance: CMTime) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: source.asset)
        generator.appliesPreferredTrackTransform = true
        if let maxSize { generator.maximumSize = maxSize }
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        return generator
    }
}

/// Writes an animated GIF frame by frame with ImageIO. Shared by Video to GIF and Images to GIF.
final class GIFWriter {
    private let destination: CGImageDestination

    /// `frames` must be the exact number of images that will be added.
    init(url: URL, frames: Int, loop: Bool) throws {
        try? FileManager.default.removeItem(at: url)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, max(1, frames), nil) else {
            throw ToolFailure("Couldn't create the GIF file.")
        }
        destination = dest
        // Loop count 0 = forever; 1 = play once.
        let fileProps: [CFString: Any] = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: loop ? 0 : 1]]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)
    }

    /// Adds one frame shown for `delay` seconds.
    func add(_ image: CGImage, delay: Double) {
        let frameProps: [CFString: Any] = [kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFDelayTime: delay,
            kCGImagePropertyGIFUnclampedDelayTime: delay,
        ]]
        CGImageDestinationAddImage(destination, image, frameProps as CFDictionary)
    }

    func finish() throws {
        guard CGImageDestinationFinalize(destination) else {
            throw ToolFailure("Couldn't write the GIF.")
        }
    }
}
