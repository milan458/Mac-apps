import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Cut long pauses out of recordings and talking-head videos, leaving a little of each pause so
/// speech doesn't run together. Joins get a short fade so they don't click.
public struct RemoveSilencesTool: FileTool {
    public struct Options: ToolOptions {
        /// Quieter than this (dBFS) counts as silence.
        public var threshold: Double = -40
        /// Only pauses at least this long (seconds) are cut.
        public var minSilence: Double = 1
        /// Seconds of each pause kept either side of the cut.
        public var padding: Double = 0.2

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var jump = Options(); jump.minSilence = 0.5; jump.padding = 0.1
            var long = Options(); long.minSilence = 3; long.padding = 0.5
            return [
                ToolPreset("Tighten pauses", detail: "Pauses over 1 second", Options()),
                ToolPreset("Jump cuts", detail: "Snappy talking-head videos", jump),
                ToolPreset("Long pauses only", detail: "Pauses over 3 seconds", long),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "remove-silences",
        name: "Remove Silences",
        summary: "Cut long pauses out of recordings and talking-head videos.",
        categories: [.audio, .video],
        accepts: [.audio, .video],
        keywords: ["silence", "pauses", "dead air", "jump cut", "tighten", "shorten", "gaps", "quiet parts", "podcast", "talking head"],
        pickerRank: 40,
        maxParallel: 2
    )

    /// Rate the pauses are looked for at: plenty for levels, and quick to decode.
    static let analysisRate = 16_000.0
    /// Fade at each join.
    static let fade = 0.008

    /// Copies only the kept sample ranges, fading in and out at the joins.
    final class Cutter {
        let ranges: [(start: Int, end: Int)]
        let total: Int
        let fade: Int
        private var position = 0
        private var index = 0

        init(kept: [AudioSpan], sampleRate: Double, total: Int, fade: Double) {
            ranges = kept.map { span -> (start: Int, end: Int) in
                (start: Int((span.start * sampleRate).rounded()), end: min(total, Int((span.end * sampleRate).rounded())))
            }.filter { $0.end > $0.start }
            self.total = total
            self.fade = max(1, Int((fade * sampleRate).rounded()))
        }

        func process(_ block: [[Float]]) -> [[Float]] {
            guard let n = block.first?.count, n > 0 else { return [] }
            let blockStart = position, blockEnd = position + n
            var out = [[Float]](repeating: [], count: block.count)
            while index < ranges.count && ranges[index].start < blockEnd {
                let (a, b) = ranges[index]
                let s = max(a, blockStart), e = min(b, blockEnd)
                if e > s {
                    let f = min(fade, (b - a) / 2)
                    for c in 0..<block.count {
                        var part = Array(block[c][(s - blockStart)..<(e - blockStart)])
                        if f > 0 && a > 0 && s < a + f {
                            for idx in s..<min(e, a + f) { part[idx - s] *= Float(idx - a) / Float(f) }
                        }
                        if f > 0 && b < total && e > b - f {
                            for idx in max(s, b - f)..<e { part[idx - s] *= Float(b - 1 - idx) / Float(f) }
                        }
                        out[c] += part
                    }
                }
                if b <= blockEnd { index += 1 } else { break }
            }
            position = blockEnd
            return out
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard o.threshold.isFinite, (-80 ... -10).contains(o.threshold) else {
            throw ToolFailure("The threshold has to be between −80 and −10 dB.", suggestion: "−40 dB suits most recordings.")
        }
        guard o.minSilence.isFinite, (0.1...60).contains(o.minSilence) else {
            throw ToolFailure("The shortest pause to cut has to be between 0.1 and 60 seconds.")
        }
        guard o.padding.isFinite, (0...5).contains(o.padding) else {
            throw ToolFailure("The pause kept either side has to be between 0 and 5 seconds.")
        }
        let input = job.input
        let name = input.lastPathComponent
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(name)” has no sound to find pauses in.") }
        try source.requireDuration()
        let duration = source.duration
        let plan = AudioOutputPlan.make(for: source)

        job.status("Finding pauses…")
        var detector = SilenceDetector(sampleRate: Self.analysisRate, threshold: o.threshold, minimumLength: o.minSilence)
        try PCMDecoder.read(source, sampleRate: Self.analysisRate, channels: plan.channels, progress: { job.progress($0 * 0.3) }) {
            detector.process($0)
        }
        let silences = detector.finish()
        let kept = SilencePlan.keptRanges(duration: duration, silences: silences, padding: o.padding)
        guard !kept.isEmpty else {
            throw ToolSkip("“\(name)” is quieter than \(Decibels.format(o.threshold, decimals: 0)) dB all the way through, so there's nothing to keep.")
        }
        let keptLength = kept.reduce(0) { $0 + $1.duration }
        let cut = duration - keptLength
        guard cut >= 0.05 else {
            throw ToolSkip("No pauses of \(Self.seconds(o.minSilence)) or more quieter than \(Decibels.format(o.threshold, decimals: 0)) dB. "
                + "If the background is noisy, try a higher threshold such as −35 dB.")
        }

        let output = job.output(for: input, suffix: "-no-pauses", ext: plan.ext)
        var notes = ["Cut \(TimeCode.format(cut)) of pauses (\(TimeCode.format(duration)) → \(TimeCode.format(keptLength)))."]
        let detail: String
        if plan.isVideo {
            job.status("Saving the shorter video…")
            try await cutVideo(source, kept: kept, to: output, fileType: plan.videoFileType) { job.progress(0.3 + $0 * 0.7) }
            detail = "Picture re-encoded so every cut is exact"
        } else {
            job.status("Cutting…")
            let total = Int((duration * plan.sampleRate).rounded())
            let cutter = Cutter(kept: kept, sampleRate: plan.sampleRate, total: total, fade: Self.fade)
            try await SoundRewrite.run(source, plan: plan, output: output, scratch: job.scratchFile(ext: "m4a"),
                                       progress: { job.progress(0.3 + $0 * 0.7) },
                                       process: { cutter.process($0) }, finish: { [] })
            detail = plan.detail
            if let note = plan.note { notes.append(note) }
        }
        return ToolProduct(file: output, notes: notes, detail: detail)
    }

