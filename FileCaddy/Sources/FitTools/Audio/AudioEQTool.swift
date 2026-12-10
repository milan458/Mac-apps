import AVFoundation
import Foundation
import FitCore

/// Bass Boost & EQ: a tone curve (bass boost, treble, voice clarity, small speakers, less harsh, or
/// bass/middle/treble by hand) over songs, recordings and videos' sound. The curve is a few
/// cookbook filter sections (`Equalizer` in FitCore) run on the decoded samples; a first pass
/// measures how loud the peaks get, the level is brought down if a boost would clip, and a
/// look-ahead limiter keeps whatever's left under −1 dBFS. A video's picture is copied as it is.
///
/// The plan named `AVAudioUnitEQ` in an offline AVAudioEngine. The same filters in our own code
/// stream through the shared PCM pipeline (so videos and any length work the same, in constant
/// memory) and can be tested on Linux, so this uses those.
public struct AudioEQTool: FileTool {
    public struct Options: ToolOptions {
        public var curve: Equalizer.Curve = .bassBoost
        /// How strong the curve is: 1 as designed, 0.25 subtle, 2 twice as much.
        public var strength: Double = 1
        /// Custom curve, dB.
        public var bass: Double = 0
        public var mid: Double = 0
        public var treble: Double = 0
        /// Turn the level down where the boost would clip, and limit what's left.
        public var preventClipping: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ c: Equalizer.Curve) -> Options { var o = Options(); o.curve = c; return o }
            var heavy = make(.bassBoost); heavy.strength = 1.6
            return [
                ToolPreset("Bass boost", detail: "Fuller, punchier low end", Options()),
                ToolPreset("Heavy bass", detail: "For headphones and big speakers", heavy),
                ToolPreset("Treble boost", detail: "Brighter and crisper", make(.trebleBoost)),
                ToolPreset("Voice clarity", detail: "Speech easier to follow", make(.voiceClarity)),
                ToolPreset("Phone or laptop speaker", detail: "Sounds fuller on small speakers", make(.smallSpeakers)),
                ToolPreset("Reduce harshness", detail: "Takes the edge off shrill sound", make(.reduceHarshness)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "audio-eq",
        name: "Bass Boost & EQ",
        summary: "Boost the bass or treble, make voices clearer, or tune sound for phone speakers, in songs, recordings and videos.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["bass booster", "bass boost", "equalizer", "equaliser", "eq", "treble", "louder bass", "voice clarity",
                   "clearer voice", "tone", "phone speaker", "laptop speaker", "harsh", "sibilance", "mp3 bass"],
        pickerRank: 52,
        maxParallel: 2
    )

    /// Peaks stay under this, with room for the encoder's own overshoot.
    static let ceilingDB = -1.0
    /// How far over the ceiling the limiter is left to catch, after turning down: a few dB of
    /// limiting is inaudible, and keeps the boost from making the whole thing quieter.
    static let limiterAllowanceDB = 3.0

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard o.strength.isFinite, Equalizer.strengthRange.contains(o.strength) else {
            throw ToolFailure("The strength has to be between 0.25 and 2.", suggestion: "1 is the curve as designed.")
        }
        if o.curve == .custom {
            for (name, v) in [("bass", o.bass), ("middle", o.mid), ("treble", o.treble)] where !(v.isFinite && Equalizer.customRange.contains(v)) {
                throw ToolFailure("The \(name) has to be between −12 and +12 dB.")
            }
        }
        let bands = Equalizer.bands(o.curve, strength: o.strength, bass: o.bass, mid: o.mid, treble: o.treble)
        let input = job.input
        let name = input.lastPathComponent
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(name)” has no sound to change.") }
        try source.requireDuration()
        let plan = AudioOutputPlan.make(for: source)
        let sections = Equalizer.sections(bands, sampleRate: plan.sampleRate)
        guard !sections.isEmpty else {
            throw ToolSkip("Bass, middle and treble are all at 0 dB, so the sound wouldn't change.")
        }

        // 1. How loud the peaks get with the curve.
        var gainDB = 0.0
        if o.preventClipping {
            job.status("Checking the peaks…")
            var chains = (0..<plan.channels).map { _ in BiquadChain(sections) }
            var peak: Float = 0
            try PCMDecoder.read(source, sampleRate: plan.sampleRate, channels: plan.channels, progress: { job.progress($0 * 0.35) }) { block in
                for c in 0..<min(block.count, chains.count) {
                    var samples = block[c]
                    chains[c].process(&samples)
                    for v in samples { peak = max(peak, abs(v)) }
                }
            }
            let peakDB = Decibels.fromLinear(Double(peak))
            if peakDB.isFinite, peakDB > Self.ceilingDB + Self.limiterAllowanceDB {
                gainDB = Self.ceilingDB + Self.limiterAllowanceDB - peakDB
            }
        }

        // 2. The curve, the level and the limiter.
        job.status("Applying the EQ…")
        let processor = Processor(sections: sections, channels: plan.channels, gainDB: gainDB, sampleRate: plan.sampleRate,
                                  limit: o.preventClipping)
        let output = job.output(for: input, suffix: "-eq", ext: plan.ext)
        let scratch = job.scratchFile(ext: "m4a")
        let start = o.preventClipping ? 0.35 : 0
        try await SoundRewrite.run(source, plan: plan, output: output, scratch: scratch, progress: { job.progress(start + $0 * (1 - start)) },
                                   process: { processor.process($0) }, finish: { processor.finish() })

        var notes = ["\(o.curve.title): " + Equalizer.describe(bands) + "."]
        if gainDB < -0.05 {
            notes.append("Turned down by \(Decibels.format(-gainDB)) dB so the boost doesn't clip.")
        }
        if let limiter = processor.limiter, limiter.maxReductionDB > 0.1 {
            notes.append("The loudest peaks were held down by up to \(Decibels.format(limiter.maxReductionDB)) dB.")
        }
        if let note = plan.note { notes.append(note) }
        return ToolProduct(file: output, notes: notes, detail: plan.detail)
    }

    /// Filters, gain and limiter, kept across the blocks.
    final class Processor {
        var chains: [BiquadChain]
        let gain: Float
        var limiter: PeakLimiter?

        init(sections: [Biquad], channels: Int, gainDB: Double, sampleRate: Double, limit: Bool) {
            chains = (0..<channels).map { _ in BiquadChain(sections) }
            gain = Float(Decibels.toLinear(gainDB))
            limiter = limit ? PeakLimiter(ceiling: Decibels.toLinear(AudioEQTool.ceilingDB), sampleRate: sampleRate, channels: channels) : nil
        }

        func process(_ block: [[Float]]) -> [[Float]] {
            var out = block
            for c in 0..<min(out.count, chains.count) {
                chains[c].process(&out[c])
                if gain != 1 {
                    let g = gain
                    out[c] = out[c].map { $0 * g }
                }
            }
            guard limiter != nil else {
                // No limiter: at least don't wrap around at full scale.
                return out.map { $0.map { min(1, max(-1, $0)) } }
            }
            return limiter!.process(out)
        }

        func finish() -> [[Float]] {
            guard limiter != nil else { return [] }
            return limiter!.finish()
        }
    }
}
