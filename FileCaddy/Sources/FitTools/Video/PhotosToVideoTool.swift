import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import FitCore
import ImageIO

/// Photos to Video: photos, in the order they were added, become an MP4 slideshow with
/// cross-fades (Core Image's `CIDissolveTransition`), an optional slow zoom and drift (Ken Burns),
/// and music. `SlideshowTimeline` and `KenBurns` in FitCore decide what each frame shows; each
/// photo is read upright (its EXIF orientation applied) at about the frame's size, and at most two
/// are held at once. Music, added with the photos or chosen in the settings, goes on with Replace
/// Audio's own code: repeated to fill the slideshow and faded out at the end.
public struct PhotosToVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Shape: String, Codable, Sendable, CaseIterable {
            /// 1920×1080.
            case wide
            /// 1080×1920.
            case story
            /// 1080×1080.
            case square
        }

        public enum Framing: String, Codable, Sendable, CaseIterable {
            /// Each photo fills the frame (edges trimmed to fit the shape).
            case fill
            /// The whole photo shows, on a blurred copy of itself.
            case fit
        }

        public var shape: Shape = .wide
        public var secondsPerPhoto: Double = 3
        /// Fade from one photo into the next (off: straight cuts).
        public var crossfade: Bool = true
        /// Slow zoom and drift on each photo.
        public var zoom: Bool = true
        public var framing: Framing = .fill
        /// Music to play under the slideshow. Empty = an audio file added with the photos, if any.
        public var musicFile: String = ""
        /// Fade the music out over the last seconds.
        public var fadeOutMusic: Bool = true
        /// File name without extension. Empty = named after the first photo.
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ s: Shape) -> Options { var o = Options(); o.shape = s; return o }
            var quick = Options(); quick.secondsPerPhoto = 1.5
            var still = Options(); still.zoom = false; still.framing = .fit
            return [
                ToolPreset("16:9 Widescreen", detail: "1080p, for YouTube, TVs and laptops", Options()),
                ToolPreset("9:16 Story", detail: "1080×1920, for Reels, TikTok and Stories", make(.story)),
                ToolPreset("1:1 Square", detail: "1080×1080, for feeds", make(.square)),
                ToolPreset("Quick", detail: "1.5 seconds a photo", quick),
                ToolPreset("Whole photos, no zoom", detail: "Nothing cropped, nothing moving", still),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "photos-to-video",
        name: "Photos to Video",
        summary: "Make a slideshow video from your photos, with cross-fades, a slow zoom and music, in the order you add them.",
        categories: [.video, .images],
        accepts: [.image, .audio],
        mode: .combine,
        keywords: ["slideshow maker", "slideshow", "photos to video", "pictures to video", "images to video", "photo video",
                   "ken burns", "music video", "montage", "jpg to mp4", "photo slideshow with music"],
        pickerRank: 58,
        maxParallel: 1
    )

    static let fps = 30.0
    static let maxPhotos = 1_000
    static let secondsRange = 0.5...60.0

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard o.secondsPerPhoto.isFinite, Self.secondsRange.contains(o.secondsPerPhoto) else {
            throw ToolFailure("Each photo has to show for between 0.5 and 60 seconds.")
        }
        var photos = job.inputs.filter { FileKind.of($0) == .image }
        let audios = job.inputs.filter { FileKind.of($0) == .audio }
        guard !photos.isEmpty else {
            throw ToolSkip("Add the photos for the slideshow\(audios.isEmpty ? "" : " along with the music").")
        }
        guard photos.count <= Self.maxPhotos else {
            throw ToolFailure("That's \(photos.count) photos; a slideshow here can have up to \(Self.maxPhotos).", suggestion: "Make it in parts.")
        }
        var notes: [String] = []
        let unreadable = photos.filter { url in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return true }
            return CGImageSourceGetCount(src) == 0
        }
        if !unreadable.isEmpty {
            photos.removeAll { unreadable.contains($0) }
            let names = unreadable.prefix(3).map { "“\($0.lastPathComponent)”" }.joined(separator: ", ")
            notes.append("Left out \(unreadable.count) photo\(unreadable.count == 1 ? "" : "s") that couldn't be opened: \(names).")
            guard !photos.isEmpty else { throw ToolFailure("None of the photos could be opened.", suggestion: "Check they open in Preview.") }
        }

        // Music: chosen in the settings, else one added with the photos.
        var music: URL?
        let path = (o.musicFile as NSString).expandingTildeInPath
        if !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ToolFailure("Couldn't find the music “\(url.lastPathComponent)”.", suggestion: "Choose it again, or add it with the photos.")
            }
            guard FileKind.of(url) == .audio else {
                throw ToolFailure("“\(url.lastPathComponent)” isn't an audio file.", suggestion: "Choose an MP3, M4A, WAV or similar.")
            }
            music = url
            if !audios.isEmpty { notes.append("Used the music chosen in the settings, not the audio added with the photos.") }
        } else if let first = audios.first {
            music = first
            if audios.count > 1 { notes.append("Used “\(first.lastPathComponent)” for the music; a slideshow takes one audio file.") }
        }

        let size = Self.size(o.shape)
        let timeline = SlideshowTimeline(count: photos.count, secondsPerPhoto: o.secondsPerPhoto,
                                         crossfade: o.crossfade ? min(0.8, o.secondsPerPhoto * 0.35) : 0)
        let base: String = {
            let typed = o.outputName.trimmingCharacters(in: .whitespacesAndNewlines)
            return typed.isEmpty ? photos[0].deletingPathExtension().lastPathComponent + "-slideshow" : OutputNaming.sanitize(typed)
        }()
        let finalName = base + ".mp4"
        let silent = job.output(named: "picture-\(UUID().uuidString).mp4")
        let musicShare = music == nil ? 0.0 : 0.15

        job.status("Making the slideshow…")
        let renderer = SlideshowRenderer(photos: photos, size: size, timeline: timeline, zoom: o.zoom, framing: o.framing)
        try await renderer.render(to: silent) { job.progress($0 * (1 - musicShare)) }
        if !renderer.failed.isEmpty {
            let names = renderer.failed.prefix(3).map { "“\($0.lastPathComponent)”" }.joined(separator: ", ")
            notes.append("Couldn't draw \(names), so the photo before stays on screen instead.")
        }

        var detail = EncoderInfo.detail(.h264)
        var result = ProducedFile(url: silent, preferredName: finalName)
        if let music {
            job.status("Adding the music…")
            var options = ReplaceAudioTool.Options()
            options.mode = .replace
            options.loop = true
            options.fadeOut = o.fadeOutMusic
            let product = try await ReplaceAudioTool().run(ToolJob(inputs: [silent, music], options: options, workDirectory: job.workDirectory,
                                                                    progress: { job.progress((1 - musicShare) + $0 * musicShare) }))
            guard let file = product.files.first else { throw ToolFailure("Couldn't put the music on the slideshow.") }
            result = ProducedFile(url: file.url, preferredName: finalName)
            try? FileManager.default.removeItem(at: silent)
            notes += product.notes.map {
                $0.replacingOccurrences(of: "“\(silent.lastPathComponent)”", with: "the slideshow")
            }
            detail += " · AAC sound"
        }
        job.progress(1)

        let shapeName: String
        switch o.shape {
        case .wide: shapeName = "16:9"
        case .story: shapeName = "9:16"
        case .square: shapeName = "1:1"
        }
        let each = o.secondsPerPhoto == o.secondsPerPhoto.rounded() ? "\(Int(o.secondsPerPhoto)) s" : String(format: "%.1f s", o.secondsPerPhoto)
        notes.insert("\(photos.count) photo\(photos.count == 1 ? "" : "s"), \(each) each, \(TimeCode.format(timeline.duration.rounded())) · \(shapeName) \(Int(size.width))×\(Int(size.height))", at: 0)
        return ToolProduct(files: [result], notes: notes, detail: detail)
    }

    static func size(_ shape: Options.Shape) -> CGSize {
        switch shape {
        case .wide: return CGSize(width: 1_920, height: 1_080)
        case .story: return CGSize(width: 1_080, height: 1_920)
        case .square: return CGSize(width: 1_080, height: 1_080)
        }
    }
}

