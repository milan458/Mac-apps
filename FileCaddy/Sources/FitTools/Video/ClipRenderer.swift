import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreText
import CoreVideo
import Foundation
import FitCore
import Vision

/// Everything one clip needs to be drawn: its frame, where the crop sits over time, and its captions.
struct ClipRenderSpec {
    var outputSize: CGSize
    var fill: MakeClipsTool.Options.Fill
    /// The part of the source frame kept when cropping, in display pixels.
    var cropSize: CGSize
    /// Crop centre over time (file seconds, fractions of the frame). Empty = the middle.
    var pathX: [ReframePath.Keyframe]
    var pathY: [ReframePath.Keyframe]
    /// Captions on the clip's own clock (0 = the clip's first frame).
    var captions: [CaptionChunk]
    var highlightWords: Bool
    var separator: String
    var frameRate: Double
    var videoBitrate: Double
    var keepAudio: Bool
    /// Caption size relative to Make Clips' big captions, and where they sit (Burn in Subtitles).
    var captionScale: CGFloat = 1
    var captionPosition: CaptionPainter.Position = .lowerThird
    /// Resize & Crop Video keeps the user's format; Make Clips and Burn in Subtitles write H.264 MP4.
    var codec: VideoCodec = .h264
    var container: VideoContainer = .mp4
}

/// Renders one clip: reads the section upright (AVFoundation applies the rotation), re-frames each
/// frame with Core Image (moving crop, or the whole picture on a blurred copy), draws the current
/// caption on it, and encodes H.264 + AAC.
enum ClipRenderer {
    static func render(_ source: MediaSource, video: VideoTrackInfo, clip: ClipRange, spec: ClipRenderSpec, to url: URL,
                       progress: @escaping ProgressSink) async throws {
        try? FileManager.default.removeItem(at: url)
        let display = video.displaySize
        let outW = VideoMath.even(Double(spec.outputSize.width))
        let outH = VideoMath.even(Double(spec.outputSize.height))
        let out = CGSize(width: outW, height: outH)

        // Read frames only as large as the result needs (a 4K source becomes ~1080p first).
        let needed: Double
        switch spec.fill {
        case .crop:
            needed = max(Double(out.width / max(1, spec.cropSize.width)), Double(out.height / max(1, spec.cropSize.height)))
        case .blur, .bars:
            needed = min(Double(out.width / max(1, display.width)), Double(out.height / max(1, display.height)))
        }
        let readScale = min(1, max(0.05, needed))
        let renderSize = CGSize(width: VideoMath.even(Double(display.width) * readScale),
                                height: VideoMath.even(Double(display.height) * readScale))

        let fps = max(1, min(spec.frameRate, 120))
        let natural = CGRect(origin: .zero, size: video.naturalSize).applying(video.transform)
        var t = video.transform.concatenating(CGAffineTransform(translationX: -natural.minX, y: -natural.minY))
        t = t.concatenating(CGAffineTransform(scaleX: renderSize.width / display.width, y: renderSize.height / display.height))
        let composition = AVMutableVideoComposition()
        composition.renderSize = renderSize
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
            writer = try AVAssetWriter(outputURL: url, fileType: spec.container.fileType)
        } catch {
            throw ToolFailure("Couldn't start processing “\(source.url.lastPathComponent)”: \(MediaPump.describe(error))")
        }
        let range = CMTimeRange(start: CMTime(seconds: clip.start, preferredTimescale: 600),
                                end: CMTime(seconds: clip.end, preferredTimescale: 600))
        reader.timeRange = range

        let videoOut = AVAssetReaderVideoCompositionOutput(
            videoTracks: [video.track],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        videoOut.videoComposition = composition
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { throw ToolFailure("Couldn't read the video track of “\(source.url.lastPathComponent)”.") }
        reader.add(videoOut)

        let settings = VideoEncodeSettings(codec: spec.codec, container: spec.container, videoBitrate: spec.videoBitrate, outputSize: out,
                                           frameRate: fps, audioBitrate: spec.keepAudio ? 192_000 : nil)
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: spec.codec.avCodec,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: VideoTranscoder.compressionProperties(settings, fps: fps),
        ])
        videoIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoIn) else {
            throw ToolFailure("This Mac can't encode \(spec.codec == .hevc ? "HEVC" : "H.264") at \(outW)×\(outH).")
        }
        writer.add(videoIn)

        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOut, videoIn)]
        VideoTranscoder.addAudio(source, settings: settings, reader: reader, writer: writer, pairs: &pairs)
        writer.shouldOptimizeForNetworkUse = true

        let composer = try FrameComposer(spec: spec, renderSize: renderSize, readScale: readScale, outputSize: out, clipStart: clip.start)
        do {
            try await MediaPump.run(reader: reader, writer: writer, pairs: pairs, start: range.start, duration: clip.duration,
                                    sourceName: source.url.lastPathComponent, progress: progress,
                                    transform: { composer.process($0) })
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: url)
            if let failure = composer.failure { throw failure }
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}

