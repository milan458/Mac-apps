import AVFoundation
import Foundation
import FitCore

/// Bring recordings and videos to one loudness (LUFS, ITU-R BS.1770), with a true-peak limiter so
/// turning them up never clips. A video's picture is kept as it is.
public struct NormaliseLoudnessTool: FileTool {
    public struct Options: ToolOptions {
        public enum Target: String, Codable, Sendable, CaseIterable {
            /// −16 LUFS: Apple Podcasts and most podcast hosts.
            case podcast
            /// −14 LUFS: Spotify, YouTube, Apple Music.
            case streaming
            /// −23 LUFS: EBU R128, TV and radio.
            case broadcast
            /// `loudness` below.
            case custom
        }

        public var target: Target = .podcast
        /// LUFS, used when `target` is custom.
        public var loudness: Double = -16
        /// The highest true peak allowed, in dBTP.
        public var peakLimit: Double = -1

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func t(_ target: Target) -> Options { var o = Options(); o.target = target; return o }
            return [
                ToolPreset("Podcast", detail: "−16 LUFS, for Apple Podcasts and most hosts", t(.podcast)),
                ToolPreset("Streaming", detail: "−14 LUFS, for Spotify and YouTube", t(.streaming)),
                ToolPreset("Broadcast", detail: "−23 LUFS, EBU R128 for TV and radio", t(.broadcast)),
            ]
        }