/// Draws the slideshow frame by frame with Core Image and writes it with AVAssetWriter.
final class SlideshowRenderer {
    let photos: [URL]
    let size: CGSize
    let timeline: SlideshowTimeline
    let zoom: Bool
    let framing: PhotosToVideoTool.Options.Framing
    /// Photos that couldn't be decoded while drawing.
    private(set) var failed: [URL] = []

    private let context = CIContext(options: [.cacheIntermediates: false])
    private var cache: [Int: CIImage] = [:]
    private var lastGood: CIImage?

    init(photos: [URL], size: CGSize, timeline: SlideshowTimeline, zoom: Bool, framing: PhotosToVideoTool.Options.Framing) {
        self.photos = photos
        self.size = size
        self.timeline = timeline
        self.zoom = zoom
        self.framing = framing
    }

    /// Photo `index`, upright and about the frame's size (a little more, for the zoom).
    private func image(_ index: Int) -> CIImage {
        if let cached = cache[index] { return cached }
        // Only the photos on screen now and next are kept.
        for key in cache.keys where key < index - 1 { cache[key] = nil }
        let longest = Int((max(size.width, size.height) * 1.25).rounded())
        let made: CIImage
        if let loaded = try? ImageIOSupport.load(photos[index], maxPixelSize: longest) {
            made = CIImage(cgImage: loaded.image)
            lastGood = made
        } else {
            if !failed.contains(photos[index]) { failed.append(photos[index]) }
            made = lastGood ?? CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: CGRect(origin: .zero, size: size))
        }
        cache[index] = made
        return made
    }

    /// Photo `index` placed in the frame, `progress` of the way through its zoom.
    private func placed(_ index: Int, progress: Double) -> CIImage {
        let photo = image(index)
        let extent = photo.extent
        let W = size.width, H = size.height
        let w = max(1, extent.width), h = max(1, extent.height)
        let motion = zoom ? KenBurns.motion(index: index, progress: progress) : KenBurns.Motion(scale: 1, dx: 0, dy: 0)
        let frame = CGRect(origin: .zero, size: size)
        let origin = CGAffineTransform(translationX: -extent.minX, y: -extent.minY)

        func position(_ scale: CGFloat) -> CIImage {
            let sw = w * scale, sh = h * scale
            // Centred, then drifted across whatever spare room the zoom gives.
            let x = (W - sw) / 2 + (sw > W ? -(sw - W) / 2 * CGFloat(motion.dx) : 0)
            let y = (H - sh) / 2 + (sh > H ? -(sh - H) / 2 * CGFloat(motion.dy) : 0)
            return photo.transformed(by: origin.concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: x, y: y)))
        }

        switch framing {
        case .fill:
            let cover = max(W / w, H / h)
            return position(cover * CGFloat(motion.scale)).cropped(to: frame)
        case .fit:
            let fit = min(W / w, H / h)
            let front = position(fit * CGFloat(motion.scale))
            // A soft, darker copy fills the rest; blurring a small copy is quicker and just as soft.
            let cover = max(W / w, H / h)
            let small: CGFloat = 0.15
            let back = photo.transformed(by: origin.concatenating(CGAffineTransform(scaleX: cover * small, y: cover * small)))
                .clampedToExtent()
                .applyingGaussianBlur(sigma: 8)
                .transformed(by: CGAffineTransform(scaleX: 1 / small, y: 1 / small)
                    .concatenating(CGAffineTransform(translationX: (W - w * cover) / 2, y: (H - h * cover) / 2)))
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.15, kCIInputSaturationKey: 1.05])
                .cropped(to: frame)
            return front.cropped(to: frame).composited(over: back)
        }
    }

    /// The whole frame at `t` seconds.
    private func frame(at t: Double) -> CIImage {
        let moment = timeline.moment(at: t)
        let rect = CGRect(origin: .zero, size: size)
        var picture = placed(moment.index, progress: timeline.progress(of: moment.index, at: t))
        if let next = moment.next, moment.mix > 0 {
            let target = placed(next, progress: timeline.progress(of: next, at: t))
            if let dissolve = CIFilter(name: "CIDissolveTransition", parameters: [
                kCIInputImageKey: picture,
                kCIInputTargetImageKey: target,
                kCIInputTimeKey: moment.mix,
            ]), let mixed = dissolve.outputImage {
                picture = mixed
            }
        }
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: rect)
        return picture.cropped(to: rect).composited(over: black)
    }

    func render(to url: URL, progress: @escaping ProgressSink) async throws {
        let W = Int(size.width), H = Int(size.height)
        let fps = PhotosToVideoTool.fps
        try? FileManager.default.removeItem(at: url)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: url, fileType: .mp4) } catch {
            throw ToolFailure("Couldn't start writing the video: \(MediaPump.describe(error)).")
        }
        let bitrate = VideoMath.bitrate(bitsPerPixel: 0.1, size: size, fps: fps)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: W,
            AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(bitrate),
                AVVideoExpectedSourceFrameRateKey: Int(fps),
                AVVideoMaxKeyFrameIntervalKey: Int(fps * 2),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W,
            kCVPixelBufferHeightKey as String: H,
        ])
        guard writer.canAdd(input) else { throw ToolFailure("This Mac can't encode H.264 at \(W)×\(H).") }
        writer.add(input)
        guard writer.startWriting() else {
            throw ToolFailure("Couldn't start writing the video: \(MediaPump.describe(writer.error)).")
        }
        writer.startSession(atSourceTime: .zero)
        let frames = timeline.frameCount(fps: fps)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        do {
            for k in 0..<frames {
                try Task.checkCancellation()
                let t = Double(k) / fps
                let buffer = try GIFToVideoTool.pixelBuffer(adaptor.pixelBufferPool, width: W, height: H)
                context.render(frame(at: t), to: buffer, bounds: CGRect(origin: .zero, size: size), colorSpace: space)
                try await GIFToVideoTool.waitUntilReady(input, writer)
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: CMTimeScale(fps))) else {
                    throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
                }
                if k % 10 == 0 { progress(Double(k) / Double(frames)) }
            }
            input.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(fps)))
            await writer.finishWriting()
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        guard writer.status == .completed else {
            throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
        }
        progress(1)
    }
}
