import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import FitCore
import ImageIO

/// Turn animated GIFs (and animated WebP and PNG) into MP4 or MOV videos, usually a fraction of
/// the size. Each frame keeps its own delay, so the video plays at the GIF's speed.
public struct GIFToVideoTool: FileTool {
    public struct Options: ToolOptions {
        public var container: VideoContainer = .mp4
        public var codec: VideoCodec = .h264
        /// How many times the animation plays in the video.
        public var loops: Int = 1
        /// Shown behind see-through parts: video can't be see-through.
        public var background: String = "#FFFFFF"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var three = Options(); three.loops = 3
            var hevc = Options(); hevc.codec = .hevc
            var mov = Options(); mov.container = .mov
            return [
                ToolPreset("MP4", detail: "Plays everywhere", Options()),
                ToolPreset("Loop 3 times", detail: "Longer clip for posting", three),
                ToolPreset("Smaller (HEVC)", detail: "Newer devices", hevc),
                ToolPreset("MOV", detail: "For Final Cut and iMovie", mov),
            ]
        }
    }

    static let extensions: Set<String> = ["gif", "webp", "png", "apng"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "gif-to-video",
        name: "GIF to Video",
        summary: "Turn animated GIFs and WebPs into MP4 videos that are a fraction of the size.",
        categories: [.video],
        accepts: [.image],
        keywords: ["gif to mp4", "gif", "animated webp", "webp to mp4", "apng", "animation", "mp4", "convert gif"],
        pickerRank: 60,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard Self.extensions.contains(input.pathExtension.lowercased()) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a GIF. \(descriptor.name) works on animated GIF, WebP and PNG files.")
        }
        guard let source = CGImageSourceCreateWithURL(input as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolFailure.unreadable(input)
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            throw ToolSkip("“\(input.lastPathComponent)” is a still picture (one frame), so there's nothing to animate.")
        }
        guard (1...100).contains(o.loops) else {
            throw ToolFailure("Play it between 1 and 100 times.")
        }
        guard let background = ImageToolSupport.color(from: o.background) else {
            throw ToolFailure("“\(o.background)” isn't a colour FileCaddy understands.", suggestion: "Use white, black or a colour like #FFFFFF.")
        }

        let delays = AnimationTiming.normalised((0..<count).map { Self.delay(source, at: $0) })
        let schedule = AnimationTiming.schedule(delays, loops: o.loops)
        let size = AnimationTiming.videoSize(width: first.width, height: first.height)
        let fps = AnimationTiming.averageRate(delays)
        let bitrate = max(400_000, VideoMath.bitrate(bitsPerPixel: 0.15, size: CGSize(width: size.width, height: size.height), fps: max(fps, 15)))

        let output = job.output(for: input, suffix: "", ext: o.container.fileExtension)
        try? FileManager.default.removeItem(at: output)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: output, fileType: o.container.fileType)
        } catch {
            throw ToolFailure("Couldn't start writing the video: \(error.localizedDescription)")
        }
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: Int(bitrate),
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
        ]
        if o.codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: o.codec.avCodec,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        videoIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height,
        ])
        guard writer.canAdd(videoIn) else {
            throw ToolFailure("This Mac can't make \(o.codec.title) video in a .\(o.container.fileExtension) file.", suggestion: "Pick H.264 and MP4.")
        }
        writer.add(videoIn)
        guard writer.startWriting() else {
            throw ToolFailure("Couldn't start writing the video: \(MediaPump.describe(writer.error)).")
        }
        writer.startSession(atSourceTime: .zero)

        do {
            var index = 0
            var previous = first
            let total = schedule.starts.count
            for _ in 0..<o.loops {
                for frame in 0..<count {
                    try Task.checkCancellation()
                    // A damaged frame repeats the one before rather than stopping the whole video.
                    let image = frame == 0 ? first : (CGImageSourceCreateImageAtIndex(source, frame, nil) ?? previous)
                    previous = image
                    let buffer = try Self.pixelBuffer(adaptor.pixelBufferPool, width: size.width, height: size.height)
                    try Self.draw(image, into: buffer, background: background, sharp: size.scale > 1)
                    try await Self.waitUntilReady(videoIn, writer)
                    let time = CMTime(value: CMTimeValue(schedule.starts[index]), timescale: 1000)
                    guard adaptor.append(buffer, withPresentationTime: time) else {
                        throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
                    }
                    index += 1
                    job.progress(0.98 * Double(index) / Double(total))
                }
            }
            videoIn.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: CMTimeValue(schedule.total), timescale: 1000))
            await writer.finishWriting()
        } catch {
            writer.cancelWriting()
            throw error
        }
        guard writer.status == .completed else {
            throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
        }
        job.progress(1)

        let seconds = Double(schedule.total) / 1000
        var notes = ["\(count) frames · \(TimeCode.format(seconds))" + (o.loops > 1 ? " (plays \(o.loops) times)" : "")]
        if size.scale > 1 {
            notes.append("Enlarged \(Int(size.scale))× to \(size.width)×\(size.height) so it isn't tiny on screen; pixels stay sharp.")
        } else if size.scale < 1 {
            notes.append("Made smaller to \(size.width)×\(size.height), the largest size most players handle.")
        }
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(o.codec))
    }

    /// The frame's delay as stored, or nil when it has none.
    static func delay(_ source: CGImageSource, at index: Int) -> Double? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return nil }
        let keys: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
        ]
        for (dictionary, unclamped, clamped) in keys {
            guard let values = props[dictionary] as? [CFString: Any] else { continue }
            if let d = values[unclamped] as? Double, d > 0 { return d }
            if let d = values[clamped] as? Double { return d }
        }
        return nil
    }

    static func pixelBuffer(_ pool: CVPixelBufferPool?, width: Int, height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
        }
        guard let buffer else { throw ToolFailure("Not enough memory to make the video frames.") }
        return buffer
    }

    /// Draws the frame over the background colour, filling the buffer. Enlarged pixel art keeps
    /// hard edges.
    static func draw(_ image: CGImage, into buffer: CVPixelBuffer, background: CGColor, sharp: Bool) throws {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            throw ToolFailure("Not enough memory to make the video frames.")
        }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(background)
        ctx.fill(rect)
        ctx.interpolationQuality = sharp ? .none : .high
        ctx.draw(image, in: rect)
    }

    static func waitUntilReady(_ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
        var waited = 0
        while !input.isReadyForMoreMediaData {
            if writer.status == .failed {
                throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
            }
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: 2_000_000)
            waited += 1
            if waited > 15_000 {
                throw ToolFailure("The video encoder stopped responding.", suggestion: "Try again. If it keeps happening, restart the Mac.")
            }
        }
    }
}
