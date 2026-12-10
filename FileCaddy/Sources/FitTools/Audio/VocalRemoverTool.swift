import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Vocal Remover: the backing track without the singing (karaoke), the voice on its own, or both.
///
/// - With Apple's voice isolation (the audio unit Clean Up Audio uses): pass 1 runs the song through
///   it to get the voice, saved to a scratch file; that is lined up with the original by
///   cross-correlation and, in pass 2, taken away from it with a least-squares gain per block
///   (`SignalAlignment`, `VocalSubtractor` in FitCore). "Vocals only" is the isolated voice.
/// - Without it (or when asked): centre-channel cancellation of a stereo song, keeping the bass
///   below about 150 Hz from the centre (`CentreCanceller` in FitCore).
///
/// Quality, honestly: voice isolation is made for speech, so sung vocals with heavy effects,
/// harmonies and backing vocals leave traces, and instruments in the voice's range can sound
/// thinner. Centre removal also takes out anything else mixed dead centre and leaves stereo reverb.
/// A trained separation model does better; see `Engine` for where one plugs in.
public struct VocalRemoverTool: FileTool {
    public struct Options: ToolOptions {
        public enum Method: String, Codable, Sendable, CaseIterable {
            /// Voice isolation when this Mac has it, else centre removal.
            case auto
            /// Apple's voice isolation, subtracted from the original.
            case voiceIsolation
            /// Remove what's in the centre of a stereo mix.
            case centre
        }

