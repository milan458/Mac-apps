import AVFoundation
import Foundation
import FitCore

/// Change Pitch: moves a song or recording up or down by semitones (and cents) without changing
/// its speed or length. Apple's time-pitch unit (`AVAudioUnitTimePitch`) in an offline
/// AVAudioEngine, fed block by block from the shared PCM pipeline, so any length works in constant
/// memory; its processing delay is measured and taken off, so the result lines up with the
/// original. A video's picture is copied as it is.
public struct ChangePitchTool: FileTool {
    public struct Options: ToolOptions {
        /// −12…+12 semitones (12 is an octave).
        public var semitones: Int = 1
        /// −100…+100 cents, for fine tuning (100 cents is a semitone).
        public var cents: Int = 0

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ s: Int) -> Options { var o = Options(); o.semitones = s; return o }
            return [
                ToolPreset("Up 1 semitone", detail: "Half a step higher", make(1)),
                ToolPreset("Down 1 semitone", detail: "Half a step lower", make(-1)),
                ToolPreset("Up 2 semitones", detail: "A whole step higher", make(2)),
                ToolPreset("Down 2 semitones", detail: "A whole step lower", make(-2)),
                ToolPreset("Up an octave", detail: "12 semitones higher", make(12)),
                ToolPreset("Down an octave", detail: "12 semitones lower", make(-12)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "change-pitch",
        name: "Change Pitch",
        summary: "Change a song's key, up or down by semitones, without changing its speed. Works on videos' sound too.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["pitch changer", "pitch shifter", "change key", "transpose", "transpose audio", "key changer", "semitone",
                   "octave", "tune", "karaoke", "higher", "lower", "pitch"],
        pickerRank: 53,
        maxParallel: 2
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard PitchShift.semitoneRange.contains(o.semitones) else {
            throw ToolFailure("Semitones have to be between −12 and +12.", suggestion: "12 semitones is an octave.")
        }
        guard PitchShift.centRange.contains(o.cents) else {
            throw ToolFailure("Cents have to be between −100 and +100.", suggestion: "100 cents is one semitone.")
        }
        let cents = PitchShift.cents(semitones: o.semitones, cents: o.cents)
        guard cents != 0 else { throw ToolSkip("The pitch change is 0, so the sound wouldn't change.") }

        let input = job.input
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(input.lastPathComponent)” has no sound to change.") }
        try source.requireDuration()
        let plan = AudioOutputPlan.make(for: source)
        let shifter = try PitchRenderer(cents: cents, sampleRate: plan.sampleRate, channels: plan.channels)
        let output = job.output(for: input, suffix: Self.suffix(cents), ext: plan.ext)
        let scratch = job.scratchFile(ext: "m4a")
        job.status("Changing the pitch…")
        try await SoundRewrite.run(source, plan: plan, output: output, scratch: scratch, progress: job.progress,
                                   process: { try shifter.process($0) }, finish: { try shifter.finish() })

        var notes = ["Moved \(PitchShift.describe(cents: cents)); the length is the same."]
        if shifter.limiter.maxReductionDB > 0.1 {
            notes.append("A few peaks were held down by up to \(Decibels.format(shifter.limiter.maxReductionDB)) dB so they don't clip.")
        }
        if let note = plan.note { notes.append(note) }
        return ToolProduct(file: output, notes: notes, detail: "Apple time-pitch · \(plan.detail)")
    }

    /// "-up-2", "-down-12", "-up-1.3".
    static func suffix(_ cents: Int) -> String {
        let size = abs(cents)
        let amount = size % 100 == 0 ? "\(size / 100)" : String(format: "%.2f", Double(size) / 100)
            .replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return (cents > 0 ? "-up-" : "-down-") + amount
    }
}

/// An offline AVAudioEngine with a time-pitch unit: blocks go in, the same number of shifted
/// frames come out (after the unit's delay is skipped), then a limiter keeps peaks under −1 dBFS.
final class PitchRenderer {
    private let engine: AVAudioEngine
    private let player: AVAudioPlayerNode
    private let format: AVAudioFormat
    private let output: AVAudioPCMBuffer
    private let channels: Int
    /// The unit's delay in frames, and how much of it is still to be thrown away.
    private let latencyFrames: Int
    private var skip: Int
    private var scheduled = 0
    private var rendered = 0
    /// Frames kept in hand: the unit reads ahead, and must never run out of input mid-file.
    private let margin: Int
    var limiter: PeakLimiter