        func resolved() throws -> LoudnessTarget {
            guard peakLimit.isFinite, (-9...0).contains(peakLimit) else {
                throw ToolFailure("The peak limit has to be between −9 and 0 dBTP.", suggestion: "−1 dBTP suits nearly everything.")
            }
            switch target {
            case .podcast: return LoudnessTarget(lufs: LoudnessTarget.podcast.lufs, peak: peakLimit)
            case .streaming: return LoudnessTarget(lufs: LoudnessTarget.streaming.lufs, peak: peakLimit)
            case .broadcast: return LoudnessTarget(lufs: LoudnessTarget.broadcast.lufs, peak: peakLimit)
            case .custom:
                guard loudness.isFinite, (-40 ... -5).contains(loudness) else {
                    throw ToolFailure("The loudness has to be between −40 and −5 LUFS.", suggestion: "−16 LUFS suits podcasts, −14 LUFS music.")
                }
                return LoudnessTarget(lufs: loudness, peak: peakLimit)
            }
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "normalise-loudness",
        name: "Normalise Loudness",
        summary: "Make recordings and videos equally loud, at the level podcasts, streaming services or broadcasters expect.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["loudness", "lufs", "normalize", "normalise", "volume", "louder", "quieter", "level", "podcast",
                   "ebu r128", "true peak", "gain", "too quiet"],
        pickerRank: 35,
        maxParallel: 2
    )

    /// Extra passes allowed to make up for limiting, and how close to the target they aim (LU).
    static let makeUpTries = 4
    static let aim = 0.25

    /// The limiter and output meter, shared by the closures that feed them.
    final class Pass {
        var limiter: PeakLimiter
        var meter: LoudnessMeter
        let gain: Float

        init(gainDB: Double, ceiling: Double, sampleRate: Double, channels: Int) {
            gain = Float(Decibels.toLinear(gainDB))
            limiter = PeakLimiter(ceiling: ceiling, sampleRate: sampleRate, channels: channels)
            meter = LoudnessMeter(sampleRate: sampleRate, channels: channels)
        }

        func process(_ block: [[Float]]) -> [[Float]] {
            let g = gain
            let out = limiter.process(block.map { channel in channel.map { $0 * g } })
            meter.process(out)
            return out
        }

        func finish() -> [[Float]] {
            let out = limiter.finish()
            meter.process(out)
            meter.finish()
            return out
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let target = try job.options.resolved()
        let input = job.input
        let name = input.lastPathComponent
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else {
            throw ToolFailure("“\(name)” has no sound to adjust.")
        }
        try source.requireDuration()
        let plan = AudioOutputPlan.make(for: source)

        job.status("Measuring loudness…")
        var meter = LoudnessMeter(sampleRate: plan.sampleRate, channels: plan.channels)
        try PCMDecoder.read(source, sampleRate: plan.sampleRate, channels: plan.channels, progress: { job.progress($0 * 0.4) }) {
            meter.process($0)
        }
        meter.finish()
        guard let measured = meter.integrated else {
            throw ToolSkip("“\(name)” is silent, so there's nothing to adjust.")
        }
        let peakDB = Decibels.fromLinear(meter.truePeak)
        if target.isMet(measured: measured, truePeakDB: peakDB) {
            throw ToolSkip("Already at \(Decibels.format(target.lufs)) LUFS (it measures \(Decibels.format(measured)) LUFS).")
        }

        var gainDB = target.gain(forMeasured: measured)
        // A little under the ceiling, for the encoder's own overshoot.
        let ceiling = Decibels.toLinear(target.peak - 0.1)
        let output = job.output(for: input, suffix: "-normalised", ext: plan.ext)
        let scratch = job.scratchFile(ext: "m4a")

        job.status("Adjusting the volume…")
        func render(_ gainDB: Double, progress: @escaping ProgressSink) async throws -> Pass {
            let pass = Pass(gainDB: gainDB, ceiling: ceiling, sampleRate: plan.sampleRate, channels: plan.channels)
            try await SoundRewrite.run(source, plan: plan, output: output, scratch: scratch, progress: progress,
                                       process: { pass.process($0) }, finish: { pass.finish() })
            return pass
        }
        var pass = try await render(gainDB) { job.progress(0.4 + $0 * 0.4) }
        // Holding peaks down pulls the loudness down too: turn it up again until it lands on the target.
        // Each try is measured; the step uses how much the last one actually gained, so it never overshoots.
        var previous: (gain: Double, reached: Double)?
        var tries = 0
        while tries < Self.makeUpTries, let reached = pass.meter.integrated, target.lufs - reached > Self.aim,
              pass.limiter.maxReductionDB > 0.1, gainDB < LoudnessTarget.maxBoost - 0.01 {
            var slope = 1.0
            if let p = previous, gainDB - p.gain > 0.05 {
                slope = min(1, max(0.2, (reached - p.reached) / (gainDB - p.gain)))
            }
            previous = (gainDB, reached)
            gainDB = min(LoudnessTarget.maxBoost, gainDB + (target.lufs - reached) / slope)
            tries += 1
            job.status("Making up for the limited peaks…")
            let from: Double = 0.8 + 0.05 * Double(tries - 1)
            pass = try await render(gainDB) { job.progress(from + $0 * 0.05) }
        }

        let reached = pass.meter.integrated ?? measured + gainDB
        var notes = ["Now \(Decibels.format(reached)) LUFS (was \(Decibels.format(measured)) LUFS), true peak "
            + "\(Decibels.format(Decibels.fromLinear(pass.meter.truePeak))) dBTP."]
        let short = target.lufs - reached
        if gainDB >= LoudnessTarget.maxBoost - 0.01 && short > LoudnessTarget.tolerance {
            notes.append("Turned up by the most allowed (\(Int(LoudnessTarget.maxBoost)) dB), so it stops "
                + "\(Decibels.format(short)) dB short of \(Decibels.format(target.lufs)) LUFS: any more would bring up the hiss too.")
        } else if short > LoudnessTarget.tolerance {
            notes.append("It stops \(Decibels.format(short)) dB short of \(Decibels.format(target.lufs)) LUFS: its peaks are so far "
                + "above the rest that any louder would mean squashing them under \(Decibels.format(target.peak)) dBTP even harder.")
        }
        let reduction = pass.limiter.maxReductionDB
        if reduction > 3 {
            notes.append("Peaks were held down by up to \(Decibels.format(reduction)) dB to stay under \(Decibels.format(target.peak)) dBTP.")
        }
        if let note = plan.note { notes.append(note) }
        return ToolProduct(file: output, notes: notes, detail: "\(Decibels.formatChange(gainDB)) dB · \(plan.detail)")
    }
}