        public var output: StemChoice = .instrumental
        public var method: Method = .auto
        /// Centre removal: keep the centre's bass (kick and bass guitar are mixed centre too).
        public var keepBass: Bool = true
        /// Centre removal: the centre is kept below this, in Hz.
        public var bassCutoff: Int = 150

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var vocals = Options(); vocals.output = .vocals
            var both = Options(); both.output = .both
            var centre = Options(); centre.method = .centre
            return [
                ToolPreset("Instrumental", detail: "The music without the singing, for karaoke", Options()),
                ToolPreset("Vocals only", detail: "The voice on its own (a cappella)", vocals),
                ToolPreset("Both", detail: "Instrumental and vocals, as two files", both),
                ToolPreset("Centre cut", detail: "Old-style karaoke for stereo songs: removes what's in the middle", centre),
            ]
        }
    }

    /// How the voice is separated.
    ///
    /// SEAM (Core ML separation model): a source-separation model (for example a Demucs or
    /// Open-Unmix conversion; their code is MIT, check the pretrained weights' licence) becomes a
    /// third case here, chosen first by `.auto` when it's on the Mac. It would produce the vocal stem
    /// in pass 1 exactly where `VoiceIsolation` does now (`separateVoice`); lining up, subtracting
    /// and writing stay as they are. No model is bundled or downloaded in this build.
    enum Engine {
        case voiceIsolation
        case centre
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "vocal-remover",
        name: "Vocal Remover",
        summary: "Take the vocals out of a song for karaoke, or keep only the vocals, on this Mac.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["vocal remover", "remove vocals", "karaoke", "instrumental", "instrumental maker", "karaoke maker",
                   "acapella", "a cappella", "vocals only", "isolate vocals", "stems", "voice", "backing track"],
        pickerRank: 50,
        maxParallel: 2
    )

    /// Seconds checked before trusting voice isolation, and listened to when lining it up.
    static let probeSeconds = 4.0
    static let alignSeconds = 10.0
    /// The voice is searched for this far either side of where it should be, in seconds.
    static let maxShift = 0.05

    /// A mutable value the decode and rewrite closures can share.
    final class Box<T> {
        var value: T
        init(_ value: T) { self.value = value }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        guard (40...400).contains(o.bassCutoff) else {
            throw ToolFailure("The bass cut-off must be between 40 and 400 Hz.")
        }
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(name)” has no sound.") }
        try source.requireDuration()
        let plan = AudioOutputPlan.make(for: source)
        let rate = plan.sampleRate, channels = plan.channels
        var notes: [String] = []

        var engine = Engine.centre
        if o.method != .centre {
            if VoiceIsolation.isAvailable {
                job.status("Checking voice isolation…")
                var probe = [[Float]](repeating: [], count: channels)
                let range = CMTimeRange(start: .zero, duration: CMTime(seconds: min(source.duration, Self.probeSeconds), preferredTimescale: 600))
                try PCMDecoder.read(source, sampleRate: rate, channels: channels, timeRange: range) { block in
                    for c in 0..<channels { probe[c] += block[c] }
                }
                if VoiceIsolation.works(on: probe, sampleRate: rate, mix: 1) { engine = .voiceIsolation }
            }
            if engine == .centre {
                guard o.output != .vocals else {
                    throw ToolFailure("Vocals only needs Apple's voice isolation, which isn't available on this Mac.",
                                      suggestion: "Choose Instrumental to remove the vocals from the centre of a stereo song instead.")
                }
                notes.append("This Mac's voice isolation isn't available, so the centre of the stereo mix was removed instead.")
            }
        }

        switch engine {
        case .centre:
            let output = try await removeCentre(source, plan: plan, options: o, job: job)
            notes.insert("Removed what's in the centre of the mix, usually the lead vocal\(o.keepBass ? ", keeping the bass under \(o.bassCutoff) Hz" : "").", at: 0)
            if o.output == .both { notes.append("Vocals on their own need Apple's voice isolation, so only the instrumental was made.") }
            notes.append("Anything else mixed in the centre goes too, and vocals with stereo reverb or harmonies may still be heard.")
            if let note = plan.note { notes.append(note) }
            return ToolProduct(files: [ProducedFile(url: output)], notes: notes, detail: "Centre removal · \(plan.detail)")
        case .voiceIsolation:
            let files = try await separate(source, plan: plan, options: o, job: job, notes: &notes)
            if let note = plan.note { notes.append(note) }
            return ToolProduct(files: files, notes: notes, detail: "Voice isolation · \(plan.detail)")
        }
    }

    // MARK: Centre removal

    func removeCentre(_ source: MediaSource, plan: AudioOutputPlan, options o: Options, job: ToolJob<Options>) async throws -> URL {
        let name = source.url.lastPathComponent
        guard plan.channels == 2 else {
            throw ToolFailure("“\(name)” is mono, so its vocals can't be taken out of the centre of a stereo mix.",
                              suggestion: "Centre removal needs a stereo song. On a Mac with Apple's voice isolation, choose Automatic.")
        }
        // A stereo file whose two channels are the same is really mono.
        var probe: [[Float]] = [[], []]
        let range = CMTimeRange(start: .zero, duration: CMTime(seconds: min(source.duration, 30), preferredTimescale: 600))
        try PCMDecoder.read(source, sampleRate: plan.sampleRate, channels: 2, timeRange: range) { block in
            probe[0] += block[0]
            probe[1] += block[1]
        }
        guard CentreCanceller.stereoWidth(left: probe[0], right: probe[1]) > 0.0005 else {
            throw ToolFailure("The left and right channels of “\(name)” are the same, so there's no centre to take the vocals from.",
                              suggestion: "This needs a real stereo song. On a Mac with Apple's voice isolation, choose Automatic.")
        }
        job.status("Removing the centre…")
        let canceller = Box(CentreCanceller(sampleRate: plan.sampleRate, bassCutoff: o.keepBass ? Double(o.bassCutoff) : 0))
        let output = job.output(for: source.url, suffix: "-instrumental", ext: plan.ext)
        try await SoundRewrite.run(source, plan: plan, output: output, scratch: job.scratchFile(ext: "m4a"),
                                   progress: { job.progress($0) },
                                   process: { canceller.value.process($0) }, finish: { [] })
        return output
    }

    // MARK: Voice isolation

    /// Float settings for the scratch file holding the separated voice.
    static func stemSettings(rate: Double, channels: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
    }

    static func mono(_ block: [[Float]]) -> [Float] {
        guard let first = block.first else { return [] }
        guard block.count > 1 else { return first }
        var out = first
        for c in 1..<block.count {
            for i in 0..<min(out.count, block[c].count) { out[i] += block[c][i] }
        }
        let scale = 1 / Float(block.count)
        for i in 0..<out.count { out[i] *= scale }
        return out
    }

    func separate(_ source: MediaSource, plan: AudioOutputPlan, options o: Options, job: ToolJob<Options>,
                  notes: inout [String]) async throws -> [ProducedFile] {
        let rate = plan.sampleRate, channels = plan.channels
        let wantsInstrumental = o.output.wantsInstrumental, wantsVocals = o.output.wantsVocals

        // Pass 1: the voice, to a scratch file, with a stretch of both kept for lining them up.
        job.status("Finding the voice…")
        let stem = job.scratchFile(ext: "caf")
        let (frames, lag) = try separateVoice(source, plan: plan, to: stem, job: job, span: wantsInstrumental ? 0.5 : 0.85)
        defer { try? FileManager.default.removeItem(at: stem) }
        if lag != 0 {
            notes.append("Lined the voice up with the song (it was \(String(format: "%.1f", abs(Double(lag)) / rate * 1_000)) ms \(lag > 0 ? "late" : "early")).")
        }

        var files: [ProducedFile] = []
        if wantsInstrumental {
            job.status("Taking the voice away…")
            let reader = try StemReader(url: stem, lag: lag, channels: channels)
            let subtractor = Box(VocalSubtractor(channels: channels))
            let output = job.output(for: source.url, suffix: "-instrumental", ext: plan.ext)
            let start = 0.5, span = wantsVocals ? 0.35 : 0.5
            try await SoundRewrite.run(source, plan: plan, output: output, scratch: job.scratchFile(ext: "m4a"),
                                       progress: { job.progress(start + $0 * span) },
                                       process: { block in
                                           let voice = try reader.read(block.first?.count ?? 0)
                                           return subtractor.value.process(original: block, vocal: voice)
                                       },
                                       finish: { [] })
            files.append(ProducedFile(url: output))
        }
        if wantsVocals {
            job.status("Saving the vocals…")
            let reader = try StemReader(url: stem, lag: lag, channels: channels)
            let output = job.output(for: source.url, suffix: "-vocals", ext: plan.ext)
            let audio = plan.isVideo ? job.scratchFile(ext: "m4a") : output
            let writer = try PCMFileWriter(url: audio, settings: plan.settings)
            var remaining = frames
            let start = 0.85, span = plan.isVideo ? 0.1 : 0.15
            while remaining > 0 {
                try Task.checkCancellation()
                let n = min(32_768, remaining)
                try writer.write(try reader.read(n))
                remaining -= n
                job.progress(start + span * (1 - Double(remaining) / Double(max(frames, 1))))
            }
            writer.close()
            if plan.isVideo {
                try await SoundtrackSwap.replaceAudio(of: source, with: audio, to: output, fileType: plan.videoFileType) {
                    job.progress(0.95 + $0 * 0.05)
                }
                try? FileManager.default.removeItem(at: audio)
            }
            files.append(ProducedFile(url: output))
        }

        var what: [String] = []
        if wantsInstrumental { what.append("the instrumental") }
        if wantsVocals { what.append("the vocals") }
        notes.insert("Made \(what.joined(separator: " and ")) with Apple's voice isolation, on this Mac.", at: 0)
        notes.append("Voice isolation is made for speech: effects, harmonies and backing vocals can leave traces, and some instruments may sound thinner.")
        return files
    }

    /// Runs the whole sound through voice isolation into `stem` (32-bit float), and works out how
    /// far the voice is shifted from the original. Returns the number of frames and that lag.
    func separateVoice(_ source: MediaSource, plan: AudioOutputPlan, to stem: URL, job: ToolJob<Options>, span: Double) throws -> (frames: Int, lag: Int) {
        let rate = plan.sampleRate, channels = plan.channels
        let isolation = try VoiceIsolation(sampleRate: rate, channels: channels, mix: 1)
        let writer = try PCMFileWriter(url: stem, settings: Self.stemSettings(rate: rate, channels: channels))
        // Line up on ten seconds from 30 s in (past most intros), or from the start of a short file.
        let alignStart = source.duration > 45 ? Int(rate * 30) : 0
        let alignLength = Int(rate * Self.alignSeconds)
        var original: [Float] = [], voice: [Float] = []
        var originalAt = 0, voiceAt = 0
        func keep(_ mono: [Float], at position: inout Int, into probe: inout [Float]) {
            let end = position + mono.count
            let from = max(alignStart, position), to = min(alignStart + alignLength, end)
            if from < to { probe += mono[(from - position)..<(to - position)] }
            position = end
        }
        var frames = 0
        try PCMDecoder.read(source, sampleRate: rate, channels: channels, progress: { job.progress($0 * span) }) { block in
            frames += block.first?.count ?? 0
            keep(Self.mono(block), at: &originalAt, into: &original)
            let separated = try isolation.process(block)
            keep(Self.mono(separated), at: &voiceAt, into: &voice)
            try writer.write(separated)
        }
        let rest = try isolation.finish()
        keep(Self.mono(rest), at: &voiceAt, into: &voice)
        try writer.write(rest)
        writer.close()
        guard frames > 0 else { throw ToolFailure("“\(source.url.lastPathComponent)” has no sound to separate.") }

        let found = SignalAlignment.bestLag(reference: original, delayed: voice, maxLag: Int(rate * Self.maxShift))
        // A weak match (an instrumental passage) says nothing; the unit already reports its delay.
        let lag = found.correlation >= 0.1 ? found.lag : 0
        return (frames, lag)
    }
}

