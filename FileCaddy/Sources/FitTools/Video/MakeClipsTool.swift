import AVFoundation
import Foundation
import FitCore
import Speech

/// Turn a long video into short clips for TikTok, Instagram Reels and YouTube Shorts: each marked
/// part becomes its own vertical (or square, or 4:5) video, kept on the speaker's face, with big
/// captions from on-device speech recognition burned in.
///
/// The engine (`makeClips(from:clips:options:workDirectory:progress:)`) takes any local video URL,
/// so a downloaded video can go straight through it too.
public struct MakeClipsTool: FileTool {
    public struct Options: ToolOptions {
        public enum Aspect: String, Codable, Sendable, CaseIterable {
            case original
            case vertical = "9:16"
            case square = "1:1"
            case portrait = "4:5"

            /// Width ÷ height, nil for original.
            public var ratio: Double? {
                switch self {
                case .original: return nil
                case .vertical: return 9.0 / 16.0
                case .square: return 1
                case .portrait: return 4.0 / 5.0
                }
            }
        }

        public enum Reframe: String, Codable, Sendable, CaseIterable {
            /// The middle of the picture.
            case center
            /// Follow the main face, smoothly.
            case faces
        }

        public enum Fill: String, Codable, Sendable, CaseIterable {
            /// Fill the frame, cutting off the sides.
            case crop
            /// The whole picture, on a blurred copy of itself.
            case blur
            /// The whole picture, with black bars (Resize & Crop Video).
            case bars
        }

        public enum Captions: String, Codable, Sendable, CaseIterable {
            case off
            case burnedIn
        }

        public enum CaptionStyle: String, Codable, Sendable, CaseIterable {
            /// The word being spoken is yellow.
            case highlight
            /// All white.
            case plain
        }

        public enum Platform: String, Codable, Sendable, CaseIterable {
            case any, tiktok, reels, shorts

            public var title: String {
                switch self {
                case .any: return "Any"
                case .tiktok: return "TikTok"
                case .reels: return "Instagram Reels"
                case .shorts: return "YouTube Shorts"
                }
            }

            /// Longest video the platform takes, in seconds.
            public var lengthLimit: Double? {
                switch self {
                case .any: return nil
                case .tiktok: return 600
                case .reels, .shorts: return 180
                }
            }
        }

        /// The parts to cut, like "0:12-0:45, 1:30-2:10". Empty = `chunkSeconds` chunks, or the first minute.
        public var clips: String = ""
        /// With no clips marked: cut the whole video into clips this many seconds long. 0 = just the first minute.
        public var chunkSeconds: Int = 0
        public var aspect: Aspect = .vertical
        public var reframe: Reframe = .faces
        public var fill: Fill = .crop
        public var captions: Captions = .burnedIn
        public var captionStyle: CaptionStyle = .highlight
        /// Speech language for captions, like "en-US". Empty = the Mac's language.
        public var language: String = ""
        /// Use "<video name>.srt" (or .vtt) from the same folder for the captions when there is one.
        public var useSubtitleFile: Bool = true
        /// Adds a note when a clip is longer than this platform takes.
        public var platform: Platform = .any
        /// Shorter side of the clips in pixels: 1080 makes 1080×1920 for 9:16.
        public var size: Int = 1080
        /// Keeps the video's frame rate up to this.
        public var maxFrameRate: Int = 60

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func platform(_ p: Platform) -> Options { var o = Options(); o.platform = p; return o }
            var square = Options(); square.aspect = .square
            var portrait = Options(); portrait.aspect = .portrait
            var chunks = Options(); chunks.chunkSeconds = 60
            return [
                ToolPreset("TikTok", detail: "9:16, 1080×1920, captions; up to 10 minutes", platform(.tiktok)),
                ToolPreset("Instagram Reels", detail: "9:16, 1080×1920, captions; up to 3 minutes", platform(.reels)),
                ToolPreset("YouTube Shorts", detail: "9:16, 1080×1920, captions; up to 3 minutes", platform(.shorts)),
                ToolPreset("Square post", detail: "1:1, 1080×1080, for feeds", square),
                ToolPreset("Portrait post", detail: "4:5, 1080×1350, for Instagram and Facebook feeds", portrait),
                ToolPreset("Every minute", detail: "The whole video as 60-second clips", chunks),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "make-clips",
        name: "Make Clips",
        summary: "Cut a long video into vertical clips for TikTok, Reels and Shorts, with captions.",
        categories: [.video],
        accepts: [.video],
        keywords: ["shorts", "reels", "tiktok", "vertical", "9:16", "clip", "clips", "highlights", "captions", "subtitles",
                   "repurpose", "podcast clips", "youtube shorts", "instagram"],
        pickerRank: 42,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        try await Self.makeClips(from: job.input, options: job.options, workDirectory: job.workDirectory, progress: job.progress)
    }

