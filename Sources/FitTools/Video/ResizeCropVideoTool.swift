import AVFoundation
import Foundation
import FitCore

/// Resize to 1080p/720p/480p and/or centre-crop to 9:16, 1:1, 16:9 or 4:5.
public struct ResizeCropVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Aspect: String, Codable, Sendable, CaseIterable {
            case original
            case vertical = "9:16"
            case square = "1:1"
            case widescreen = "16:9"
            case portrait = "4:5"

            /// Width ÷ height, nil for original.
            var ratio: Double? {
                switch self {
                case .original: return nil
                case .vertical: return 9.0 / 16.0
                case .square: return 1
                case .widescreen: return 16.0 / 9.0
                case .portrait: return 4.0 / 5.0
                }
            }
        }

        public var aspect: Aspect = .original
        /// Short side cap: 1080, 720, 480… nil keeps the size (after cropping). Never upscales.
        public var maxShortSide: Int? = 1080
        /// Custom crop in the displayed frame, 0…1 with origin top-left. Overrides `aspect` when all four are set.
        public var cropX: Double?
        public var cropY: Double?
        public var cropWidth: Double?
        public var cropHeight: Double?
        public var codec: VideoCodec = .h264
        public var container: VideoContainer = .mp4
        public var removeAudio: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func aspect(_ a: Aspect) -> Options { var o = Options(); o.aspect = a; return o }
            func height(_ h: Int) -> Options { var o = Options(); o.maxShortSide = h; return o }
            return [
                ToolPreset("Vertical 9:16", detail: "Reels, TikTok, Shorts", aspect(.vertical)),
                ToolPreset("Square 1:1", detail: "Feeds", aspect(.square)),
                ToolPreset("Widescreen 16:9", detail: "YouTube", aspect(.widescreen)),
                ToolPreset("Portrait 4:5", detail: "Instagram feed", aspect(.portrait)),
                ToolPreset("1080p", detail: "Full HD", height(1080)),
                ToolPreset("720p", detail: "HD", height(720)),
                ToolPreset("480p", detail: "Small", height(480)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "resize-crop-video",
        name: "Resize & Crop Video",
        summary: "Make videos vertical, square or smaller: 9:16, 1:1, 16:9, 4:5, 1080p, 720p.",
        categories: [.video],
        accepts: [.video],
        keywords: ["crop", "resize", "vertical", "square", "reels", "tiktok", "720p", "1080p", "aspect ratio"],
        pickerRank: 40,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let display = video.displaySize

        var crop = CGRect(origin: .zero, size: display)
        if let x = o.cropX, let y = o.cropY, let w = o.cropWidth, let h = o.cropHeight {
            guard w > 0, h > 0, x >= 0, y >= 0, x + w <= 1.0001, y + h <= 1.0001 else {
                throw ToolFailure("The crop area is outside the video.", suggestion: "Use values from 0 to 1.")
            }
            crop = CGRect(x: CGFloat(x) * display.width, y: CGFloat(y) * display.height,
                          width: CGFloat(w) * display.width, height: CGFloat(h) * display.height)
        } else if let ratio = o.aspect.ratio {
            crop = VideoMath.centreCrop(display, ratio: ratio)
        }
        let size = VideoMath.scaled(crop.size, maxShortSide: o.maxShortSide)
        if crop.size == display && abs(size.width - display.width) < 2 && abs(size.height - display.height) < 2 {
            throw ToolSkip("Nothing to change: it's already \(Int(display.width))×\(Int(display.height)).")
        }

        var bitrate = VideoMath.bitrate(bitsPerPixel: o.codec == .hevc ? 0.06 : 0.085, size: size, fps: video.frameRate)
        if video.dataRate > 0 {
            // Scale the source's bitrate by the pixel ratio so a smaller frame never gets a bigger budget.
            let pixelRatio = Double(size.width * size.height) / Double(max(1, display.width * display.height))
            bitrate = min(bitrate, max(300_000, video.dataRate * pixelRatio * 1.1))
        }
        let suffix = o.aspect == .original && o.cropWidth == nil ? "-\(Int(min(size.width, size.height)))p" : "-cropped"
        let output = job.output(for: job.input, suffix: suffix, ext: o.container.fileExtension)
        let settings = VideoEncodeSettings(codec: o.codec, container: o.container, videoBitrate: bitrate, outputSize: size,
                                           crop: crop, frameRate: video.frameRate,
                                           audioBitrate: (o.removeAudio || source.audioTracks.isEmpty) ? nil : 160_000,
                                           metadata: source.metadata)
        let kept = try await VideoTranscoder.transcode(source, to: output, settings: settings, progress: job.progress)
        var notes = ["\(Int(size.width))×\(Int(size.height))"]
        if !kept { notes.append("Metadata couldn't be kept in this format.") }
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(o.codec))
    }
}
