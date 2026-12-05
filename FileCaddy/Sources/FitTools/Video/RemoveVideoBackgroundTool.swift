import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import FitCore
import Foundation
import Vision

/// Remove Video Background: cuts the people out of a video, frame by frame, on this Mac. Vision's
/// person segmentation (balanced quality) makes a mask for each frame; `MaskSmoothing` (FitCore)
/// steadies it between frames so edges don't flicker; Core Image puts the person over a new
/// background: see-through (HEVC with alpha in a .mov), green screen, a blur of the original, white
/// or a picture. The sound is kept. Reads and writes with the same AVFoundation helpers as the
/// other video tools.
public struct RemoveVideoBackgroundTool: FileTool {
    public struct Options: ToolOptions {
        /// "transparent", "green", "blur", "white" or "picture".
        public var background: String = "transparent"
        /// The picture to put behind the person, for "picture".
        public var picture: String = ""
        /// "fast", "balanced" or "accurate" (slowest, finest hair).
        public var quality: String = "balanced"
        /// Steadies the cut-out edge between frames (0 = none, 1 = most).
        public var steadiness: Double = 0.5

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var green = Options(); green.background = "green"
            var blur = Options(); blur.background = "blur"
            var white = Options(); white.background = "white"
            var picture = Options(); picture.background = "picture"
            return [
                ToolPreset("Transparent", detail: "HEVC with alpha (.mov) for editing apps", Options()),
                ToolPreset("Green screen", detail: "Key it out in any editor", green),
                ToolPreset("Blurred background", detail: "Like portrait mode", blur),
                ToolPreset("White background", detail: "Clean and plain", white),
                ToolPreset("Picture background", detail: "Pick a picture to stand in front of", picture),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "remove-video-background",
        name: "Remove Video Background",
        summary: "Cut a person out of a video, or put them on a green screen, a blur or a new picture.",
        categories: [.video],
        accepts: [.video],
        keywords: ["remove background from video", "video background remover", "green screen", "green screen video",
                   "transparent video", "alpha", "cut out", "person", "background", "blur background", "virtual background",
                   "matte", "hevc alpha", "chroma key"],
        pickerRank: 64,
        maxParallel: 1
    )

    enum Backdrop: String {
        case transparent, green, blur, white, picture
    }

    /// Makes a person mask for one upright BGRA frame: 8-bit, row 0 at the top, any size.
    typealias PersonMasker = (CVPixelBuffer) throws -> (bytes: [UInt8], width: Int, height: Int)

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard let backdrop = Backdrop(rawValue: o.background.lowercased()) else {
            throw ToolFailure("“\(o.background)” isn't a background.", suggestion: "Use transparent, green, blur, white or picture.")
        }
        let level: VNGeneratePersonSegmentationRequest.QualityLevel
        switch o.quality.lowercased() {
        case "fast": level = .fast
        case "balanced": level = .balanced
        case "accurate": level = .accurate
        default: throw ToolFailure("“\(o.quality)” isn't a quality.", suggestion: "Use fast, balanced or accurate.")
        }
        guard (0...1).contains(o.steadiness) else { throw ToolFailure("Steadiness goes from 0 to 1.") }
        var picture: CGImage?
        if backdrop == .picture {
            let path = (o.picture as NSString).expandingTildeInPath
            guard !path.isEmpty else {
                throw ToolFailure("Choose a picture to put behind the person.", suggestion: "Pick one under Background picture, or choose another background.")
            }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ToolFailure("The background picture “\(url.lastPathComponent)” isn't there any more.", suggestion: "Pick it again.")
            }
            picture = try ImageIOSupport.load(url, maxPixelSize: 4_096).image
        }

        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let suffix: String
        switch backdrop {
        case .transparent: suffix = "-no-background"
        case .green: suffix = "-green-screen"
        case .blur: suffix = "-blurred-background"
        case .white: suffix = "-white-background"
        case .picture: suffix = "-new-background"
        }
        let out = job.output(for: job.input, suffix: suffix, ext: backdrop == .transparent ? "mov" : "mp4")

        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = level
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let masker: PersonMasker = { buffer in
            let handler = VNImageRequestHandler(cvPixelBuffer: buffer, options: [:])
            do {
                try handler.perform([request])
            } catch {
                throw ToolFailure("Finding people in the video isn't available on this Mac right now.",
                                  suggestion: "Try again after restarting FileCaddy. (\(error.localizedDescription))")
            }
            guard let mask = request.results?.first?.pixelBuffer else {
                throw ToolFailure("Finding people in the video gave no result for a frame.")
            }
            return Self.bytes(of: mask)
        }

