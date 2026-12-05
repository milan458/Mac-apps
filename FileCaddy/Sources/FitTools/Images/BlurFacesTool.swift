import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import FitCore
import Vision

/// Blur Faces: finds faces with Vision, on this Mac, and blurs, pixelates or blacks them out,
/// in photos and in videos (every frame is checked; a face that drops out for a moment stays hidden).
public struct BlurFacesTool: FileTool {
    public struct Options: ToolOptions {
        /// "blur", "pixelate" or "black".
        public var style: String = "blur"
        /// "head" also covers hair and ears; "face" just the face.
        public var cover: String = "head"
        /// Photos: what happens to location and camera details.
        public var metadata: MetadataPolicy = .stripLocation
        /// Photos saved as JPG or HEIC.
        public var quality: Double = 0.92

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var pixelate = Options(); pixelate.style = "pixelate"
            var black = Options(); black.style = "black"
            var faceOnly = Options(); faceOnly.cover = "face"
            return [
                ToolPreset("Blur", detail: "Soft blur over each head", Options()),
                ToolPreset("Pixelate", detail: "Big blocks over each head", pixelate),
                ToolPreset("Black out", detail: "Solid ovals", black),
                ToolPreset("Faces only", detail: "Blur faces, keep hair", faceOnly),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "blur-faces",
        name: "Blur Faces",
        summary: "Find the faces in photos and videos and blur or pixelate them before you share.",
        categories: [.images, .video],
        accepts: [.image, .video],
        keywords: ["face", "faces", "blur", "pixelate", "anonymise", "anonymize", "privacy", "censor", "hide", "kids", "children", "gdpr"],
        pickerRank: 60,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let style = try ObscureStyle(option: o.style)
        guard ["head", "face"].contains(o.cover) else {
            throw ToolFailure("“\(o.cover)” isn't something to cover.", suggestion: "Use head or face.")
        }
        if FileKind.of(job.input) == .video {
            return try await blurVideo(job, style: style)
        }

        let input = job.input
        let loaded = try ImageIOSupport.load(input)
        job.progress(0.1)
        let faces = try Self.faces(in: loaded.image)
        try Task.checkCancellation()
        guard !faces.isEmpty else { throw ToolSkip("No faces were found in this photo.") }
        job.progress(0.5)

        let size = CGSize(width: loaded.width, height: loaded.height)
        let regions = faces.map { Self.region(for: $0, in: size, cover: o.cover) }
        let result = try ImageObscuring.apply(style, to: loaded.image, regions: regions)
        job.progress(0.8)

        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let out = job.output(for: input, suffix: "-blurred", ext: ImageToolSupport.fileExtension(for: format, input: input))
        try ImageIOSupport.write(result, to: out, format: format, quality: format.isLossy ? o.quality : nil,
                                 metadata: ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata))
        let n = faces.count
        var notes = ["\(Self.verb(style)) \(n) face\(n == 1 ? "" : "s")."]
        if ImageFormat.of(input) == .gif { notes.append("GIFs are saved as a still picture of their first frame.") }
        notes.append("Check the result: faces turned away, covered or very small can be missed.")
        return ToolProduct(file: out, notes: notes, detail: "\(n) face\(n == 1 ? "" : "s") · \(style.rawValue.capitalized)")
    }

    static func verb(_ style: ObscureStyle) -> String {
        switch style {
        case .blur: return "Blurred"
        case .pixelate: return "Pixelated"
        case .black: return "Blacked out"
        }
    }

