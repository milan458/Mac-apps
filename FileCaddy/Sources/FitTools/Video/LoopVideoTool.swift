import AVFoundation
import Foundation
import FitCore

/// Repeat a clip a set number of times, or until it's a set length. The clip is copied as it is,
/// without re-encoding.
public struct LoopVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            case times, length
        }

        public var mode: Mode = .times
        /// How many times the clip plays in the result.
        public var times: Int = 3
        /// The result's length with `length`: "0:30", "90", "1m".
        public var length: String = "0:30"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func times(_ n: Int) -> Options { var o = Options(); o.times = n; return o }
            func length(_ s: String) -> Options { var o = Options(); o.mode = .length; o.length = s; return o }
            return [
                ToolPreset("3 times", detail: "", times(3)),
                ToolPreset("10 times", detail: "", times(10)),
                ToolPreset("30 seconds", detail: "Short posts", length("0:30")),
                ToolPreset("1 minute", detail: "", length("1:00")),
                ToolPreset("10 minutes", detail: "Background loops", length("10:00")),
            ]
        }
    }

    /// Long enough for any background loop, short enough that a typo can't fill the disk.
    static let longest = 3 * 3600.0

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "loop-video",
        name: "Loop Video",
        summary: "Repeat a clip a set number of times or until it's a set length, without re-encoding.",
        categories: [.video],
        accepts: [.video],
        keywords: ["repeat", "loop", "boomerang", "make longer", "extend video", "repeat video"],
        pickerRank: 64,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let source = try await MediaSource.load(input)
        _ = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let clip = source.duration

        let pieces: [Double]
        switch o.mode {
        case .times:
            guard (2...100).contains(o.times) else {
                throw ToolFailure("Repeat it between 2 and 100 times.")
            }
            pieces = LoopPlan.pieces(clipLength: clip, times: o.times) ?? []
        case .length:
            guard let target = TimeCode.parse(o.length) else {
                throw ToolFailure("“\(o.length)” isn't a length FileCaddy understands.", suggestion: "For example 0:30, 90 or 10:00.")
            }
            guard target > clip + 0.01 else {
                throw ToolSkip("“\(input.lastPathComponent)” is already \(TimeCode.format(clip)) long, at least \(TimeCode.format(target)).")
            }
            pieces = LoopPlan.pieces(clipLength: clip, target: target) ?? []
        }
        let total = pieces.reduce(0, +)
        guard !pieces.isEmpty else { throw ToolFailure("There's nothing to repeat in “\(input.lastPathComponent)”.") }
        guard total <= Self.longest else {
            throw ToolFailure("That would make a video \(TimeCode.format(total)) long.", suggestion: "Keep it under 3 hours.")
        }

        let composition = AVMutableComposition()
        let tracks = try await source.asset.load(.tracks).filter { $0.mediaType == .video || $0.mediaType == .audio }
        let timescale: CMTimeScale = 600
        for track in tracks {
            guard let copy = composition.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let (range, transform) = try await track.load(.timeRange, .preferredTransform)
            if track.mediaType == .video { copy.preferredTransform = transform }
            var at = 0.0
            for length in pieces {
                // Each copy of the track is cut to this piece; a track shorter than the clip
                // (sound that stops early) leaves a gap rather than shifting what follows.
                let start = range.start.seconds
                let usable = min(length, range.end.seconds) - start
                if usable > 0.001 {
                    try copy.insertTimeRange(CMTimeRange(start: range.start, duration: CMTime(seconds: usable, preferredTimescale: timescale)),
                                             of: track, at: CMTime(seconds: at + start, preferredTimescale: timescale))
                }
                at += length
            }
        }
        guard !composition.tracks(withMediaType: .video).isEmpty else {
            throw ToolFailure("Couldn't set up the new video.")
        }

        let ext = input.pathExtension.lowercased()
        let (fileType, outExt): (AVFileType, String) = ext == "mp4" ? (.mp4, "mp4") : ext == "m4v" ? (.m4v, "m4v") : (.mov, "mov")
        let output = job.output(for: input, suffix: "-loop", ext: outExt)
        try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: fileType,
                                  metadata: source.metadata, progress: job.progress)
        let whole = pieces.filter { abs($0 - clip) < 0.001 }.count
        let played = whole == 1 ? "once" : "\(whole) times"
        let description = whole == pieces.count ? "Plays \(played)" : "Plays \(played), then part of once more"
        return ToolProduct(file: output, notes: ["\(description) · \(TimeCode.format(total))"], detail: "Lossless (no re-encode)")
    }
}
