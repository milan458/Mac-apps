import AVFoundation
import Foundation
import FitCore

/// Cut the start and/or end off videos and audio. Lossless (no re-encode) by default.
public struct TrimMediaTool: FileTool {
    public struct Options: ToolOptions {
        /// Keep from here ("1:05", "65", "1m5s"). Empty = the beginning.
        public var start: String = ""
        /// Keep up to here. Empty = the end.
        public var end: String = ""
        /// Batch-friendly: also remove this many seconds from the start…
        public var trimStart: Double = 0
        /// …and from the end of every file.
        public var trimEnd: Double = 0
        /// Re-encode video for frame-exact cuts (lossless cuts snap to the nearest keyframe on some players).
        public var precise: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var first5 = Options(); first5.trimStart = 5
            var last5 = Options(); last5.trimEnd = 5
            var precise = Options(); precise.precise = true
            return [
                ToolPreset("Lossless", detail: "No re-encode", Options()),
                ToolPreset("Remove first 5 seconds", detail: "Every file in the batch", first5),
                ToolPreset("Remove last 5 seconds", detail: "Every file in the batch", last5),
                ToolPreset("Frame-exact", detail: "Re-encodes video", precise),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "trim",
        name: "Trim Video & Audio",
        summary: "Cut the start or end off videos and audio, without re-encoding.",
        categories: [.video, .audio],
        accepts: [.video, .audio],
        keywords: ["cut", "clip", "shorten", "trim audio", "trim video"],
        pickerRank: 30,
        maxParallel: 2
    )

    static func seconds(_ text: String, label: String) throws -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        guard let v = TimeCode.parse(t) else {
            throw ToolFailure("“\(t)” isn't a time for the \(label).", suggestion: "Use seconds (65) or minutes:seconds (1:05).")
        }
        return v
    }

    /// The section to keep, validated against the file's length.
    static func section(_ o: Options, duration: Double) throws -> (start: Double, end: Double) {
        let start = (try seconds(o.start, label: "start") ?? 0) + max(0, o.trimStart)
        let end = (try seconds(o.end, label: "end") ?? duration) - max(0, o.trimEnd)
        guard start < duration else {
            throw ToolFailure("The start (\(TimeCode.format(start))) is past the end of the file (\(TimeCode.format(duration))).")
        }
        guard end > start + 0.01 else {
            throw ToolFailure("Nothing would be left: the end (\(TimeCode.format(end))) is before the start (\(TimeCode.format(start))).")
        }
        if start <= 0.001 && end >= duration - 0.001 {
            throw ToolSkip("Nothing to trim: the whole file (\(TimeCode.format(duration))) is selected.")
        }
        return (start, min(end, duration))
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        let source = try await MediaSource.load(input)
        try source.requireDuration()
        let (start, end) = try Self.section(o, duration: source.duration)
        let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                end: CMTime(seconds: end, preferredTimescale: 600))
        let kept = "Kept \(TimeCode.format(start))–\(TimeCode.format(end))"

        if let video = source.video {
            if o.precise {
                let size = VideoMath.scaled(video.displaySize, maxShortSide: nil)
                var bitrate = VideoMath.bitrate(bitsPerPixel: 0.13, size: size, fps: video.frameRate)
                if video.dataRate > 0 { bitrate = min(bitrate, max(video.dataRate, 500_000)) }
                let container: VideoContainer = ext == "mov" ? .mov : .mp4
                let output = job.output(for: input, suffix: "-trimmed", ext: container.fileExtension)
                let settings = VideoEncodeSettings(codec: .h264, container: container, videoBitrate: bitrate, outputSize: size,
                                                   frameRate: video.frameRate,
                                                   audioBitrate: source.audioTracks.isEmpty ? nil : 192_000,
                                                   metadata: source.metadata, timeRange: range)
                try await VideoTranscoder.transcode(source, to: output, settings: settings, progress: job.progress)
                return ToolProduct(file: output, notes: [kept], detail: EncoderInfo.detail(.h264))
            }
            let (fileType, outExt): (AVFileType, String) = {
                switch ext {
                case "mp4": return (.mp4, "mp4")
                case "m4v": return (.m4v, "m4v")
                default: return (.mov, "mov")
                }
            }()
            let output = job.output(for: input, suffix: "-trimmed", ext: outExt)
            try await Exporter.export(source.asset, preset: AVAssetExportPresetPassthrough, to: output, fileType: fileType,
                                      timeRange: range, progress: job.progress)
            return ToolProduct(file: output, notes: [kept], detail: "Lossless (no re-encode)")
        }

        // Audio only.
        switch ext {
        case "wav", "aif", "aiff", "aifc", "caf", "flac":
            let output = job.output(for: input, suffix: "-trimmed")
            try AudioTranscoder.copySection(input, to: output, start: start, end: end, progress: job.progress)
            return ToolProduct(file: output, notes: [kept], detail: "Lossless (sample-exact)")
        case "m4a", "m4b", "aac", "mp4":
            let output = job.output(for: input, suffix: "-trimmed", ext: "m4a")
            do {
                try await Exporter.export(source.asset, preset: AVAssetExportPresetPassthrough, to: output, fileType: .m4a,
                                          timeRange: range, progress: job.progress)
                return ToolProduct(file: output, notes: [kept], detail: "Lossless (no re-encode)")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try await Exporter.export(source.asset, preset: AVAssetExportPresetAppleM4A, to: output, fileType: .m4a,
                                          timeRange: range, progress: job.progress)
                return ToolProduct(file: output, notes: [kept, "Re-encoded as AAC (the original couldn't be copied as-is)."], detail: "AAC")
            }
        default:
            // MP3 and others: macOS can't write MP3, so save the section as M4A.
            let output = job.output(for: input, suffix: "-trimmed", ext: "m4a")
            try await Exporter.export(source.asset, preset: AVAssetExportPresetAppleM4A, to: output, fileType: .m4a,
                                      timeRange: range, progress: job.progress)
            return ToolProduct(file: output, notes: [kept, "Saved as M4A: lossless \(ext.uppercased()) trimming isn't available yet."], detail: "AAC")
        }
    }
}