    // MARK: Geometry

    /// The clips' frame size: 9:16 at 1080 is 1080×1920, 1:1 is 1080×1080, 4:5 is 1080×1350.
    /// Original keeps the video's shape, with its shorter side at most `size` (never made bigger).
    public static func outputSize(display: CGSize, aspect: Options.Aspect, size: Int) -> CGSize {
        let s = Double(max(2, size))
        switch aspect {
        case .original: return VideoMath.scaled(display, maxShortSide: size)
        case .vertical: return CGSize(width: VideoMath.even(s), height: VideoMath.even(s * 16 / 9))
        case .square: return CGSize(width: VideoMath.even(s), height: VideoMath.even(s))
        case .portrait: return CGSize(width: VideoMath.even(s), height: VideoMath.even(s * 5 / 4))
        }
    }

    /// The largest part of the frame with the clip's shape (what's kept when cropping).
    public static func cropSize(display: CGSize, aspect: Options.Aspect) -> CGSize {
        guard let ratio = aspect.ratio, display.width > 0, display.height > 0 else { return display }
        return VideoMath.centreCrop(display, ratio: ratio).size
    }

    /// "<video name> clip 3.mp4".
    public static func clipFileName(for input: URL, index: Int) -> String {
        "\(input.deletingPathExtension().lastPathComponent) clip \(index).mp4"
    }

    /// The source frame rate, capped (30 when the file doesn't say).
    static func frameRate(source: Double, max cap: Int) -> Double {
        let fps = source > 1 ? source : 30
        return min(fps, Double(Swift.max(1, cap)))
    }

