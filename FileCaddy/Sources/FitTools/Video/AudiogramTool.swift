import AVFoundation
import CoreGraphics
import CoreMedia
import CoreText
import CoreVideo
import Foundation
import FitCore
import Speech

/// Audiogram: turns a podcast clip or any sound (or a video's soundtrack) into an MP4 for social
/// posts: a moving waveform, a title, an optional background picture and captions of the speech.
/// The sound is decoded once: it's encoded to AAC for the video and feeds `WaveformEnvelope` in
/// FitCore (levels per frame, Accelerate on the Mac). Frames are drawn with Core Graphics onto a
/// background drawn once and written with AVAssetWriter; captions come from Transcribe's on-device
/// recogniser and are drawn like Make Clips' (when the speech model isn't there, the video is made
/// without them and says so).
public struct AudiogramTool: FileTool {
    public struct Options: ToolOptions {
        public enum Shape: String, Codable, Sendable, CaseIterable {
            /// 1080×1920, for Stories, Reels, TikTok and Shorts.
            case story
            /// 1080×1080, for feeds.
            case square
            /// 1920×1080, for YouTube.
            case wide
        }

        public enum Style: String, Codable, Sendable, CaseIterable {
            /// A row of bars that pulse with the voice.
            case bars
            /// The shape of the sound itself.
            case wave
        }

        public var shape: Shape = .story
        public var style: Style = .bars
        /// Shown at the top. Empty = the file's name.
        public var title: String = ""
        public var showTitle: Bool = true
        public var background: String = "#16133A"
        public var waveColor: String = "#FFFFFF"
        /// A picture behind everything (darkened so the words stay readable). Empty = the colour.
        public var backgroundImage: String = ""
        /// Captions of the speech, made on this Mac.
        public var captions: Bool = true
        /// The speech's language for captions, like "en-US". Empty = the Mac's language.
        public var language: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ s: Shape) -> Options { var o = Options(); o.shape = s; return o }
            var wave = Options(); wave.style = .wave; wave.captions = false
            return [
                ToolPreset("9:16 Story", detail: "Reels, TikTok, Shorts and Stories", Options()),
                ToolPreset("1:1 Square", detail: "Instagram, LinkedIn and X feeds", make(.square)),
                ToolPreset("16:9 Wide", detail: "YouTube", make(.wide)),
                ToolPreset("Wave, no captions", detail: "9:16 with the sound's shape, no words", wave),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "audiogram",
        name: "Audiogram",
        summary: "Turn a podcast clip or any sound into a video with a moving waveform, a title and captions, ready for social posts.",
        categories: [.video, .audio],
        accepts: [.audio, .video],
        keywords: ["audiogram", "podcast video", "waveform video", "audio to video", "mp3 to mp4", "sound wave", "visualizer",
                   "visualiser", "audio visualizer", "podcast clip", "reels", "tiktok", "stories", "captions"],
        pickerRank: 67,
        maxParallel: 1
    )