    /// Face boxes as fractions of the image, origin bottom-left (Vision's way round).
    static func faces(in image: CGImage) throws -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ToolFailure("Face detection isn't available on this Mac right now.",
                              suggestion: "Try again after restarting FileCaddy. (\(error.localizedDescription))")
        }
        return (request.results ?? []).map(\.boundingBox)
    }

    /// The oval to hide for a face box: Vision's box runs from the brows to the chin, so it's
    /// widened, and for a whole head raised and enlarged to take in the hair and ears.
    static func region(for face: CGRect, in size: CGSize, cover: String) -> ObscureRegion {
        let w = face.width * size.width, h = face.height * size.height
        let cx = face.midX * size.width
        let head = cover != "face"
        let width = w * (head ? 1.65 : 1.3)
        let height = h * (head ? 1.95 : 1.45)
        let cy = face.midY * size.height + h * (head ? 0.16 : 0.06)
        return ObscureRegion(rect: CGRect(x: cx - width / 2, y: cy - height / 2, width: width, height: height), oval: true)
    }

    // MARK: Video

    func blurVideo(_ job: ToolJob<Options>, style: ObscureStyle) async throws -> ToolProduct {
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let display = video.displaySize
        let outW = VideoMath.even(Double(display.width)), outH = VideoMath.even(Double(display.height))
        let size = CGSize(width: outW, height: outH)
        let fps = max(1, min(video.frameRate, 120))
        let out = job.output(for: job.input, suffix: "-blurred", ext: "mp4")

        // Read upright frames at the output size (AVFoundation applies the rotation).
        let natural = CGRect(origin: .zero, size: video.naturalSize).applying(video.transform)
        var t = video.transform.concatenating(CGAffineTransform(translationX: -natural.minX, y: -natural.minY))
        t = t.concatenating(CGAffineTransform(scaleX: size.width / max(1, display.width), y: size.height / max(1, display.height)))
        let composition = AVMutableVideoComposition()
        composition.renderSize = size
        composition.frameDuration = CMTime(value: CMTimeValue((60_000 / fps).rounded()), timescale: 60_000)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: source.durationTime)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: video.track)
        layer.setTransform(t, at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]

        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: source.asset)
            writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        } catch {
            throw ToolFailure("Couldn't start processing “\(source.url.lastPathComponent)”: \(MediaPump.describe(error))")
        }
        let videoOut = AVAssetReaderVideoCompositionOutput(
            videoTracks: [video.track],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        videoOut.videoComposition = composition
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { throw ToolFailure("Couldn't read the video track of “\(source.url.lastPathComponent)”.") }
        reader.add(videoOut)

        // About the source's own bitrate, so the result looks the same apart from the faces.
        let pixelsPerSecond = Double(outW * outH) * fps
        let bitrate = video.dataRate > 0 ? min(max(video.dataRate * 1.15, 1_000_000), 60_000_000) : pixelsPerSecond * 0.12
        let settings = VideoEncodeSettings(codec: .h264, container: .mp4, videoBitrate: bitrate, outputSize: size,
                                           frameRate: fps, audioBitrate: 192_000)
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: VideoTranscoder.compressionProperties(settings, fps: fps),
        ])
        videoIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoIn) else { throw ToolFailure("This Mac can't encode H.264 at \(outW)×\(outH).") }
        writer.add(videoIn)
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOut, videoIn)]
        VideoTranscoder.addAudio(source, settings: settings, reader: reader, writer: writer, pairs: &pairs)
        writer.shouldOptimizeForNetworkUse = true

        let frames = try FaceBlurFrames(style: style, cover: job.options.cover, size: size, fps: fps)
        do {
            try await MediaPump.run(reader: reader, writer: writer, pairs: pairs, start: .zero, duration: source.duration,
                                    sourceName: source.url.lastPathComponent, progress: job.progress,
                                    transform: { frames.process($0) })
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: out)
            if let failure = frames.failure { throw failure }
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        let (withFaces, total) = frames.counts
        guard withFaces > 0 else {
            try? FileManager.default.removeItem(at: out)
            throw ToolSkip("No faces were found in this video.")
        }
        let notes = [
            "\(Self.verb(style)) faces in \(withFaces) of \(total) frames.",
            "Check the result: faces turned away, covered or very small can be missed.",
        ]
        return ToolProduct(file: out, notes: notes, detail: "\(outW)×\(outH) · H.264 · \(style.rawValue.capitalized)")
    }
}

/// Finds faces in each video frame and hides them. Called on the pump's queue, one frame at a time.
/// Faces are looked for in every frame (every other one above 30 fps); a face missed for a moment
/// stays hidden where it was last seen for up to half a second.
final class FaceBlurFrames: @unchecked Sendable {
    private let style: ObscureStyle
    private let cover: String
    private let size: CGSize
    private let detectEvery: Int
    private let context: CIContext
    private let pool: CVPixelBufferPool
    private let lock = NSLock()
    private var recent: [(time: Double, faces: [CGRect])] = []
    private var current: [CGRect] = []
    private var frameIndex = 0
    private var framesWithFaces = 0
    private var _failure: ToolFailure?
    static let hold = 0.5

    var failure: ToolFailure? { lock.lock(); defer { lock.unlock() }; return _failure }
    var counts: (withFaces: Int, total: Int) { lock.lock(); defer { lock.unlock() }; return (framesWithFaces, frameIndex) }

    init(style: ObscureStyle, cover: String, size: CGSize, fps: Double) throws {
        self.style = style
        self.cover = cover
        self.size = size
        detectEvery = fps > 31 ? 2 : 1
        context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
        var made: CVPixelBufferPool?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &made)
        guard let made else { throw ToolFailure("Couldn't prepare \(Int(size.width))×\(Int(size.height)) frames on this Mac.") }
        pool = made
    }

    private func fail(_ message: String) -> CMSampleBuffer? {
        lock.lock(); _failure = ToolFailure(message, suggestion: "Please send us this message; it names the exact problem."); lock.unlock()
        return nil
    }

    func process(_ sample: CMSampleBuffer) -> CMSampleBuffer? {
        guard let source = CMSampleBufferGetImageBuffer(sample) else { return fail("A frame of the video couldn't be read.") }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        let time = pts.seconds.isFinite ? pts.seconds : 0
        let found = faces(in: source, at: time)

        lock.lock()
        frameIndex += 1
        if !found.isEmpty { framesWithFaces += 1 }
        lock.unlock()

        var image = CIImage(cvPixelBuffer: source, options: [.colorSpace: NSNull()])
        if !found.isEmpty {
            let regions = found.map { BlurFacesTool.region(for: $0, in: size, cover: cover) }
            image = ImageObscuring.apply(style, to: image, regions: regions)
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        guard let buffer else { return fail("Ran out of memory for video frames.") }
        context.render(image, to: buffer)

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return fail("Couldn't describe a video frame.") }
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sample), presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &result)
        guard let result else { return fail("Couldn't hand a frame to the encoder.") }
        return result
    }

    /// Faces to hide in this frame (fractions, origin bottom-left): the ones found now, plus any
    /// seen in the last half second that aren't near one found now.
    private func faces(in buffer: CVPixelBuffer, at time: Double) -> [CGRect] {
        let detect = frameIndex % detectEvery == 0
        if detect {
            let request = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, options: [:])
            current = ((try? handler.perform([request])) != nil) ? (request.results ?? []).map(\.boundingBox) : []
            recent.append((time, current))
            recent.removeAll { time - $0.time > Self.hold }
        }
        var result = current
        for entry in recent where entry.time < time {
            for face in entry.faces where !result.contains(where: { $0.insetBy(dx: -$0.width * 0.5, dy: -$0.height * 0.5).intersects(face) }) {
                result.append(face)
            }
        }
        return result
    }
}