        let counts = try await Self.render(source, video: video, to: out, backdrop: backdrop, picture: picture,
                                           steadiness: o.steadiness, masker: masker, progress: job.progress)
        guard counts.withPerson > 0 else {
            try? FileManager.default.removeItem(at: out)
            throw ToolSkip("No person was found in this video. Remove Video Background cuts out people, not objects or pets.")
        }
        var notes: [String] = []
        if counts.withPerson < counts.total {
            notes.append("A person was found in \(counts.withPerson) of \(counts.total) frames; the others show only the new background.")
        }
        switch backdrop {
        case .transparent:
            notes.append("HEVC with alpha in a .mov: Final Cut Pro, iMovie, Keynote, Safari and Motion show it see-through. Some apps show black instead.")
        case .green:
            notes.append("The green is #00B140, the usual chroma-key green.")
        default: break
        }
        notes.append("Check the edges: hair, hands and things people hold can be cut off or keep a halo.")
        let display = video.displaySize
        let codec = backdrop == .transparent ? "HEVC with alpha" : "H.264"
        return ToolProduct(file: out, notes: notes,
                           detail: "\(VideoMath.even(Double(display.width)))×\(VideoMath.even(Double(display.height))) · \(codec) · Vision")
    }

    /// Copies an 8-bit one-channel buffer into bytes, row 0 at the top.
    static func bytes(of buffer: CVPixelBuffer) -> (bytes: [UInt8], width: Int, height: Int) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return ([], 0, 0) }
        var out = [UInt8](repeating: 0, count: w * h)
        let src = base.assumingMemoryBound(to: UInt8.self)
        out.withUnsafeMutableBufferPointer { dst in
            for y in 0..<h {
                memcpy(dst.baseAddress! + y * w, src + y * row, w)
            }
        }
        return (out, w, h)
    }

    /// Reads upright frames, cuts the person out of each and writes the result with the sound.
    static func render(_ source: MediaSource, video: VideoTrackInfo, to out: URL, backdrop: Backdrop, picture: CGImage?,
                       steadiness: Double, masker: @escaping PersonMasker,
                       progress: @escaping ProgressSink) async throws -> (withPerson: Int, total: Int) {
        let display = video.displaySize
        let outW = VideoMath.even(Double(display.width)), outH = VideoMath.even(Double(display.height))
        let size = CGSize(width: outW, height: outH)
        let fps = max(1, min(video.frameRate, 120))
        let transparent = backdrop == .transparent

        // Upright frames at the output size (AVFoundation applies the rotation), as Blur Faces reads them.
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
            writer = try AVAssetWriter(outputURL: out, fileType: transparent ? .mov : .mp4)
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

        let pixelsPerSecond = Double(outW * outH) * fps
        let bitrate = video.dataRate > 0 ? min(max(video.dataRate * 1.15, 1_500_000), 60_000_000) : pixelsPerSecond * 0.12
        let settings = VideoEncodeSettings(codec: transparent ? .hevc : .h264, container: transparent ? .mov : .mp4,
                                           videoBitrate: bitrate, outputSize: size, frameRate: fps, audioBitrate: 192_000)
        var compression = VideoTranscoder.compressionProperties(settings, fps: fps)
        if transparent { compression.removeValue(forKey: AVVideoProfileLevelKey) }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: transparent ? AVVideoCodecType.hevcWithAlpha : AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: compression,
        ])
        videoIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoIn) else {
            throw ToolFailure(transparent ? "This Mac can't make see-through HEVC video at \(outW)×\(outH)."
                                          : "This Mac can't encode H.264 at \(outW)×\(outH).",
                              suggestion: transparent ? "Choose Green screen instead and key it out in your editor." : nil)
        }
        writer.add(videoIn)
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOut, videoIn)]
        VideoTranscoder.addAudio(source, settings: settings, reader: reader, writer: writer, pairs: &pairs)
        writer.shouldOptimizeForNetworkUse = !transparent

        let frames = try PersonMatteFrames(backdrop: backdrop, picture: picture, size: size, steadiness: steadiness, masker: masker)
        do {
            try await MediaPump.run(reader: reader, writer: writer, pairs: pairs, start: .zero, duration: source.duration,
                                    sourceName: source.url.lastPathComponent, progress: progress,
                                    transform: { frames.process($0) })
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: out)
            if let failure = frames.failure { throw failure }
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        return frames.counts
    }
}

/// Cuts the person out of each frame and puts them over the new background. Called on the
/// pump's queue, one frame at a time, in order (the smoothing depends on it).
final class PersonMatteFrames: @unchecked Sendable {
    typealias Backdrop = RemoveVideoBackgroundTool.Backdrop

    private let backdrop: Backdrop
    private let size: CGSize
    private let masker: RemoveVideoBackgroundTool.PersonMasker
    private let context: CIContext
    private let pool: CVPixelBufferPool
    private let background: CIImage?
    private let lock = NSLock()
    private var smoothing: MaskSmoothing
    private var frameIndex = 0
    private var framesWithPerson = 0
    private var _failure: ToolFailure?
    /// A frame counts as showing a person when the mask covers at least this share of it.
    static let personShare = 0.004

