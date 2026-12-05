import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Reduce background noise, mains hum and rumble in voice recordings and videos, on this Mac.
/// Apple's voice isolation where macOS has it, else FileCaddy's own spectral noise reduction;
/// hum notches and a rumble filter either way. A video's picture is kept as it is.
public struct CleanUpAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Method: String, Codable, Sendable, CaseIterable {
            /// Apple's voice isolation when this Mac has it, else noise reduction.
            case auto
            /// Apple's voice isolation (speech only; music and other sounds are removed too).
            case voiceIsolation
            /// FileCaddy's noise reduction: learns the background from the quietest moments.
            case noiseReduction
            /// Only hum and rumble.
            case off
        }

        public enum Strength: String, Codable, Sendable, CaseIterable {
            case light, medium, strong

            var level: Int { self == .light ? 0 : self == .medium ? 1 : 2 }
            /// How much of the isolated voice replaces the original.
            var mix: Float { self == .light ? 0.6 : self == .medium ? 0.85 : 1 }
        }

        public enum Hum: String, Codable, Sendable, CaseIterable {
            case auto
            case hz50 = "50"
            case hz60 = "60"
            case off
        }

        public var method: Method = .auto
        public var strength: Strength = .medium
        public var hum: Hum = .auto
        /// Cut everything under 80 Hz: rumble, handling noise, wind.
        public var removeRumble: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var gentle = Options(); gentle.method = .noiseReduction; gentle.strength = .light
            var noisy = Options(); noisy.strength = .strong
            var humOnly = Options(); humOnly.method = .off
            return [
                ToolPreset("Voice recording", detail: "Background noise, hum and rumble", Options()),
                ToolPreset("Gentle", detail: "Light noise reduction, keeps the room sound", gentle),
                ToolPreset("Noisy room", detail: "As much noise out as possible", noisy),
                ToolPreset("Hum and rumble only", detail: "Leaves everything else alone", humOnly),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "clean-up-audio",
        name: "Clean Up Audio",
        summary: "Reduce background noise, hum and rumble in voice recordings and videos, on this Mac.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["noise", "denoise", "noise reduction", "remove noise", "hum", "buzz", "hiss", "rumble", "voice isolation",
                   "background noise", "clean", "enhance speech", "podcast"],
        pickerRank: 30,
        maxParallel: 2
    )

    /// Seconds listened to for hum, and for checking voice isolation works.
    static let humSample = 60.0
    static let probeSample = 4.0
    static let rumbleCutoff = 80.0

    final class Chain {
        var filters: [BiquadChain]
        var denoiser: SpectralDenoiser?
        var isolation: VoiceIsolation?

        init(filters: [BiquadChain]) { self.filters = filters }

        func filter(_ block: [[Float]]) -> [[Float]] {
            var out = block
            for c in 0..<out.count where c < filters.count && !filters[c].isEmpty { filters[c].process(&out[c]) }
            return out
        }

        func process(_ block: [[Float]]) throws -> [[Float]] {
            let filtered = filter(block)
            if let isolation { return try isolation.process(filtered) }
            if let denoiser { return denoiser.process(filtered) }
            return filtered
        }

        func finish() throws -> [[Float]] {
            if let isolation { return try isolation.finish() }
            if let denoiser { return denoiser.finish() }
            return []
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(name)” has no sound to clean up.") }
        try source.requireDuration()
        let plan = AudioOutputPlan.make(for: source)
        let rate = plan.sampleRate, channels = plan.channels
        var notes: [String] = []
        var done: [String] = []

        // Hum: listen to the first minute.
        var hum: HumFrequency?
        switch o.hum {
        case .hz50: hum = .hz50
        case .hz60: hum = .hz60
        case .off: hum = nil
        case .auto:
            job.status("Listening for hum…")
            var detector = HumDetector(sampleRate: rate)
            let range = CMTimeRange(start: .zero, duration: CMTime(seconds: min(source.duration, Self.humSample), preferredTimescale: 600))
            try PCMDecoder.read(source, sampleRate: rate, channels: 1, timeRange: range, progress: { job.progress($0 * 0.05) }) {
                detector.process($0[0])
            }
            hum = detector.detected
        }
        func filters() -> [BiquadChain] {
            var sections: [Biquad] = []
            if o.removeRumble { sections.append(.highPass(frequency: Self.rumbleCutoff, sampleRate: rate)) }
            if let hum { sections += hum.notches(sampleRate: rate) }
            return (0..<channels).map { _ in BiquadChain(sections) }
        }
        if let hum { done.append("\(hum.label) hum removed") }
        if o.removeRumble { done.append("rumble under \(Int(Self.rumbleCutoff)) Hz cut") }

        let chain = Chain(filters: filters())

        // Voice isolation, checked on a few seconds first.
        var method = o.method
        if method == .auto || method == .voiceIsolation {
            var works = false
            if VoiceIsolation.isAvailable {
                job.status("Checking voice isolation…")
                let probeChain = Chain(filters: filters())
                var probe = [[Float]](repeating: [], count: channels)
                let range = CMTimeRange(start: .zero, duration: CMTime(seconds: min(source.duration, Self.probeSample), preferredTimescale: 600))
                try PCMDecoder.read(source, sampleRate: rate, channels: channels, timeRange: range) { block in
                    let f = probeChain.filter(block)
                    for c in 0..<channels { probe[c] += f[c] }
                }
                works = VoiceIsolation.works(on: probe, sampleRate: rate, mix: o.strength.mix)
            }
            if works {
                chain.isolation = try VoiceIsolation(sampleRate: rate, channels: channels, mix: o.strength.mix)
                done.insert("voice isolated (Apple's voice isolation, on this Mac)", at: 0)
            } else {
                if method == .voiceIsolation {
                    notes.append("This Mac's voice isolation isn't available, so FileCaddy's own noise reduction was used.")
                }
                method = .noiseReduction
            }
        }

        if method == .noiseReduction {
            job.status("Learning the background noise…")
            guard let learner = NoiseLearner(sampleRate: rate, channels: channels, duration: source.duration) else {
                throw ToolFailure("Noise reduction couldn't start.")
            }
            let learnChain = Chain(filters: filters())
            try PCMDecoder.read(source, sampleRate: rate, channels: channels, progress: { job.progress(0.05 + $0 * 0.3) }) {
                learner.process(learnChain.filter($0))
            }
            let s = SpectralGate.strength(o.strength.level)
            if learner.profiler.count >= 4, let noise = learner.profiler.profile,
               let denoiser = SpectralDenoiser(sampleRate: rate, channels: channels,
                                               gate: SpectralGate(noise: noise, reductionDB: s.reductionDB, overSubtraction: s.overSubtraction)) {
                chain.denoiser = denoiser
                done.insert("background noise lowered by up to \(Int(s.reductionDB)) dB", at: 0)
            } else {
                notes.append("Too short (or too quiet) to learn its background noise, so only hum and rumble were treated.")
            }
        }

        guard !done.isEmpty else {
            throw ToolSkip("Nothing to clean: no hum was found, and noise reduction and the rumble filter are off.")
        }

        job.status("Cleaning up…")
        let output = job.output(for: input, suffix: "-clean", ext: plan.ext)
        let start = method == .noiseReduction ? 0.35 : 0.05
        try await SoundRewrite.run(source, plan: plan, output: output, scratch: job.scratchFile(ext: "m4a"),
                                   progress: { job.progress(start + $0 * (1 - start)) },
                                   process: { try chain.process($0) }, finish: { try chain.finish() })
        let summary = done.joined(separator: ", ")
        notes.insert(String(summary.prefix(1)).uppercased() + String(summary.dropFirst()) + ".", at: 0)
        if let note = plan.note { notes.append(note) }
        let how = chain.isolation != nil ? "Voice isolation" : chain.denoiser != nil ? "Noise reduction" : "Filters"
        return ToolProduct(file: output, notes: notes, detail: "\(how) · \(plan.detail)")
    }
}
