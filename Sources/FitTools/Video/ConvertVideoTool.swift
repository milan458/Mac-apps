import AVFoundation
import Foundation
import FitCore

/// Change a video's format: a fast lossless re-wrap when possible, or a re-encode for compatibility.
public struct ConvertVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Copy the streams into the new container without re-encoding (lossless, seconds).
            case fast
            /// Re-encode to H.264 + AAC: plays everywhere.
            case compatible
            /// Re-encode to HEVC: smaller, plays on Apple devices and modern browsers.
            case hevc
        }

        public var mode: Mode = .fast
        public var container: VideoContainer = .mp4
        /// Absorbs the old "Mute" tool.
        public var removeAudio: Bool = false
        public var stripMetadata: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var compatible = Options(); compatible.mode = .compatible
            var hevc = Options(); hevc.mode = .hevc
            var mov = Options(); mov.container = .mov
            var mute = Options(); mute.removeAudio = true
            return [
                ToolPreset("Fast (no re-encode)", detail: "Lossless re-wrap to MP4", Options()),
                ToolPreset("Make compatible (H.264 MP4)", detail: "Plays everywhere", compatible),
                ToolPreset("HEVC", detail: "Smaller files for Apple devices", hevc),
                ToolPreset("MOV", detail: "QuickTime movie, no re-encode", mov),
                ToolPreset("Remove audio", detail: "Same video, silent", mute),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "convert-video",
        name: "Convert Video",
        summary: "Turn videos into MP4 or MOV, re-wrapped losslessly or re-encoded to play anywhere.",
        categories: [.video],
        accepts: [.video],
        keywords: ["mp4", "mov", "h264", "hevc", "format", "mute", "remove audio", "compatible"],
        pickerRank: 20,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()

        let ext = o.container.fileExtension
        let sameExt = job.input.pathExtension.lowercased() == ext
        let output = job.output(for: job.input, suffix: sameExt || o.removeAudio ? "-converted" : "", ext: ext)
        var notes: [String] = []

        if o.mode == .fast {
            let asset: AVAsset
            if o.removeAudio {
                asset = try Exporter.videoOnlyComposition(source)
            } else {
                asset = source.asset
            }
            do {
                try await Exporter.export(asset, preset: AVAssetExportPresetPassthrough, to: output,
                                          fileType: o.container.fileType, progress: job.progress)
                return ToolProduct(file: output, notes: notes, detail: "Lossless (no re-encode)")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                notes.append("The streams couldn't be copied into \(ext.uppercased()) as-is, so it was re-encoded as H.264.")
            }
        }

        let codec: VideoCodec = o.mode == .hevc ? .hevc : .h264
        let size = VideoMath.scaled(video.displaySize, maxShortSide: nil)
        // High quality: generous bits per pixel, but no more than the source used.
        var bitrate = VideoMath.bitrate(bitsPerPixel: codec == .hevc ? 0.09 : 0.13, size: size, fps: video.frameRate)
        if video.dataRate > 0 { bitrate = min(bitrate, max(video.dataRate, 500_000)) }
        let settings = VideoEncodeSettings(codec: codec, container: o.container, videoBitrate: bitrate, outputSize: size,
                                           frameRate: video.frameRate,
                                           audioBitrate: (o.removeAudio || source.audioTracks.isEmpty) ? nil : 160_000,
                                           metadata: o.stripMetadata ? [] : source.metadata)
        let kept = try await VideoTranscoder.transcode(source, to: output, settings: settings, progress: job.progress)
        if !kept { notes.append("Metadata couldn't be kept in this format.") }
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(codec))
    }
}
