import AVFoundation
import Foundation
import FitCore

/// Big screen recordings (.mov from Screenshot or QuickTime) into small, sharp MP4s in one drop.
/// A thin wrapper over the Compress Video engine with settings tuned for screen content: text
/// stays sharp, motion is low, so a lower frame rate and fewer bits per pixel look the same.
public struct ScreenRecordingToMP4Tool: FileTool {
    public struct Options: ToolOptions {
        public enum Quality: String, Codable, Sendable, CaseIterable {
            /// ≤1080p, ≤15 fps: smallest, fine for walkthroughs and bug reports.
            case small
            /// ≤1440p, ≤30 fps: text stays crisp on Retina recordings.
            case balanced
            /// Full resolution, ≤30 fps.
            case sharp
        }

        public var quality: Quality = .balanced
        /// A size target: preset id ("discord", "email") or a size ("10MB"). When set, the bitrate
        /// is chosen automatically to fit.
        public var fitUnder: String?
        public var keepAudio: Bool = true
        /// H.264 plays everywhere (Slack, GitHub, browsers); HEVC is smaller.
        public var codec: VideoCodec = .h264

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var small = Options(); small.quality = .small
            var sharp = Options(); sharp.quality = .sharp
            var email = Options(); email.fitUnder = "email"
            return [
                ToolPreset("Balanced", detail: "Crisp text, much smaller", Options()),
                ToolPreset("Small", detail: "Smallest, for bug reports and chats", small),
                ToolPreset("Sharp", detail: "Full resolution", sharp),
                ToolPreset("Email 25 MB", detail: "Fits Gmail and Outlook attachments", email),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "screen-recording-to-mp4",
        name: "Screen Recording to MP4",
        summary: "Turn big screen recordings into small, sharp MP4s in one drop.",
        categories: [.video],
        accepts: [.video],
        outputMustBeSmaller: true,
        keywords: ["screen recording", "screencast", "screen capture", "mov to mp4", "quicktime", "screenshot",
                   "shrink", "smaller", "slack", "github", "bug report", "demo"],
        pickerRank: 15,
        maxParallel: 2
    )

    /// Resolution and frame-rate caps for each quality. Screen recordings are usually 60 fps at
    /// Retina size; text needs pixels, not frames.
    static func limits(_ q: Options.Quality) -> (maxShortSide: Int?, maxFrameRate: Double) {
        switch q {
        case .small: return (1080, 15)
        case .balanced: return (1440, 30)
        case .sharp: return (nil, 30)
        }
    }

    /// Bits per pixel per frame for screen content (flat areas, little motion), for H.264;
    /// HEVC needs ~30% less.
    static func bitsPerPixel(_ q: Options.Quality, codec: VideoCodec) -> Double {
        let base: Double
        switch q {
        case .small: base = 0.04
        case .balanced: base = 0.06
        case .sharp: base = 0.085
        }
        return codec == .hevc ? base * 0.7 : base
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let limits = Self.limits(o.quality)
        var engine = CompressVideoTool.Options()
        engine.fitUnder = o.fitUnder
        engine.codec = o.codec
        engine.container = .mp4
        engine.maxShortSide = limits.maxShortSide
        engine.maxFrameRate = limits.maxFrameRate
        engine.removeAudio = !o.keepAudio
        engine.stripMetadata = false

        // "Screen Recording 2026-12-01 at 10.00.00.mov" → "Screen Recording 2026-12-01 at 10.00.00.mp4".
        let sameExt = job.input.pathExtension.lowercased() == "mp4"
        let engineJob = ToolJob(inputs: job.inputs, options: engine, workDirectory: job.workDirectory, progress: job.progress)
        return try await CompressVideoTool().compress(engineJob, suffix: sameExt ? "-small" : "",
                                                      bitsPerPixel: Self.bitsPerPixel(o.quality, codec: o.codec),
                                                      toolName: descriptor.name)
    }
}
