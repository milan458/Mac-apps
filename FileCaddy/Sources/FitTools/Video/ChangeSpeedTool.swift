import AVFoundation
import Foundation
import FitCore

/// Speed up or slow down a video or audio file. Sound is time-stretched so voices keep their
/// pitch (or, if wanted, play higher or lower like a tape); video keeps up to 60 frames a second.
public struct ChangeSpeedTool: FileTool {
    public struct Options: ToolOptions {
        /// 2 = twice as fast, 0.5 = half speed (0.25…4).
        public var speed: Double = 2
        /// Keep voices at their natural pitch. Off: faster sounds higher, slower sounds lower.
        public var keepPitch: Bool = true
        /// Videos only: leave the sound out.
        public var removeAudio: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func speed(_ s: Double) -> Options { var o = Options(); o.speed = s; return o }
            var lapse = speed(4); lapse.removeAudio = true
            return [
                ToolPreset("Half speed", detail: "Slow motion, 0.5×", speed(0.5)),
                ToolPreset("A bit faster", detail: "1.25×, for lectures and talks", speed(1.25)),
                ToolPreset("1.5×", detail: "Like a podcast app's 1.5× setting", speed(1.5)),
                ToolPreset("Double speed", detail: "2×", speed(2)),
                ToolPreset("Time-lapse", detail: "4×, without sound", lapse),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "change-speed",
        name: "Change Speed",
        summary: "Speed up or slow down a video or audio file, keeping voices natural.",
        categories: [.video, .audio],
        accepts: [.video, .audio],
        keywords: ["speed up", "slow down", "slow motion", "slowmo", "fast forward", "time-lapse", "timelapse", "playback speed",
                   "2x", "1.5x", "tempo"],
        pickerRank: 48,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        try SpeedChange.validate(o.speed)
        let input = job.input
        let source = try await MediaSource.load(input)
        try source.requireDuration()

        let composition = AVMutableComposition()
        var videoTrack: AVMutableCompositionTrack?
        var original = CMTime.zero
        if let video = source.video {
            guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ToolFailure("Couldn't prepare the video track.")
            }
            let range = try await CompositionExport.range(of: video.track)
            guard range.duration > .zero else { throw ToolFailure("“\(input.lastPathComponent)” has no playable picture.") }
            try insert(range, of: video.track, into: track, input: input)
            track.preferredTransform = video.transform
            videoTrack = track
            original = range.duration
        }
        let keepAudio = source.video == nil || !o.removeAudio
        if keepAudio {
            for audio in source.audioTracks {
                let range = try await CompositionExport.range(of: audio)
                guard range.duration > .zero,
                      let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try insert(range, of: audio, into: track, input: input)
                if range.duration > original { original = range.duration }
            }
        }
        guard original.seconds > 0.01 else { throw ToolFailure("“\(input.lastPathComponent)” has no playable length.") }
        let target = CMTimeMultiplyByFloat64(original, multiplier: 1 / o.speed)
        composition.scaleTimeRange(CMTimeRange(start: .zero, duration: original), toDuration: target)
        job.progress(0.02)

        let pitch: AVAudioTimePitchAlgorithm = o.keepPitch ? .spectral : .varispeed
        let before = TimeCode.format(original.seconds.rounded())
        let after = TimeCode.format(target.seconds.rounded())
        var notes = ["\(SpeedChange.label(o.speed)) speed: \(before) → \(after)."]
        let output: URL
        let detail: String
        if let video = source.video {
            let (type, ext) = CompositionExport.container(for: input)
            output = job.output(for: input, suffix: SpeedChange.suffix(o.speed), ext: ext)
            let fps = SpeedChange.frameRate(source: video.frameRate, speed: o.speed)
            let size = CGSize(width: VideoMath.even(Double(video.displaySize.width)), height: VideoMath.even(Double(video.displaySize.height)))
            let instructions = AVMutableVideoComposition()
            instructions.renderSize = size
            instructions.frameDuration = CMTime(value: CMTimeValue((60_000 / fps).rounded()), timescale: 60_000)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: .zero, duration: target)
            if let track = videoTrack {
                let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
                layer.setTransform(VideoGeometry.upright(video), at: .zero)
                instruction.layerInstructions = [layer]
            }
            instructions.instructions = [instruction]
            try await CompositionExport.export(composition, preset: AVAssetExportPresetHighestQuality, to: output, fileType: type,
                                               videoComposition: instructions, pitch: pitch) { job.progress(0.02 + $0 * 0.98) }
            if !keepAudio && !source.audioTracks.isEmpty { notes.append("The sound was left out.") }
            detail = "H.264 · \(Int(size.width))×\(Int(size.height)), \(Int(fps.rounded())) fps"
        } else {
            guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(input.lastPathComponent)” has no sound or picture.") }
            output = job.output(for: input, suffix: SpeedChange.suffix(o.speed), ext: "m4a")
            try await CompositionExport.export(composition, preset: AVAssetExportPresetAppleM4A, to: output, fileType: .m4a,
                                               pitch: pitch) { job.progress(0.02 + $0 * 0.98) }
            detail = "AAC"
        }
        if keepAudio && !source.audioTracks.isEmpty {
            notes.append(o.keepPitch ? "Voices keep their natural pitch." : "The pitch changes with the speed, like a tape.")
        }
        return ToolProduct(file: output, notes: notes, detail: detail)
    }

    private func insert(_ range: CMTimeRange, of track: AVAssetTrack, into target: AVMutableCompositionTrack, input: URL) throws {
        do {
            try target.insertTimeRange(range, of: track, at: .zero)
        } catch {
            throw ToolFailure("Couldn't read “\(input.lastPathComponent)” for editing: \(MediaPump.describe(error)).",
                              suggestion: "Check it plays in QuickTime Player, or convert it with Convert Video first.")
        }
    }
}

/// Turning a video track upright and placing it in a frame, for video compositions.
enum VideoGeometry {
    /// The track's rotation, moved so the picture starts at the top-left corner (display size).
    static func upright(_ video: VideoTrackInfo) -> CGAffineTransform {
        let natural = CGRect(origin: .zero, size: video.naturalSize).applying(video.transform)
        return video.transform.concatenating(CGAffineTransform(translationX: -natural.minX, y: -natural.minY))
    }

    /// Upright, then scaled into a `frame`-sized picture, whole (bars) or filling it (edges cut).
    static func placed(_ video: VideoTrackInfo, in frame: CGSize, fill: Bool) -> CGAffineTransform {
        let d = video.displaySize
        let p = FrameFit.place(width: Double(d.width), height: Double(d.height), inWidth: Double(frame.width), height: Double(frame.height), fill: fill)
        return upright(video)
            .concatenating(CGAffineTransform(scaleX: CGFloat(p.scale), y: CGFloat(p.scale)))
            .concatenating(CGAffineTransform(translationX: CGFloat(p.x), y: CGFloat(p.y)))
    }
}