    static func seconds(_ s: Double) -> String {
        let text = String(format: "%g", (s * 100).rounded() / 100)
        return s == 1 ? "1 second" : "\(text) seconds"
    }

    /// Joins the kept parts of picture and sound, with short sound fades at each join, re-encoded so
    /// the cuts are exact in every player.
    private func cutVideo(_ source: MediaSource, kept: [AudioSpan], to output: URL, fileType: AVFileType,
                          progress: @escaping ProgressSink) async throws {
        let composition = AVMutableComposition()
        let scale: CMTimeScale = 90_000
        var pairs: [(AVAssetTrack, AVMutableCompositionTrack)] = []
        let videoTracks = try await source.asset.loadTracks(withMediaType: .video)
        for track in videoTracks + source.audioTracks {
            guard let t = composition.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            if track.mediaType == .video { t.preferredTransform = try await track.load(.preferredTransform) }
            pairs.append((track, t))
        }
        var cursor = CMTime.zero
        var joins: [CMTime] = []
        for (i, span) in kept.enumerated() {
            try Task.checkCancellation()
            let range = CMTimeRange(start: CMTime(seconds: span.start, preferredTimescale: scale),
                                    end: CMTime(seconds: span.end, preferredTimescale: scale))
            for (track, t) in pairs {
                let available = try await track.load(.timeRange)
                let part = range.intersection(available)
                guard part.duration > .zero else { continue }
                try t.insertTimeRange(part, of: track, at: cursor + (part.start - range.start))
            }
            cursor = cursor + range.duration
            if i < kept.count - 1 { joins.append(cursor) }
        }

        let shortest = kept.map(\.duration).min() ?? 1
        let fade = CMTime(seconds: min(0.01, shortest / 3), preferredTimescale: scale)
        let mix = AVMutableAudioMix()
        mix.inputParameters = pairs.filter { $0.1.mediaType == .audio }.map { pair -> AVMutableAudioMixInputParameters in
            let p = AVMutableAudioMixInputParameters(track: pair.1)
            for join in joins {
                p.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: join - fade, duration: fade))
                p.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: join, duration: fade))
            }
            return p
        }
        try await MixedExport.run(composition, preset: AVAssetExportPresetHighestQuality, audioMix: mix, to: output,
                                  fileType: fileType, metadata: source.metadata, progress: progress)
    }
}
