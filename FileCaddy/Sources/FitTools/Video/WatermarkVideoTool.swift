import AVFoundation
import CoreMedia
import CoreGraphics
import Foundation
import FitCore
import QuartzCore

/// Watermark Video: puts text or a logo on videos, with the same choices as the image Watermark
/// tool (corner, centre or tiled across; size, colour, opacity). The mark is drawn once with the
/// image tool's code and laid over every frame with AVVideoCompositionCoreAnimationTool; the
/// sound is kept. The picture is re-encoded (H.264), as any change to it must be.
public struct WatermarkVideoTool: FileTool {
    public typealias Kind = WatermarkTool.Options.Kind
    public typealias Position = WatermarkTool.Options.Position

    public struct Options: ToolOptions {
        public var kind: Kind = .text
        public var text: String = ""
        /// Text height as a percentage of the video's shorter side.
        public var textSize: Int = 5
        public var color: String = "#FFFFFF"
        public var logoPath: String = ""
        /// Logo's longer side as a percentage of the video's shorter side.
        public var logoSize: Int = 15
        public var position: Position = .bottomRight
        public var opacity: Double = 0.7
        /// Distance from the edges as a percentage of the shorter side.
        public var margin: Int = 4

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var credit = Options(); credit.text = "©"; credit.opacity = 0.7
            var logo = Options(); logo.kind = .logo; logo.opacity = 0.8
            var draft = Options(); draft.text = "DRAFT"; draft.position = .tiled; draft.opacity = 0.15; draft.color = "#FF0000"; draft.textSize = 8
            var preview = Options(); preview.text = "PREVIEW"; preview.position = .center; preview.opacity = 0.3; preview.textSize = 12
            var handle = Options(); handle.text = "@yourname"; handle.position = .topLeft; handle.opacity = 0.8; handle.textSize = 4
            return [
                ToolPreset("Name in the corner", detail: "Small text bottom right; add your name", credit),
                ToolPreset("Logo in the corner", detail: "Choose your logo file", logo),
                ToolPreset("Social handle", detail: "@name at the top left", handle),
                ToolPreset("Draft, tiled", detail: "Faint red DRAFT across the picture", draft),
                ToolPreset("Preview in the centre", detail: "Large faint text", preview),
            ]
        }

        /// The same settings as the image Watermark tool understands.
        var imageOptions: WatermarkTool.Options {
            var w = WatermarkTool.Options()
            w.kind = kind
            w.text = text
            w.textSize = textSize
            w.color = color
            w.logoPath = logoPath
            w.logoSize = logoSize
            w.position = position
            w.opacity = opacity
            w.margin = margin
            return w
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "watermark-video",
        name: "Watermark Video",
        summary: "Put your logo or text on videos, in a corner, the centre or tiled across, and keep the sound.",
        categories: [.video],
        accepts: [.video],
        keywords: ["watermark video", "add text to video", "add logo to video", "logo", "text on video", "brand", "copyright",
                   "overlay", "caption", "stamp", "handle"],
        pickerRank: 47,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let watermark = o.imageOptions
        let mark = try WatermarkTool.mark(for: watermark)
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let range = try await CompositionExport.range(of: video.track)
        guard range.duration > .zero else { throw ToolFailure("“\(job.input.lastPathComponent)” has no playable picture.") }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't start the watermarked video.")
        }
        do {
            try videoTrack.insertTimeRange(range, of: video.track, at: .zero)
            for audio in source.audioTracks {
                let audioRange = try await CompositionExport.range(of: audio)
                guard audioRange.duration > .zero,
                      let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                let span = CMTimeRange(start: audioRange.start, duration: CMTimeMinimum(audioRange.duration, range.duration))
                try track.insertTimeRange(span, of: audio, at: .zero)
            }
        } catch {
            throw ToolFailure("Couldn't read “\(job.input.lastPathComponent)”: \(MediaPump.describe(error)).",
                              suggestion: "Check it plays in QuickTime Player, or convert it with Convert Video first.")
        }

        let size = CGSize(width: VideoMath.even(Double(video.displaySize.width)), height: VideoMath.even(Double(video.displaySize.height)))
        let fps = MakeClipsTool.frameRate(source: video.frameRate, max: 60)
        let instructions = AVMutableVideoComposition()
        instructions.renderSize = size
        instructions.frameDuration = CMTime(value: CMTimeValue((60_000 / fps).rounded()), timescale: 60_000)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: range.duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        layer.setTransform(VideoGeometry.placed(video, in: size, fill: false), at: .zero)
        instruction.layerInstructions = [layer]
        instructions.instructions = [instruction]
        instructions.animationTool = try Self.overlay(mark, size: size, options: watermark)

        let (type, ext) = CompositionExport.container(for: job.input)
        let output = job.output(for: job.input, suffix: "-watermarked", ext: ext)
        try await CompositionExport.export(composition, preset: AVAssetExportPresetHighestQuality, to: output, fileType: type,
                                           videoComposition: instructions, progress: job.progress)
        var notes: [String] = []
        if source.audioTracks.isEmpty { notes.append("This video has no sound.") }
        return ToolProduct(file: output, notes: notes, detail: WatermarkTool.detail(watermark) + " · H.264")
    }

    /// The mark drawn once, full frame, over the video layer.
    static func overlay(_ mark: WatermarkTool.Mark, size: CGSize, options: WatermarkTool.Options) throws -> AVVideoCompositionCoreAnimationTool {
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ToolFailure("Not enough memory to draw the watermark.")
        }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        WatermarkTool.draw(mark, in: ctx, size: size, options: options)
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw the watermark.") }

        let frame = CGRect(origin: .zero, size: size)
        let parent = CALayer()
        parent.frame = frame
        let videoLayer = CALayer()
        videoLayer.frame = frame
        let markLayer = CALayer()
        markLayer.frame = frame
        markLayer.contents = image
        markLayer.contentsGravity = .resize
        parent.addSublayer(videoLayer)
        parent.addSublayer(markLayer)
        return AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)
    }
}