/// Builds each output frame from a source frame. Called on the pump's queue, one frame at a time.
final class FrameComposer: @unchecked Sendable {
    private let spec: ClipRenderSpec
    private let renderSize: CGSize
    private let readScale: Double
    private let outputSize: CGSize
    private let clipStart: Double
    private let context: CIContext
    private let pool: CVPixelBufferPool
    private let captions: CaptionPainter?
    private let lock = NSLock()
    private var _failure: ToolFailure?

    /// Why the last frame couldn't be made, when `process` returned nil.
    var failure: ToolFailure? { lock.lock(); defer { lock.unlock() }; return _failure }

    init(spec: ClipRenderSpec, renderSize: CGSize, readScale: Double, outputSize: CGSize, clipStart: Double) throws {
        self.spec = spec
        self.renderSize = renderSize
        self.readScale = readScale
        self.outputSize = outputSize
        self.clipStart = clipStart
        // No colour management: pixels go through as they are, so colours match the original.
        context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
        var made: CVPixelBufferPool?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(outputSize.width),
            kCVPixelBufferHeightKey as String: Int(outputSize.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &made)
        guard let made else { throw ToolFailure("Couldn't prepare \(Int(outputSize.width))×\(Int(outputSize.height)) frames on this Mac.") }
        pool = made
        captions = spec.captions.isEmpty ? nil
            : CaptionPainter(chunks: spec.captions, frame: outputSize, highlight: spec.highlightWords, separator: spec.separator,
                             scale: spec.captionScale, position: spec.captionPosition)
    }

    private func fail(_ message: String) -> CMSampleBuffer? {
        lock.lock(); _failure = ToolFailure(message, suggestion: "Please send us this message; it names the exact problem."); lock.unlock()
        return nil
    }

    func process(_ sample: CMSampleBuffer) -> CMSampleBuffer? {
        guard let source = CMSampleBufferGetImageBuffer(sample) else { return fail("A frame of the video couldn't be read.") }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        let time = pts.seconds.isFinite ? pts.seconds : clipStart
        let image = compose(CIImage(cvPixelBuffer: source, options: [.colorSpace: NSNull()]), time: time)

        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        guard let buffer else { return fail("Ran out of memory for video frames.") }
        context.render(image, to: buffer)

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return fail("Couldn't describe a re-framed video frame.") }
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sample), presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &result)
        guard let result else { return fail("Couldn't hand a re-framed frame to the encoder.") }
        return result
    }

    /// The output frame at `time` (file seconds), in Core Image's bottom-left coordinates.
    func compose(_ image: CIImage, time: Double) -> CIImage {
        let W = renderSize.width, H = renderSize.height
        let outW = outputSize.width, outH = outputSize.height
        let outRect = CGRect(origin: .zero, size: outputSize)
        var frame: CIImage

        switch spec.fill {
        case .crop:
            let cw = min(W, spec.cropSize.width * CGFloat(readScale))
            let ch = min(H, spec.cropSize.height * CGFloat(readScale))
            let cx = CGFloat(spec.pathX.isEmpty ? 0.5 : ReframePath.value(at: time, in: spec.pathX)) * W
            let cy = CGFloat(spec.pathY.isEmpty ? 0.5 : ReframePath.value(at: time, in: spec.pathY)) * H
            let x = min(W - cw, max(0, cx - cw / 2))
            let top = min(H - ch, max(0, cy - ch / 2))
            let bottom = H - top - ch
            let move = CGAffineTransform(translationX: -x, y: -bottom)
                .concatenating(CGAffineTransform(scaleX: outW / max(1, cw), y: outH / max(1, ch)))
            frame = image.clampedToExtent().transformed(by: move).cropped(to: outRect)
        case .bars:
            let fit = min(outW / W, outH / H)
            frame = image.transformed(by: CGAffineTransform(scaleX: fit, y: fit)
                .concatenating(CGAffineTransform(translationX: (outW - W * fit) / 2, y: (outH - H * fit) / 2)))
        case .blur:
            let fit = min(outW / W, outH / H)
            let cover = max(outW / W, outH / H)
            let front = image.transformed(by: CGAffineTransform(scaleX: fit, y: fit)
                .concatenating(CGAffineTransform(translationX: (outW - W * fit) / 2, y: (outH - H * fit) / 2)))
            // Blur a small copy (much faster, and just as soft), then scale it up to cover the frame.
            let small: CGFloat = 0.2
            let back = image.transformed(by: CGAffineTransform(scaleX: cover * small, y: cover * small))
                .clampedToExtent()
                .applyingGaussianBlur(sigma: 10)
                .transformed(by: CGAffineTransform(scaleX: 1 / small, y: 1 / small)
                    .concatenating(CGAffineTransform(translationX: (outW - W * cover) / 2, y: (outH - H * cover) / 2)))
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.12, kCIInputSaturationKey: 1.1])
                .cropped(to: outRect)
            frame = front.composited(over: back)
        }

        if let captions, let caption = captions.caption(at: time - clipStart) {
            frame = CIImage(cgImage: caption.image, options: [.colorSpace: NSNull()])
                .transformed(by: CGAffineTransform(translationX: caption.origin.x, y: caption.origin.y))
                .composited(over: frame)
        }
        return frame.composited(over: CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: outRect)).cropped(to: outRect)
    }
}