    var failure: ToolFailure? { lock.lock(); defer { lock.unlock() }; return _failure }
    var counts: (withPerson: Int, total: Int) { lock.lock(); defer { lock.unlock() }; return (framesWithPerson, frameIndex) }

    init(backdrop: Backdrop, picture: CGImage?, size: CGSize, steadiness: Double,
         masker: @escaping RemoveVideoBackgroundTool.PersonMasker) throws {
        self.backdrop = backdrop
        self.size = size
        self.masker = masker
        smoothing = MaskSmoothing(weight: 1 - 0.75 * min(max(steadiness, 0), 1))
        context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
        let extent = CGRect(origin: .zero, size: size)
        switch backdrop {
        case .green: background = CIImage(color: CIColor(red: 0, green: 177.0 / 255, blue: 64.0 / 255)).cropped(to: extent)
        case .white: background = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: extent)
        case .picture:
            guard let picture else { throw ToolFailure("Choose a picture to put behind the person.") }
            // Fill the frame, cropping the picture's edges as needed.
            let image = CIImage(cgImage: picture)
            let scale = max(size.width / image.extent.width, size.height / image.extent.height)
            let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let dx = (size.width - scaled.extent.width) / 2 - scaled.extent.minX
            let dy = (size.height - scaled.extent.height) / 2 - scaled.extent.minY
            background = scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: extent)
        case .transparent, .blur: background = nil
        }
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

    private func fail(_ failure: ToolFailure) -> CMSampleBuffer? {
        lock.lock(); _failure = failure; lock.unlock()
        return nil
    }

    private func fail(_ message: String) -> CMSampleBuffer? {
        fail(ToolFailure(message, suggestion: "Please send us this message; it names the exact problem."))
    }

    func process(_ sample: CMSampleBuffer) -> CMSampleBuffer? {
        guard let source = CMSampleBufferGetImageBuffer(sample) else { return fail("A frame of the video couldn't be read.") }
        let raw: (bytes: [UInt8], width: Int, height: Int)
        do {
            raw = try masker(source)
        } catch {
            return fail(ToolFailure.from(error))
        }
        guard raw.width > 0, raw.height > 0, raw.bytes.count == raw.width * raw.height else {
            return fail("Finding people in the video gave an empty result for a frame.")
        }
        let steady = smoothing.next(raw.bytes)
        lock.lock()
        frameIndex += 1
        if MaskSmoothing.coverage(steady) >= Self.personShare { framesWithPerson += 1 }
        lock.unlock()

        let frame = CIImage(cvPixelBuffer: source, options: [.colorSpace: NSNull()])
        guard let maskImage = Self.maskImage(steady, width: raw.width, height: raw.height) else {
            return fail("Couldn't prepare the cut-out for a frame.")
        }
        // Stretch the mask to the frame (it is smaller) with smooth edges.
        let mask = maskImage
            .transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(raw.width), y: size.height / CGFloat(raw.height)))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 1.2)
            .cropped(to: frame.extent)
        let behind: CIImage
        switch backdrop {
        case .transparent: behind = CIImage.empty()
        case .blur:
            behind = frame.clampedToExtent().applyingGaussianBlur(sigma: max(8, Double(min(size.width, size.height)) / 40)).cropped(to: frame.extent)
        default: behind = background ?? CIImage.empty()
        }
        guard let blend = CIFilter(name: "CIBlendWithMask") else { return fail("Core Image's mask blend isn't available.") }
        blend.setValue(frame, forKey: kCIInputImageKey)
        blend.setValue(behind, forKey: kCIInputBackgroundImageKey)
        blend.setValue(mask, forKey: kCIInputMaskImageKey)
        guard let image = blend.outputImage?.cropped(to: frame.extent) else { return fail("Couldn't put a frame together.") }

        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        guard let buffer else { return fail("Ran out of memory for video frames.") }
        if backdrop == .transparent {
            // Start from clear, so what the mask leaves out stays see-through.
            context.render(CIImage(color: .clear).cropped(to: frame.extent), to: buffer)
        }
        context.render(image, to: buffer)

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return fail("Couldn't describe a video frame.") }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sample), presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &result)
        guard let result else { return fail("Couldn't hand a frame to the encoder.") }
        return result
    }

    /// A one-channel mask as a Core Image picture, laid out like the video frames (row 0 at the top).
    static func maskImage(_ bytes: [UInt8], width: Int, height: Int) -> CIImage? {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_OneComponent8,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &made)
        guard let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            let row = CVPixelBufferGetBytesPerRow(buffer)
            bytes.withUnsafeBufferPointer { src in
                for y in 0..<height { memcpy(base + y * row, src.baseAddress! + y * width, width) }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
    }
}
