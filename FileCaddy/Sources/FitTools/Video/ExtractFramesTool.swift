import AVFoundation
import CoreGraphics
import Foundation
import FitCore
import ImageIO

/// Save stills from a video as JPG or PNG: every few seconds, a number spread evenly, or at
/// chosen times ("0:12, 1:03"). Uses the same frame grabber as Video to GIF.
public struct ExtractFramesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// One frame every `every` seconds, starting at the beginning.
            case interval
            /// `count` frames spread evenly through the video.
            case count
            /// Frames at the times listed in `times`.
            case times
        }

        public enum Format: String, Codable, Sendable, CaseIterable {
            case jpeg, png

            var imageFormat: ImageFormat { self == .png ? .png : .jpeg }
        }

        public var mode: Mode = .interval
        /// Seconds between frames.
        public var every: Double = 5
        public var count: Int = 10
        /// "0:12, 1:03, 90".
        public var times: String = ""
        public var format: Format = .jpeg
        public var quality: Double = 0.9
        /// Cap the width in pixels. nil keeps the video's own size.
        public var maxWidth: Int?

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var every10 = Options(); every10.every = 10
            var twelve = Options(); twelve.mode = .count; twelve.count = 12
            var png = Options(); png.mode = .count; png.count = 10; png.format = .png
            return [
                ToolPreset("Every 5 seconds", detail: "JPG stills", Options()),
                ToolPreset("Every 10 seconds", detail: "JPG stills", every10),
                ToolPreset("12 across the video", detail: "For a storyboard or thumbnails", twelve),
                ToolPreset("10 PNGs", detail: "Lossless, spread evenly", png),
            ]
        }
    }

    /// Hard cap so "every 0.1 seconds" on a long film can't fill the disk.
    static let maxFrames = 1_000

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "extract-frames",
        name: "Extract Frames",
        summary: "Save stills from a video as JPG or PNG, every few seconds or at chosen times.",
        categories: [.video],
        accepts: [.video],
        keywords: ["frames", "stills", "screenshot", "thumbnail", "snapshot", "video to jpg", "video to png", "storyboard", "capture"],
        pickerRank: 55,
        maxParallel: 2
    )

    /// Parses "0:12, 1:03 90" into seconds, in the order given (duplicates dropped).
    static func parseTimes(_ text: String) throws -> [Double] {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" || $0 == " " })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else {
            throw ToolFailure("Add the times to save, such as 0:12, 1:03.")
        }
        var out: [Double] = []
        for p in parts {
            guard let t = TimeCode.parse(p) else {
                throw ToolFailure("“\(p)” isn't a time.", suggestion: "Use seconds (75) or minutes:seconds (1:15), separated by commas.")
            }
            if !out.contains(where: { abs($0 - t) < 0.001 }) { out.append(t) }
        }
        return out
    }

    /// The times to grab, in seconds, plus any notes about times that were left out.
    static func frameTimes(_ o: Options, duration: Double) throws -> (times: [Double], notes: [String]) {
        // The very last instant has no frame to show; grab just before it.
        let last = max(0, duration - 0.05)
        switch o.mode {
        case .interval:
            guard o.every >= 0.05 else { throw ToolFailure("The gap between frames must be at least 0.05 seconds.") }
            let n = Int((duration / o.every).rounded(.up))
            if n > maxFrames {
                return ((0..<maxFrames).map { Double($0) * o.every },
                        ["Saved the first \(maxFrames) frames. Choose a longer gap for the whole video."])
            }
            let times = (0..<max(1, n)).map { Double($0) * o.every }.filter { $0 <= last }
            return (times.isEmpty ? [0] : times, [])
        case .count:
            guard o.count >= 1 else { throw ToolFailure("Save at least 1 frame.") }
            guard o.count <= maxFrames else { throw ToolFailure("Save at most \(maxFrames) frames at a time.") }
            // Centre of each equal slice: skips the black first frame and the last instant.
            return ((0..<o.count).map { duration * (Double($0) + 0.5) / Double(o.count) }, [])
        case .times:
            let wanted = try parseTimes(o.times)
            let inside = wanted.filter { $0 <= duration + 0.001 }.map { min($0, last) }
            let outside = wanted.filter { $0 > duration + 0.001 }
            guard !inside.isEmpty else {
                throw ToolFailure("All of those times are past the end of the video (\(TimeCode.format(duration))).")
            }
            var notes: [String] = []
            if !outside.isEmpty {
                notes.append("Skipped \(outside.map(TimeCode.format).joined(separator: ", ")): past the end (\(TimeCode.format(duration))).")
            }
            return (Array(inside.prefix(maxFrames)), notes)
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        if let w = o.maxWidth, w < 16 { throw ToolFailure("The width must be at least 16 pixels.") }

        var (times, notes) = try Self.frameTimes(o, duration: source.duration)
        let display = video.displaySize
        var maxSize: CGSize?
        if let w = o.maxWidth, Double(w) < Double(display.width) {
            maxSize = CGSize(width: w, height: Int((Double(w) * Double(display.height) / Double(max(1, display.width))).rounded()))
        }
        // Exact frames: these are stills people look at closely.
        let generator = VideoToGIFTool.frameGenerator(source, maxSize: maxSize, tolerance: .zero)
        let digits = max(2, String(times.count).count)
        let format = o.format.imageFormat

        var files: [ProducedFile] = []
        var failed: [Double] = []
        for (i, t) in times.enumerated() {
            try Task.checkCancellation()
            let image: CGImage
            do {
                image = try await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
            } catch {
                failed.append(t)
                continue
            }
            let n = String(i + 1)
            let suffix = "-frame-" + String(repeating: "0", count: max(0, digits - n.count)) + n
            let url = job.output(for: job.input, suffix: suffix, ext: format.fileExtension)
            try ImageIOSupport.write(image, to: url, format: format, quality: o.quality, metadata: [kCGImagePropertyOrientation: 1])
            files.append(ProducedFile(url: url))
            job.progress(Double(i + 1) / Double(times.count))
        }
        guard !files.isEmpty else {
            throw ToolFailure("Couldn't read any frames from “\(job.input.lastPathComponent)”.",
                              suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
        if !failed.isEmpty {
            notes.append("Couldn't read the frame at \(failed.map(TimeCode.format).joined(separator: ", ")).")
        }
        times = times.filter { !failed.contains($0) }
        let first = times.first.map(TimeCode.format) ?? ""
        let last = times.last.map(TimeCode.format) ?? ""
        notes.insert("\(files.count) frame\(files.count == 1 ? "" : "s")" + (files.count > 1 ? ", \(first) to \(last)" : " at \(first)"), at: 0)
        return ToolProduct(files: files, notes: notes, detail: format.title)
    }
}