/// Draws captions the way short videos show them: big, bold and white with a dark outline and
/// shadow, centred in the lower third but above where TikTok, Reels and Shorts put their buttons
/// and descriptions. The word being spoken can be highlighted.
final class CaptionPainter {
    struct Caption {
        let image: CGImage
        /// Bottom-left corner in the output frame (Core Image coordinates, origin bottom-left).
        let origin: CGPoint
    }

    /// Where captions sit: Make Clips' lower third, clear of the platforms' buttons, or close to
    /// the bottom or top edge like ordinary subtitles.
    enum Position {
        case lowerThird, bottom, top
    }

    static let highlightColor = CGColor(red: 1, green: 0.83, blue: 0.1, alpha: 1)

    private let chunks: [CaptionChunk]
    private let frame: CGSize
    private let highlight: Bool
    private let separator: String
    private let scale: CGFloat
    private let position: Position
    private var index = 0
    private var cachedKey: (chunk: Int, word: Int?)?
    private var cached: Caption?

    init(chunks: [CaptionChunk], frame: CGSize, highlight: Bool, separator: String, scale: CGFloat = 1, position: Position = .lowerThird) {
        self.chunks = chunks
        self.frame = frame
        self.highlight = highlight
        self.separator = separator
        self.scale = max(0.2, min(scale, 3))
        self.position = position
    }

    /// Font size in pixels for a frame: about 6.6% of its shorter side (71 px on a 1080-wide clip).
    static func fontSize(for frame: CGSize) -> CGFloat {
        max(14, min(frame.width, frame.height) * 0.066)
    }

    /// Where the bottom of the caption block sits, as a fraction of the height from the bottom.
    /// Tall frames keep clear of the platforms' captions and buttons (about the bottom quarter).
    static func bottomMargin(for frame: CGSize) -> CGFloat {
        frame.height / max(1, frame.width) >= 1.2 ? 0.26 : 0.1
    }

    /// The caption at `time` (clip seconds), drawn once per chunk and highlighted word.
    func caption(at time: Double) -> Caption? {
        // Frames come in order, so move forward from the last caption shown.
        if index >= chunks.count || time < chunks[index].start { index = 0 }
        while index < chunks.count && chunks[index].end <= time { index += 1 }
        guard index < chunks.count, chunks[index].start <= time else { return nil }
        let chunk = chunks[index]
        let word = highlight ? chunk.activeWord(at: time) : nil
        if let key = cachedKey, key.chunk == index, key.word == word, let cached { return cached }
        let made = draw(chunk, highlighted: word)
        cachedKey = (index, word)
        cached = made
        return made
    }

