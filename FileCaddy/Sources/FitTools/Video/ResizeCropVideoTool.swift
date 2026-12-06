import AVFoundation
import Foundation
import FitCore

/// Resize to 1080p/720p/480p and/or change the shape to 9:16, 1:1, 16:9 or 4:5: either by cropping
/// (positioned with `focusX`/`focusY`, made tighter with `zoom`, so one setting works across a batch),
/// or by keeping the whole picture on a blurred copy of itself or black bars (`fill`). `free` crops to
/// any rectangle.
public struct ResizeCropVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Aspect: String, Codable, Sendable, CaseIterable {
            case original
            case vertical = "9:16"
            case square = "1:1"
            case widescreen = "16:9"
            case portrait = "4:5"
            /// Any rectangle: `cropX`/`cropY`/`cropWidth`/`cropHeight`.
            case free

            /// Width ÷ height, nil for original.
            var ratio: Double? {
                switch self {
                case .original, .free: return nil
                case .vertical: return 9.0 / 16.0
                case .square: return 1
                case .widescreen: return 16.0 / 9.0
                case .portrait: return 4.0 / 5.0
                }
            }
        }

        /// How a fixed shape is reached: crop the edges, or keep the whole picture and fill the rest.
        public enum Fill: String, Codable, Sendable, CaseIterable {
            case crop
            /// The whole picture, on a blurred, slightly darkened copy of itself.
            case blur
            /// The whole picture, with black bars.
            case bars
        }

        public var aspect: Aspect = .original
        public var fill: Fill = .crop
        /// Short side cap: 1080, 720, 480… nil keeps the size (after cropping). Never upscales.
        public var maxShortSide: Int? = 1080
        /// How much of the largest crop for the shape to keep: 1 = as big as fits, 0.5 = half as wide.
        public var zoom: Double = 1
        /// Where the crop sits when the shape doesn't fill the frame: 0 = left/top, 0.5 = centre, 1 = right/bottom.
        public var focusX: Double = 0.5
        public var focusY: Double = 0.5
        /// Free crop in the displayed frame, 0…1 with origin top-left. Used with `free` (and with
        /// `original`, for AI apps that pass a rectangle).
        public var cropX: Double?
        public var cropY: Double?
        public var cropWidth: Double?
        public var cropHeight: Double?
        public var codec: VideoCodec = .h264
        public var container: VideoContainer = .mp4
        public var removeAudio: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func aspect(_ a: Aspect, _ f: Fill = .crop) -> Options { var o = Options(); o.aspect = a; o.fill = f; return o }
            func height(_ h: Int) -> Options { var o = Options(); o.maxShortSide = h; return o }
            return [
                ToolPreset("Vertical 9:16", detail: "Whole picture, blurred background", aspect(.vertical, .blur)),
                ToolPreset("Vertical 9:16, cropped", detail: "Fills the screen, cuts the sides", aspect(.vertical)),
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

    /// The part of the frame (in display pixels, origin top-left) that is kept. Shared with the
    /// app's crop editor, so what it shows is what the export does.
    public static func cropRect(display: CGSize, options o: Options) throws -> CGRect {
        let full = CGRect(origin: .zero, size: display)
        guard display.width > 0, display.height > 0 else { return full }
        if o.aspect == .free || o.aspect == .original,
           let x = o.cropX, let y = o.cropY, let w = o.cropWidth, let h = o.cropHeight {
            guard w > 0, h > 0, x >= 0, y >= 0, x + w <= 1.0001, y + h <= 1.0001 else {
                throw ToolFailure("The crop area is outside the video.", suggestion: "Use values from 0 to 1.")
            }
            return CGRect(x: CGFloat(x) * display.width, y: CGFloat(y) * display.height,
                          width: CGFloat(w) * display.width, height: CGFloat(h) * display.height).intersection(full)
        }
        if o.aspect == .free || o.keepsWholePicture { return full }
        guard (0.05...1).contains(o.zoom), (0...1).contains(o.focusX), (0...1).contains(o.focusY) else {
            throw ToolFailure("The crop size or position is out of range.", suggestion: "zoom is 0.05 to 1; focusX and focusY are 0 to 1.")
        }
        let largest = o.aspect.ratio.map { VideoMath.centreCrop(display, ratio: $0) } ?? full
        let w = largest.width * CGFloat(o.zoom), h = largest.height * CGFloat(o.zoom)
        return CGRect(x: (display.width - w) * CGFloat(o.focusX), y: (display.height - h) * CGFloat(o.focusY), width: w, height: h)
    }

    /// The exported frame size: for a crop, the crop with its shorter side capped at `maxShortSide`, never
    /// upscaled. When the whole picture is kept, a frame of the chosen shape whose shorter side is the
    /// picture's shorter side (capped the same way): 1920×1080 to 9:16 gives 1080×1920.
    public static func outputSize(display: CGSize, options o: Options, crop: CGRect) -> CGSize {
        guard o.keepsWholePicture, let ratio = o.aspect.ratio, display.width > 0, display.height > 0 else {
            return VideoMath.scaled(crop.size, maxShortSide: o.maxShortSide)
        }
        var short = min(display.width, display.height)
        if let cap = o.maxShortSide { short = min(short, CGFloat(cap)) }
        let size = ratio < 1 ? CGSize(width: short, height: short / CGFloat(ratio))
                             : CGSize(width: short * CGFloat(ratio), height: short)
        return CGSize(width: VideoMath.even(Double(size.width)), height: VideoMath.even(Double(size.height)))
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let display = video.displaySize

        let crop = try Self.cropRect(display: display, options: o)
        let size = Self.outputSize(display: display, options: o, crop: crop)
        if o.keepsWholePicture, let ratio = o.aspect.ratio,
           abs(Double(display.width / max(1, display.height)) - ratio) > 0.01 {
            return try await fitWholePicture(job, source: source, video: video, size: size)
        }
        if crop.size == display && abs(size.width - display.width) < 2 && abs(size.height - display.height) < 2 {
            throw ToolSkip("Nothing to change: it's already \(Int(display.width))×\(Int(display.height)).")
        }

        var bitrate = VideoMath.bitrate(bitsPerPixel: o.codec == .hevc ? 0.06 : 0.085, size: size, fps: video.frameRate)
        if video.dataRate > 0 {
            // Scale the source's bitrate by the pixel ratio so a smaller frame never gets a bigger budget.
            let pixelRatio = Double(size.width * size.height) / Double(max(1, display.width * display.height))
            bitrate = min(bitrate, max(300_000, video.dataRate * pixelRatio * 1.1))
        }
        let suffix = crop.size == display ? "-\(Int(min(size.width, size.height)))p" : "-cropped"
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

    /// Keeps the whole picture: scaled to fit the new shape, on a blurred copy of itself or black bars.
    /// Uses Make Clips' renderer (Core Image per frame), so it re-encodes every frame.
    private func fitWholePicture(_ job: ToolJob<Options>, source: MediaSource, video: VideoTrackInfo, size: CGSize) async throws -> ToolProduct {
        let o = job.options
        let bitrate = VideoMath.bitrate(bitsPerPixel: o.codec == .hevc ? 0.06 : 0.085, size: size, fps: video.frameRate)
        let output = job.output(for: job.input, suffix: "-\(o.aspect == .vertical ? "vertical" : o.aspect.rawValue.replacingOccurrences(of: ":", with: "x"))",
                                ext: o.container.fileExtension)
        let spec = ClipRenderSpec(outputSize: size, fill: o.fill == .bars ? .bars : .blur, cropSize: video.displaySize,
                                  pathX: [], pathY: [], captions: [], highlightWords: false, separator: "",
                                  frameRate: video.frameRate, videoBitrate: bitrate,
                                  keepAudio: !o.removeAudio && !source.audioTracks.isEmpty,
                                  codec: o.codec, container: o.container)
        try await ClipRenderer.render(source, video: video, clip: ClipRange(start: 0, end: source.duration), spec: spec, to: output,
                                      progress: job.progress)
        let how = o.fill == .bars ? "whole picture with black bars" : "whole picture on a blurred background"
        return ToolProduct(file: output, notes: ["\(Int(size.width))×\(Int(size.height)), \(how)"], detail: EncoderInfo.detail(o.codec))
    }
}

extension ResizeCropVideoTool.Options {
    /// True when a fixed shape keeps the whole picture instead of cropping.
    public var keepsWholePicture: Bool { fill != .crop && aspect.ratio != nil }
}