/// Reads the separated voice back in blocks the same size as the original's, shifted by `lag`
/// samples (positive: the voice ran late, so its start is skipped; negative: silence is added first).
final class StemReader {
    private let file: AVAudioFile
    private let channels: Int
    private var silence: Int

    init(url: URL, lag: Int, channels: Int) throws {
        do {
            file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            throw ToolFailure("Couldn't read back the separated voice: \(error.localizedDescription)")
        }
        self.channels = max(1, channels)
        silence = lag < 0 ? -lag : 0
        if lag > 0 { file.framePosition = min(AVAudioFramePosition(lag), file.length) }
    }

    /// Exactly `count` frames per channel; silence past the end.
    func read(_ count: Int) throws -> [[Float]] {
        var out = [[Float]](repeating: [Float](repeating: 0, count: count), count: channels)
        guard count > 0 else { return out }
        var filled = 0
        if silence > 0 {
            filled = min(silence, count)
            silence -= filled
        }
        let wanted = count - filled
        guard wanted > 0, file.framePosition < file.length else { return out }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(wanted)) else {
            throw ToolFailure("Not enough memory to read the separated voice.")
        }
        do {
            try file.read(into: buffer, frameCount: AVAudioFrameCount(wanted))
        } catch {
            throw ToolFailure("Couldn't read back the separated voice: \(error.localizedDescription)")
        }
        let got = Int(buffer.frameLength)
        if got > 0, let data = buffer.floatChannelData {
            let available = Int(file.processingFormat.channelCount)
            for c in 0..<channels {
                let source = data[min(c, available - 1)]
                for i in 0..<got { out[c][filled + i] = source[i] }
            }
        }
        return out
    }
}
