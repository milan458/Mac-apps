import AVFoundation
import Foundation
import FitCore

/// Move a video's sound earlier or later when it drifts from the picture (screen and game
/// recordings, Bluetooth delay). Picture and sound are copied as they are, without re-encoding.
public struct FixAudioSyncTool: FileTool {
    public struct Options: ToolOptions {
        /// "-0.2 s" plays the sound earlier (it was late), "+150ms" later (it was early).
        public var offset: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func shift(_ s: String) -> Options { var o = Options(); o.offset = s; return o }
            return [
                ToolPreset("Sound 0.1 s earlier", detail: "Voices come after lips move", shift("-0.1 s")),
                ToolPreset("Sound 0.25 s earlier", detail: "Bluetooth headphone delay", shift("-0.25 s")),
                ToolPreset("Sound 0.1 s later", detail: "Voices come before lips move", shift("+0.1 s")),
                ToolPreset("Sound 0.25 s later", detail: "", shift("+0.25 s")),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "fix-audio-sync",
        name: "Fix Audio Sync",
        summary: "Shift a video's sound earlier or later when it's out of step with the picture.",
        categories: [.video],
        accepts: [.video],
        keywords: ["audio delay", "lip sync", "out of sync", "audio offset", "sound delay", "av sync", "audio drift"],
        pickerRank: 62,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        guard let offset = SubtitleTiming.parseOffset(job.options.offset) else {
            throw ToolFailure(job.options.offset.trimmingCharacters(in: .whitespaces).isEmpty
                              ? "Enter how far to move the sound."
                              : "“\(job.options.offset)” isn't a time FileCaddy understands.",
                              suggestion: "For example -0.2 s if the sound is late, or +0.2 s if it's early.")
        }
        guard abs(offset) >= 0.001 else { throw ToolSkip("A shift of 0 seconds changes nothing.") }

        let source = try await MediaSource.load(input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        guard !source.audioTracks.isEmpty else {
            throw ToolFailure("“\(input.lastPathComponent)” has no sound to move.")
        }
        let videoRange = try await video.track.load(.timeRange)
        let videoLength = videoRange.end.seconds.isFinite ? videoRange.end.seconds : source.duration

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't set up the new video.")
        }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, end: videoRange.end), of: video.track, at: .zero)
        videoTrack.preferredTransform = video.transform

        var moved = false
        for track in source.audioTracks {
            let range = try await track.load(.timeRange)
            let audioLength = range.end.seconds
            guard audioLength.isFinite,
                  let place = AudioSyncPlan.placement(offset: offset, audioLength: audioLength, videoLength: videoLength),
                  let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let from = CMTime(seconds: place.sourceStart, preferredTimescale: 48_000)
            let length = CMTime(seconds: place.duration, preferredTimescale: 48_000)
            // Inserting past the start leaves an empty (silent) stretch before the sound.
            try audioTrack.insertTimeRange(CMTimeRange(start: from, duration: length), of: track,
                                           at: CMTime(seconds: place.outputStart, preferredTimescale: 48_000))
            moved = true
        }
        guard moved else {
            throw ToolFailure("Moving the sound \(AudioSyncPlan.describe(offset)) would push all of it out of the video.",
                              suggestion: "Use a smaller amount: sync errors are usually under a second.")
        }

        let ext = input.pathExtension.lowercased()
        let (fileType, outExt): (AVFileType, String) = ext == "mp4" ? (.mp4, "mp4") : ext == "m4v" ? (.m4v, "m4v") : (.mov, "mov")
        let output = job.output(for: input, suffix: "-synced", ext: outExt)
        try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: fileType,
                                  metadata: source.metadata, progress: job.progress)
        return ToolProduct(file: output, notes: ["Sound moved \(AudioSyncPlan.describe(offset))"], detail: "Lossless (no re-encode)")
    }
}