    private func font(size: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    private func line(_ words: [String], first: Int, highlighted: Int?, font: CTFont, stroke: CGFloat?) -> CTLine {
        let text = NSMutableAttributedString()
        for (k, word) in words.enumerated() {
            if k > 0 { text.append(NSAttributedString(string: separator, attributes: attributes(font: font, color: CGColor(gray: 1, alpha: 1), stroke: stroke))) }
            let color = highlighted == first + k ? Self.highlightColor : CGColor(gray: 1, alpha: 1)
            text.append(NSAttributedString(string: word, attributes: attributes(font: font, color: color, stroke: stroke)))
        }
        return CTLineCreateWithAttributedString(text as CFAttributedString)
    }

    private func attributes(font: CTFont, color: CGColor, stroke: CGFloat?) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        if let stroke {
            // A positive width strokes the outline only.
            a[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = NSNumber(value: Double(stroke))
            a[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = CGColor(gray: 0, alpha: 1)
        }
        return a
    }

    private func draw(_ chunk: CaptionChunk, highlighted: Int?) -> Caption? {
        let lines = chunk.lines
        guard !lines.isEmpty else { return nil }
        let maxWidth = frame.width * 0.9
        var size = Self.fontSize(for: frame) * scale
        var font = self.font(size: size)
        func widths(_ font: CTFont) -> [CGFloat] {
            var first = 0
            return lines.map { words in
                defer { first += words.count }
                return CGFloat(CTLineGetTypographicBounds(line(words, first: first, highlighted: nil, font: font, stroke: nil), nil, nil, nil))
            }
        }
        var lineWidths = widths(font)
        if let widest = lineWidths.max(), widest > maxWidth {
            size *= maxWidth / widest
            font = self.font(size: size)
            lineWidths = widths(font)
        }
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let lineHeight = (ascent + descent) * 1.08
        let pad = ceil(size * 0.4)
        let width = Int(ceil((lineWidths.max() ?? 0) + pad * 2))
        let height = Int(ceil(lineHeight * CGFloat(lines.count) + pad * 2))
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.textMatrix = .identity
        ctx.setLineJoin(.round)
        ctx.setShouldAntialias(true)

        var first = 0
        for (k, words) in lines.enumerated() {
            let baseline = CGFloat(height) - pad - CGFloat(k) * lineHeight - ascent
            let x = (CGFloat(width) - lineWidths[k]) / 2
            // Outline with a soft shadow underneath, then the white (or highlighted) letters on top.
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.05), blur: size * 0.22, color: CGColor(gray: 0, alpha: 0.7))
            ctx.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line(words, first: first, highlighted: highlighted, font: font, stroke: 22), ctx)
            ctx.restoreGState()
            ctx.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line(words, first: first, highlighted: highlighted, font: font, stroke: nil), ctx)
            first += words.count
        }
        guard let image = ctx.makeImage() else { return nil }
        let y: CGFloat
        switch position {
        case .lowerThird: y = frame.height * Self.bottomMargin(for: frame) - pad
        case .bottom: y = frame.height * 0.06 - pad
        case .top: y = frame.height * 0.94 + pad - CGFloat(height)
        }
        let origin = CGPoint(x: ((frame.width - CGFloat(width)) / 2).rounded(), y: y.rounded())
        return Caption(image: image, origin: origin)
    }
}

/// Finds the main face a few times a second and turns its positions into a smooth crop path.
enum FaceTracker {
    struct Result {
        var x: [ReframePath.Keyframe]
        var y: [ReframePath.Keyframe]
        /// Samples in which a face was found.
        var facesFound: Int
    }

    /// `window` is the crop's size as a fraction of the frame (width, height).
    static func track(_ source: MediaSource, clip: ClipRange, window: (Double, Double), samplesPerSecond: Double = 4,
                      progress: @escaping ProgressSink) async throws -> Result {
        let generator = AVAssetImageGenerator(asset: source.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let tolerance = CMTime(seconds: 0.5 / samplesPerSecond, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let count = max(2, Int((clip.duration * samplesPerSecond).rounded(.up)) + 1)
        var xs: [ReframePath.Sample] = []
        var ys: [ReframePath.Sample] = []
        var previous: (x: Double, y: Double)?
        var found = 0
        for k in 0..<count {
            try Task.checkCancellation()
            let t = min(clip.end - 0.02, clip.start + Double(k) / samplesPerSecond)
            var center: (x: Double, y: Double)?
            if let frame = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image,
               let face = ReframePath.primary(faces(in: frame), previous: previous) {
                center = (face.centerX, face.centerY)
                previous = center
                found += 1
            }
            xs.append(ReframePath.Sample(time: t, center: center?.x))
            // Keep the face a little above the middle of the crop (eyes about 40% down), like a camera operator would.
            ys.append(ReframePath.Sample(time: t, center: center.map { $0.y + 0.1 * window.1 }))
            progress(Double(k + 1) / Double(count))
        }
        return Result(x: ReframePath.smooth(xs, window: window.0), y: ReframePath.smooth(ys, window: window.1), facesFound: found)
    }

    /// Face boxes in an upright frame, as fractions with the origin top-left.
    static func faces(in image: CGImage) -> [ReframePath.Box] {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch { return [] }
        return (request.results ?? []).filter { $0.confidence >= 0.5 }.map { face in
            let b = face.boundingBox
            return ReframePath.Box(x: Double(b.minX), y: Double(1 - b.maxY), width: Double(b.width), height: Double(b.height))
        }
    }
}