    static let fps = 30.0
    /// Long enough for a whole episode; past that, a clip is the better post.
    static let longest = 3 * 3600.0

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard let backgroundColor = ImageToolSupport.color(from: o.background) else {
            throw ToolFailure("“\(o.background)” isn't a colour.", suggestion: "Use a colour like #16133A.")
        }
        guard let waveColor = ImageToolSupport.color(from: o.waveColor) else {
            throw ToolFailure("“\(o.waveColor)” isn't a colour.", suggestion: "Use a colour like #FFFFFF.")
        }
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else {
            throw ToolFailure("“\(input.lastPathComponent)” has no sound to show.", suggestion: "Audiogram needs a recording, a song or a video with sound.")
        }
        try source.requireDuration()
        guard source.duration <= Self.longest else {
            throw ToolFailure("“\(input.lastPathComponent)” is \(TimeCode.format(source.duration.rounded())) long; Audiogram makes videos up to 3 hours.",
                              suggestion: "Cut out the part to share with Trim first.")
        }
        var picture: CGImage?
        let imagePath = (o.backgroundImage as NSString).expandingTildeInPath
        if !imagePath.isEmpty {
            let url = URL(fileURLWithPath: imagePath)
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ToolFailure("Couldn't find the background picture “\(url.lastPathComponent)”.", suggestion: "Choose it again, or clear it to use a colour.")
            }
            picture = try ImageIOSupport.load(url, maxPixelSize: 1_920).image
        }

        let size = Self.size(o.shape)
        let layout = Layout(size: size, shape: o.shape)

        // 1. The sound: AAC for the video, and the levels for the waveform.
        job.status("Reading the sound…")
        let rate = AudioSettings.aacSampleRate(for: source.audioSampleRate > 0 ? source.audioSampleRate : 44_100)
        let channels = min(2, max(1, source.audioChannels))
        let bitrate = AudioSettings.aacBitrate(requested: channels == 1 ? 128_000 : 192_000, sampleRate: rate, channels: channels)
        let soundURL = job.scratchFile(ext: "m4a")
        defer { try? FileManager.default.removeItem(at: soundURL) }
        let soundWriter = try PCMFileWriter(url: soundURL, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: bitrate,
        ])
        var envelope = WaveformEnvelope(sampleRate: rate, frameRate: Self.fps, slices: layout.slices)
        try PCMDecoder.read(source, sampleRate: rate, channels: channels, progress: { job.progress($0 * 0.15) }) { block in
            try soundWriter.write(block)
            guard let n = block.first?.count, n > 0 else { return }
            if block.count == 1 {
                envelope.process(block[0])
            } else {
                var mono = [Float](repeating: 0, count: n)
                let scale = 1 / Float(block.count)
                for channel in block {
                    for i in 0..<min(n, channel.count) { mono[i] += channel[i] * scale }
                }
                envelope.process(mono)
            }
        }
        soundWriter.close()
        envelope.finish()

        // 2. Captions, when the speech model is there.
        var notes: [String] = []
        var chunks: [CaptionChunk] = []
        var separator = " "
        if o.captions {
            do {
                let recognizer = try await SpeechAccess.recognizer(language: o.language)
                separator = Transcript.separator(forLanguage: recognizer.locale.identifier)
                job.status("Listening for the words…")
                let words = try await TranscribeTool.recognise(source, recognizer: recognizer) { job.progress(0.15 + $0 * 0.25) }
                var style = CaptionLayout.Style()
                style.separator = separator
                chunks = CaptionLayout.chunks(words, style: style)
                if chunks.isEmpty { notes.append("No captions: no speech was found.") }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                notes.append(Self.captionsSkipped(ToolFailure.from(error)))
            }
        }
        let captionStart = o.captions ? 0.4 : 0.15

        // 3. The frames.
        job.status("Drawing the video…")
        let title: String = {
            guard o.showTitle else { return "" }
            let typed = o.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed.isEmpty { return typed }
            return input.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        }()
        let backdrop = try Self.backdrop(size: size, color: backgroundColor, picture: picture, title: title, layout: layout)
        let painter = chunks.isEmpty ? nil : CaptionPainter(chunks: chunks, frame: size, highlight: true, separator: separator, position: .lowerThird)
        let pictureURL = job.scratchFile(ext: "mp4")
        defer { try? FileManager.default.removeItem(at: pictureURL) }
        let frameCount = max(1, Int((source.duration * Self.fps).rounded(.up)))
        try await Self.render(frames: frameCount, size: size, to: pictureURL, envelope: envelope, style: o.style, layout: layout,
                              backdrop: backdrop, wave: waveColor, captions: painter, duration: source.duration) {
            job.progress(captionStart + $0 * (0.95 - captionStart))
        }

        // 4. Picture and sound together, without re-encoding either.
        let output = job.output(for: input, suffix: "-audiogram", ext: "mp4")
        let video = try await MediaSource.load(pictureURL)
        try await SoundtrackSwap.replaceAudio(of: video, with: soundURL, to: output, fileType: .mp4) { job.progress(0.95 + $0 * 0.05) }
        job.progress(1)

        let shapeName: String
        switch o.shape {
        case .story: shapeName = "9:16"
        case .square: shapeName = "1:1"
        case .wide: shapeName = "16:9"
        }
        var summary = "\(shapeName), \(Int(size.width))×\(Int(size.height)), \(TimeCode.format(source.duration.rounded()))"
        if !chunks.isEmpty { summary += ", with captions" }
        notes.insert(summary + ".", at: 0)
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(.h264) + " · AAC sound")
    }

    static func size(_ shape: Options.Shape) -> CGSize {
        switch shape {
        case .story: return CGSize(width: 1_080, height: 1_920)
        case .square: return CGSize(width: 1_080, height: 1_080)
        case .wide: return CGSize(width: 1_920, height: 1_080)
        }
    }

    /// Why there are no captions; the video is still made.
    static func captionsSkipped(_ failure: ToolFailure) -> String {
        if Bundle.main.object(forInfoDictionaryKey: SpeechAccess.usageKey) == nil {
            return "No captions: speech recognition only works in the FileCaddy app, not from the command line or AI apps. The video was made without them."
        }
        return "No captions: \(failure.message)" + (failure.suggestion.map { " \($0)" } ?? "")
    }

    /// Where things go in the frame (Core Graphics coordinates, origin bottom-left).
    struct Layout {
        let size: CGSize
        /// The title's box.
        let titleRect: CGRect
        /// The waveform's middle line and how tall it can get.
        let waveY: CGFloat
        let waveHeight: CGFloat
        let waveLeft: CGFloat
        let waveWidth: CGFloat
        let bars: Int
        let slices: Int
        /// The playing-position line near the bottom.
        let progressY: CGFloat

        init(size: CGSize, shape: Options.Shape) {
            self.size = size
            let W = size.width, H = size.height
            switch shape {
            case .story:
                titleRect = CGRect(x: W * 0.08, y: H * 0.68, width: W * 0.84, height: H * 0.18)
                waveY = H * 0.52
                waveHeight = H * 0.15
                bars = 25
            case .square:
                titleRect = CGRect(x: W * 0.08, y: H * 0.68, width: W * 0.84, height: H * 0.24)
                waveY = H * 0.47
                waveHeight = H * 0.24
                bars = 29
            case .wide:
                titleRect = CGRect(x: W * 0.1, y: H * 0.70, width: W * 0.8, height: H * 0.2)
                waveY = H * 0.47
                waveHeight = H * 0.26
                bars = 45
            }
            waveLeft = W * 0.1
            waveWidth = W * 0.8
            slices = 96
            progressY = H * 0.04
        }
    }

    // MARK: Drawing

    static func context(width: Int, height: Int, data: UnsafeMutableRawPointer? = nil, bytesPerRow: Int = 0) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    /// The parts that never change: the colour or picture, and the title.
    static func backdrop(size: CGSize, color: CGColor, picture: CGImage?, title: String, layout: Layout) throws -> CGImage {
        let W = Int(size.width), H = Int(size.height)
        guard let ctx = context(width: W, height: H) else { throw ToolFailure("Not enough memory to draw the video.") }
        let full = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.setFillColor(color)
        ctx.fill(full)
        if let picture {
            // Cover the frame, then darken so the waveform and words stand out.
            let scale = max(CGFloat(W) / CGFloat(picture.width), CGFloat(H) / CGFloat(picture.height))
            let w = CGFloat(picture.width) * scale, h = CGFloat(picture.height) * scale
            ctx.interpolationQuality = .high
            ctx.draw(picture, in: CGRect(x: (CGFloat(W) - w) / 2, y: (CGFloat(H) - h) / 2, width: w, height: h))
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.5))
            ctx.fill(full)
        }
        if !title.isEmpty { drawTitle(title, in: layout.titleRect, ctx: ctx) }
        guard let image = ctx.makeImage() else { throw ToolFailure("Not enough memory to draw the video.") }
        return image
    }

    /// Up to three centred lines of bold white text, made smaller until they fit the box.
    static func drawTitle(_ title: String, in box: CGRect, ctx: CGContext) {
        let words = title.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return }
        var fontSize = min(box.height / 2.4, box.width / 9)
        for _ in 0..<12 {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
            ]
            func line(_ s: String) -> CTLine {
                CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes) as CFAttributedString)
            }
            func width(_ s: String) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line(s), nil, nil, nil)) }
            // Greedy wrap.
            var lines: [String] = []
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : current + " " + word
                if width(candidate) <= box.width || current.isEmpty {
                    current = candidate
                } else {
                    lines.append(current)
                    current = word
                }
            }
            if !current.isEmpty { lines.append(current) }
            let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
            let lineHeight = (ascent + descent) * 1.12
            let fits = lines.count <= 3 && lines.allSatisfy { width($0) <= box.width } && lineHeight * CGFloat(lines.count) <= box.height
            if fits || fontSize < 24 {
                var shown = Array(lines.prefix(3))
                if lines.count > 3, var last = shown.popLast() {
                    while !last.isEmpty && width(last + "…") > box.width { last.removeLast() }
                    shown.append(last + "…")
                }
                let blockHeight = lineHeight * CGFloat(shown.count)
                var baseline = box.midY + blockHeight / 2 - ascent
                ctx.saveGState()
                ctx.textMatrix = .identity
                ctx.setShadow(offset: CGSize(width: 0, height: -fontSize * 0.04), blur: fontSize * 0.2, color: CGColor(gray: 0, alpha: 0.45))
                for text in shown {
                    let l = line(text)
                    let w = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
                    ctx.textPosition = CGPoint(x: box.midX - w / 2, y: baseline)
                    CTLineDraw(l, ctx)
                    baseline -= lineHeight
                }
                ctx.restoreGState()
                return
            }
            fontSize *= 0.88
        }
    }

    /// One frame: the backdrop, the waveform for frame `k`, the caption and the playing position.
    static func drawFrame(_ k: Int, ctx: CGContext, backdrop: CGImage, envelope: WaveformEnvelope, style: Options.Style, layout: Layout,
                          wave: CGColor, caption: CaptionPainter.Caption?, fraction: Double) {
        let W = layout.size.width
        ctx.draw(backdrop, in: CGRect(origin: .zero, size: layout.size))
        ctx.setFillColor(wave)
        switch style {
        case .bars:
            let values = envelope.bars(at: k, count: layout.bars, framesPerStep: 2)
            let step = layout.waveWidth / CGFloat(layout.bars)
            let barWidth = step * 0.58
            let minHeight = barWidth
            for (i, v) in values.enumerated() {
                let h = minHeight + CGFloat(v) * (layout.waveHeight - minHeight)
                let x = layout.waveLeft + CGFloat(i) * step + (step - barWidth) / 2
                let rect = CGRect(x: x, y: layout.waveY - h / 2, width: barWidth, height: h)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
            }
            ctx.fillPath()
        case .wave:
            let shape = k >= 0 && k < envelope.shapes.count ? envelope.shapes[k] : []
            let n = shape.count
            guard n > 1 else { break }
            let half = layout.waveHeight / 2
            let level = CGFloat(envelope.level(at: k))
            let path = CGMutablePath()
            let dx = layout.waveWidth / CGFloat(n - 1)
            // Taper the ends so the wave meets the line smoothly.
            func y(_ i: Int) -> CGFloat {
                let edge = sin(Double.pi * Double(i) / Double(n - 1))
                return max(2, CGFloat(shape[i]) * half * (0.35 + 0.65 * level) * CGFloat(edge))
            }
            path.move(to: CGPoint(x: layout.waveLeft, y: layout.waveY))
            for i in 0..<n { path.addLine(to: CGPoint(x: layout.waveLeft + CGFloat(i) * dx, y: layout.waveY + y(i))) }
            for i in stride(from: n - 1, through: 0, by: -1) {
                path.addLine(to: CGPoint(x: layout.waveLeft + CGFloat(i) * dx, y: layout.waveY - y(i)))
            }
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        }
        if let caption {
            ctx.draw(caption.image, in: CGRect(origin: caption.origin, size: CGSize(width: caption.image.width, height: caption.image.height)))
        }
        // Playing position.
        let barLeft = W * 0.08, barWidth = W * 0.84, thickness = max(4, layout.size.height * 0.004)
        ctx.setFillColor(wave.copy(alpha: 0.25) ?? wave)
        ctx.fill(CGRect(x: barLeft, y: layout.progressY, width: barWidth, height: thickness))
        ctx.setFillColor(wave.copy(alpha: 0.9) ?? wave)
        ctx.fill(CGRect(x: barLeft, y: layout.progressY, width: barWidth * CGFloat(min(1, max(0, fraction))), height: thickness))
    }

    static func render(frames: Int, size: CGSize, to url: URL, envelope: WaveformEnvelope, style: Options.Style, layout: Layout,
                       backdrop: CGImage, wave: CGColor, captions: CaptionPainter?, duration: Double,
                       progress: @escaping ProgressSink) async throws {
        let W = Int(size.width), H = Int(size.height)
        try? FileManager.default.removeItem(at: url)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: url, fileType: .mp4) } catch {
            throw ToolFailure("Couldn't start writing the video: \(MediaPump.describe(error)).")
        }
        let bitrate = VideoMath.bitrate(bitsPerPixel: 0.06, size: size, fps: fps)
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
        do {
            for k in 0..<frames {
                try Task.checkCancellation()
                let buffer = try GIFToVideoTool.pixelBuffer(adaptor.pixelBufferPool, width: W, height: H)
                CVPixelBufferLockBaseAddress(buffer, [])
                guard let ctx = context(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                                        data: CVPixelBufferGetBaseAddress(buffer), bytesPerRow: CVPixelBufferGetBytesPerRow(buffer)) else {
                    CVPixelBufferUnlockBaseAddress(buffer, [])
                    throw ToolFailure("Not enough memory to draw the video.")
                }
                let t = Double(k) / fps
                drawFrame(k, ctx: ctx, backdrop: backdrop, envelope: envelope, style: style, layout: layout, wave: wave,
                          caption: captions?.caption(at: t), fraction: duration > 0 ? t / duration : 0)
                CVPixelBufferUnlockBaseAddress(buffer, [])
                try await GIFToVideoTool.waitUntilReady(input, writer)
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: CMTimeScale(fps))) else {
                    throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
                }
                if k % 15 == 0 { progress(Double(k) / Double(frames)) }
            }
            input.markAsFinished()
            writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(fps)))
            await writer.finishWriting()
        } catch {
            writer.cancelWriting()
            throw error
        }
        guard writer.status == .completed else {
            throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
        }
        progress(1)
    }
}