    /// "<video>.srt" or "<video>.vtt" in the same folder, if there is one.
    static func subtitleFile(for input: URL) -> URL? {
        let base = input.deletingPathExtension()
        for ext in ["srt", "vtt", "SRT", "VTT"] {
            let url = base.appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    // MARK: The engine

    private enum CaptionSource {
        case off
        case words([TranscriptWord], separator: String)
        case speech(SFSpeechRecognizer, separator: String)
    }

    /// Makes clips from any local video. `clips` overrides `options.clips` (for callers that already
    /// know the ranges); each clip is written to `workDirectory` as "<name> clip N.mp4".
    public static func makeClips(from input: URL, clips explicit: [ClipRange]? = nil, options o: Options,
                                 workDirectory: URL, progress: @escaping ProgressSink) async throws -> ToolProduct {
        guard (240...2160).contains(o.size) else {
            throw ToolFailure("The clip size must be between 240 and 2160 pixels.", suggestion: "1080 suits TikTok, Reels and Shorts.")
        }
        guard (1...120).contains(o.maxFrameRate) else {
            throw ToolFailure("The frame rate must be between 1 and 120.", suggestion: "60 keeps most videos as they are.")
        }
        let source = try await MediaSource.load(input)
        let video = try source.requireVideo("Make Clips")
        try source.requireDuration()
        let display = video.displaySize

        let clips: [ClipRange]
        var notes: [String] = []
        if let explicit, !explicit.isEmpty {
            clips = try ClipPlan.resolve(clips: ClipPlan.format(explicit), chunkSeconds: 0, duration: source.duration).clips
        } else {
            let plan = try ClipPlan.resolve(clips: o.clips, chunkSeconds: o.chunkSeconds, duration: source.duration)
            clips = plan.clips
            notes += plan.notes
        }

        let outSize = outputSize(display: display, aspect: o.aspect, size: o.size)
        let crop = cropSize(display: display, aspect: o.aspect)
        let fps = frameRate(source: video.frameRate, max: o.maxFrameRate)
        let pixelsPerSecond = Double(outSize.width * outSize.height) * fps
        let bitrate = min(16_000_000, max(2_000_000, 0.12 * pixelsPerSecond))
        let follow = o.reframe == .faces && o.fill == .crop && o.aspect != .original
            && (crop.width < display.width - 1 || crop.height < display.height - 1)

        // Where the captions come from: a subtitle file beside the video, or speech recognition.
        var captionSource = CaptionSource.off
        if o.captions == .burnedIn {
            let separator = Transcript.separator(forLanguage: o.language.isEmpty ? Locale.current.identifier : o.language)
            if o.useSubtitleFile, let file = subtitleFile(for: input) {
                do {
                    let cues = try SubtitleDocument.read(file).cues
                    captionSource = .words(CaptionLayout.words(fromCues: cues, separator: separator), separator: separator)
                    notes.append("Captions from “\(file.lastPathComponent)”.")
                } catch {
                    notes.append("Couldn't use “\(file.lastPathComponent)” for captions (\(ToolFailure.from(error).message)), so they were made from the speech instead.")
                }
            }
            if case .off = captionSource {
                if source.audioTracks.isEmpty {
                    notes.append("No captions: this video has no sound.")
                } else {
                    do {
                        let recognizer = try await SpeechAccess.recognizer(language: o.language)
                        captionSource = .speech(recognizer, separator: Transcript.separator(forLanguage: recognizer.locale.identifier))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        notes.append(captionsUnavailable(ToolFailure.from(error)))
                    }
                }
            }
        }

        var files: [ProducedFile] = []
        let n = Double(clips.count)
        for (i, clip) in clips.enumerated() {
            try Task.checkCancellation()
            let number = i + 1
            func slice(_ a: Double, _ b: Double) -> ProgressSink {
                { f in progress(min(0.99, (Double(i) + a + (b - a) * min(1, max(0, f))) / n)) }
            }

            // Framing: follow faces, or the middle.
            var pathX: [ReframePath.Keyframe] = []
            var pathY: [ReframePath.Keyframe] = []
            if follow {
                do {
                    let track = try await FaceTracker.track(source, clip: clip,
                                                            window: (Double(crop.width / display.width), Double(crop.height / display.height)),
                                                            progress: slice(0, 0.2))
                    if track.facesFound == 0 {
                        notes.append("Clip \(number): no faces found, so it's centred.")
                    } else {
                        pathX = track.x
                        pathY = track.y
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    notes.append("Clip \(number): couldn't look for faces (\(ToolFailure.from(error).message)), so it's centred.")
                }
            }

            // Captions.
            var chunks: [CaptionChunk] = []
            var style = CaptionLayout.Style()
            switch captionSource {
            case .off:
                break
            case .words(let words, let separator):
                style.separator = separator
                chunks = CaptionLayout.chunks(CaptionLayout.words(words, in: clip), style: style)
            case .speech(let recognizer, let separator):
                style.separator = separator
                do {
                    let range = CMTimeRange(start: CMTime(seconds: clip.start, preferredTimescale: 600),
                                            end: CMTime(seconds: clip.end, preferredTimescale: 600))
                    let words = try await TranscribeTool.recognise(source, timeRange: range, recognizer: recognizer, progress: slice(0.2, 0.4))
                    chunks = CaptionLayout.chunks(CaptionLayout.words(words, in: clip), style: style)
                    if chunks.isEmpty { notes.append("Clip \(number): no speech found, so it has no captions.") }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    notes.append("Clip \(number) has no captions: \(ToolFailure.from(error).message)")
                }
            }

            let spec = ClipRenderSpec(outputSize: outSize, fill: o.fill, cropSize: crop, pathX: pathX, pathY: pathY,
                                      captions: chunks, highlightWords: o.captionStyle == .highlight, separator: style.separator,
                                      frameRate: fps, videoBitrate: bitrate, keepAudio: !source.audioTracks.isEmpty)
            let url = workDirectory.appendingPathComponent(clipFileName(for: input, index: number), isDirectory: false)
            try await ClipRenderer.render(source, video: video, clip: clip, spec: spec, to: url, progress: slice(0.4, 1))
            files.append(ProducedFile(url: url))

            if let limit = o.platform.lengthLimit, clip.duration > limit + 0.5 {
                notes.append("Clip \(number) is \(TimeCode.format(clip.duration.rounded())) long, over the \(TimeCode.format(limit)) limit for \(o.platform.title). Shorten it before posting.")
            }
        }
        progress(1)

        var summary = "\(clips.count) clip\(clips.count == 1 ? "" : "s"), \(Int(outSize.width))×\(Int(outSize.height))"
        if follow { summary += ", following faces" }
        if o.fill == .blur && o.aspect != .original { summary += ", on a blurred background" }
        if o.fill == .bars && o.aspect != .original { summary += ", with black bars" }
        if case .off = captionSource {} else { summary += ", with captions" }
        return ToolProduct(files: files, notes: [summary] + notes, detail: EncoderInfo.detail(.h264))
    }

    /// Why there are no captions, in words that fit Make Clips (the clip itself is still made).
    static func captionsUnavailable(_ failure: ToolFailure) -> String {
        if Bundle.main.object(forInfoDictionaryKey: SpeechAccess.usageKey) == nil {
            return "No captions: speech recognition only works in the FileCaddy app, not from the command line or AI apps. The clips were made without them."
        }
        return "No captions: \(failure.message)" + (failure.suggestion.map { " \($0)" } ?? "")
    }
}