    init(cents: Int, sampleRate: Double, channels: Int) throws {
        let count = max(1, channels)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(count)) else {
            throw ToolFailure("Couldn't set up the pitch change for this sound.")
        }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        pitch.pitch = Float(cents)
        pitch.rate = 1
        engine.attach(player)
        engine.attach(pitch)
        do {
            // Offline first, so nothing touches the Mac's sound output.
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4_096)
            engine.connect(player, to: pitch, format: format)
            engine.connect(pitch, to: engine.mainMixerNode, format: format)
            try engine.start()
        } catch {
            throw ToolFailure("Couldn't start Apple's pitch processor: \(error.localizedDescription)",
                              suggestion: "Try again; if it keeps happening, restart the Mac.")
        }
        player.play()
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            engine.stop()
            throw ToolFailure("Not enough memory to change the pitch.")
        }
        let latency = max(pitch.latency, pitch.auAudioUnit.latency, engine.mainMixerNode.latency)
        let latencyFrames = latency.isFinite ? max(0, Int((latency * sampleRate).rounded())) : 0
        self.engine = engine
        self.player = player
        self.format = format
        self.output = buffer
        self.channels = count
        self.latencyFrames = latencyFrames
        skip = latencyFrames
        margin = max(16_384, latencyFrames * 2 + 8_192)
        limiter = PeakLimiter(ceiling: Decibels.toLinear(-1), sampleRate: sampleRate, channels: count)
    }

    deinit {
        engine.stop()
    }

    func process(_ block: [[Float]]) throws -> [[Float]] {
        guard let count = block.first?.count, count > 0 else { return [] }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let data = buffer.floatChannelData else {
            throw ToolFailure("Not enough memory to change the pitch.")
        }
        buffer.frameLength = AVAudioFrameCount(count)
        for c in 0..<channels {
            let source = block[min(c, block.count - 1)]
            source.withUnsafeBufferPointer { data[c].update(from: $0.baseAddress!, count: min(count, $0.count)) }
        }
        player.scheduleBuffer(buffer, completionHandler: nil)
        scheduled += count
        // Render only what the unit can make without reading past the input it has.
        return try render(upTo: scheduled - margin)
    }

    /// The rest: everything scheduled, plus the delay's worth so the end isn't cut off.
    func finish() throws -> [[Float]] {
        let rest = try render(upTo: scheduled + latencyFrames)
        let tail = limiter.finish()
        guard !tail.isEmpty, let n = tail.first?.count, n > 0 else { return rest }
        return (0..<channels).map { rest[$0] + tail[$0] }
    }

    /// Renders until `target` frames have come out of the engine (counting the delay skipped).
    private func render(upTo target: Int) throws -> [[Float]] {
        var collected = [[Float]](repeating: [], count: channels)
        var stalls = 0
        while rendered < target {
            try Task.checkCancellation()
            let frames = AVAudioFrameCount(min(Int(engine.manualRenderingMaximumFrameCount), target - rendered))
            let status: AVAudioEngineManualRenderingStatus
            do {
                status = try engine.renderOffline(frames, to: output)
            } catch {
                throw ToolFailure("Apple's pitch processor stopped: \(error.localizedDescription)")
            }
            var got = 0
            switch status {
            case .success:
                got = Int(output.frameLength)
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                got = 0
            case .error:
                throw ToolFailure("Apple's pitch processor stopped partway.", suggestion: "Try again; if it keeps happening, convert the file to WAV first.")
            @unknown default:
                throw ToolFailure("Apple's pitch processor stopped partway.")
            }
            guard got > 0, let data = output.floatChannelData else {
                stalls += 1
                if stalls > 200 { throw ToolFailure("Apple's pitch processor stopped responding.", suggestion: "Try again.") }
                continue
            }
            stalls = 0
            rendered += got
            var from = 0
            if skip > 0 {
                from = min(skip, got)
                skip -= from
            }
            guard from < got else { continue }
            for c in 0..<channels {
                let channel = data[min(c, Int(output.format.channelCount) - 1)]
                collected[c].append(contentsOf: UnsafeBufferPointer(start: channel + from, count: got - from))
            }
        }
        guard let n = collected.first?.count, n > 0 else { return collected }
        return limiter.process(collected)
    }
}
