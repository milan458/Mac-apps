import AVFoundation
import Foundation
import FitCore

/// Bake an SRT or VTT file into the picture, so the captions show in every player and on every
/// site. Add a video with its subtitle file (or keep "<video>.srt" next to it); each video gets a
/// new MP4 with the words drawn on, as plain white text with a dark outline.
public struct BurnSubtitlesTool: FileTool {
    public struct Options: ToolOptions {
        public enum TextSize: String, Codable, Sendable, CaseIterable {
            case small, medium, large

            /// Relative to Make Clips' big short-video captions.
            var scale: CGFloat {
                switch self {
                case .small: return 0.6
                case .medium: return 0.75
                case .large: return 0.95
                }
            }
        }

        public enum Position: String, Codable, Sendable, CaseIterable {
            case bottom, top
        }

        /// The .srt or .vtt to use. Empty = the one added with the video, or "<video>.srt" beside it.
        public var subtitleFile: String = ""
        public var textSize: TextSize = .medium
        public var position: Position = .bottom

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var large = Options(); large.textSize = .large
            var top = Options(); top.position = .top
            return [
                ToolPreset("Standard", detail: "White text near the bottom", Options()),
                ToolPreset("Large text", detail: "Easier to read on phones", large),
                ToolPreset("At the top", detail: "For videos with text along the bottom", top),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "burn-subtitles",
        name: "Burn in Subtitles",
        summary: "Add a video and its .srt or .vtt file to draw the subtitles onto the picture, so they show in every player.",
        categories: [.video],
        accepts: [.video, .other],
        mode: .combine,
        keywords: ["subtitles", "captions", "srt", "vtt", "hardsub", "hard subtitles", "open captions", "burn", "embed subtitles"],
        pickerRank: 45,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let videos = job.inputs.filter { FileKind.of($0) == .video }
        let dropped = job.inputs.filter { SubtitleFiles.extensions.contains($0.pathExtension.lowercased()) }
        let others = job.inputs.filter { FileKind.of($0) != .video && !SubtitleFiles.extensions.contains($0.pathExtension.lowercased()) }
        guard !videos.isEmpty else {
            throw ToolSkip("Add a video along with its subtitles.")
        }
        var chosen: URL?
        let path = (o.subtitleFile as NSString).expandingTildeInPath
        if !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ToolFailure("Couldn't find the subtitle file “\(url.lastPathComponent)”.", suggestion: "Choose it again, or add it with the video.")
            }
            chosen = url
        }

        var files: [ProducedFile] = []
        var notes: [String] = others.map { "“\($0.lastPathComponent)” isn't a video or subtitle file, so it was left out." }
        var failures: [ToolFailure] = []
        for (i, video) in videos.enumerated() {
            try Task.checkCancellation()
            let slice: ProgressSink = { f in job.progress((Double(i) + min(1, max(0, f))) / Double(videos.count)) }
            do {
                guard let subtitles = chosen ?? CompanionFiles.match(for: video, among: dropped) ?? MakeClipsTool.subtitleFile(for: video) else {
                    throw ToolFailure("No subtitles found for “\(video.lastPathComponent)”.",
                                      suggestion: "Add its .srt or .vtt file too, or give it the same name as the video.")
                }
                let (url, note) = try await burn(subtitles, into: video, options: o, job: job, progress: slice)
                files.append(ProducedFile(url: url))
                notes.append(note)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if videos.count == 1 { throw error }
                let failure = (error as? ToolSkip).map { ToolFailure($0.reason) } ?? ToolFailure.from(error)
                failures.append(failure)
                notes.append("“\(video.lastPathComponent)” wasn't done: \(failure.message)")
            }
        }
        if files.isEmpty, let first = failures.first { throw first }
        job.progress(1)
        return ToolProduct(files: files, notes: notes, detail: EncoderInfo.detail(.h264))
    }

    private func burn(_ subtitles: URL, into video: URL, options o: Options, job: ToolJob<Options>,
                      progress: @escaping ProgressSink) async throws -> (URL, String) {
        let doc = try SubtitleFiles.open(subtitles, toolName: descriptor.name)
        let source = try await MediaSource.load(video)
        let track = try source.requireVideo(descriptor.name)
        try source.requireDuration()

        let all = CaptionLayout.subtitleChunks(doc.cues)
        guard !all.isEmpty else {
            throw ToolFailure("“\(subtitles.lastPathComponent)” has no subtitles with words in them.")
        }
        let chunks = CaptionLayout.visible(all, duration: source.duration)
        guard !chunks.isEmpty else {
            throw ToolFailure("None of the subtitles in “\(subtitles.lastPathComponent)” fall within “\(video.lastPathComponent)” (\(TimeCode.format(source.duration))).",
                              suggestion: "Check they're for this video, or move them with Shift Subtitle Timing.")
        }

        let display = track.displaySize
        let out = CGSize(width: VideoMath.even(Double(display.width)), height: VideoMath.even(Double(display.height)))
        let fps = MakeClipsTool.frameRate(source: track.frameRate, max: 120)
        let pixelsPerSecond = Double(out.width * out.height) * fps
        // At least the original's bitrate, so the picture doesn't get worse around the words.
        let bitrate = min(60_000_000, max(1_500_000, max(track.dataRate * 1.2, 0.1 * pixelsPerSecond)))
        let spec = ClipRenderSpec(outputSize: out, fill: .crop, cropSize: display, pathX: [], pathY: [],
                                  captions: chunks, highlightWords: false, separator: " ", frameRate: fps,
                                  videoBitrate: bitrate, keepAudio: !source.audioTracks.isEmpty,
                                  captionScale: o.textSize.scale, captionPosition: o.position == .top ? .top : .bottom)
        let url = job.output(for: video, suffix: "-subtitled", ext: "mp4")
        try await ClipRenderer.render(source, video: track, clip: ClipRange(start: 0, end: source.duration), spec: spec, to: url,
                                      progress: progress)

        var note = "\(chunks.count) subtitle\(chunks.count == 1 ? "" : "s") from “\(subtitles.lastPathComponent)” on “\(video.lastPathComponent)”."
        let late = all.count - chunks.count
        if late > 0 { note += " \(late) came after the video ends and were left out." }
        return (url, note)
    }
}
