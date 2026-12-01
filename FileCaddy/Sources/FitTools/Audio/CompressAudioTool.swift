import AVFoundation
import Foundation
import FitCore

/// Make voice memos, podcasts and recordings smaller (AAC in .m4a), or fit them under a size.
public struct CompressAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Profile: String, Codable, Sendable, CaseIterable {
            /// Speech: mono, 64 kbps.
            case voice
            /// Music: stereo kept, 128 kbps.
            case music
            /// As small as it gets while staying clear: mono, 32 kbps, 22 kHz.
            case smallest
        }

        public enum Channels: String, Codable, Sendable, CaseIterable {
            case auto, mono, stereo
        }

        public var profile: Profile = .voice
        /// AAC bitrate in kbps. nil uses the profile's.
        public var bitrate: Int?
        public var channels: Channels = .auto
        /// Sample rate in Hz (never raised above the original). nil uses the profile's.
        public var sampleRate: Int?
        /// A size target: preset id ("email") or a size ("10MB"). The bitrate is lowered to fit.
        public var fitUnder: String?

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func p(_ profile: Profile) -> Options { var o = Options(); o.profile = profile; return o }
            var email = Options(); email.fitUnder = SizeTargets.email.id
            return [
                ToolPreset("Voice", detail: "Voice memos, talks and podcasts", p(.voice)),
                ToolPreset("Music", detail: "Stereo, sounds like the original", p(.music)),
                ToolPreset("Smallest", detail: "Speech you only need to understand", p(.smallest)),
                ToolPreset("Email 25 MB", detail: "Gmail and Outlook attachments", email),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "compress-audio",
        name: "Compress Audio",
        summary: "Make voice memos, podcasts and recordings smaller, or fit them under a size limit.",
        categories: [.audio],
        accepts: [.audio],
        outputMustBeSmaller: true,
        keywords: ["shrink", "reduce", "smaller", "voice memo", "podcast", "recording", "m4a", "aac", "fit under", "wav"],
        pickerRank: 15
    )

    /// One encoding setup: channels, sample rate and the AAC bitrates the encoder allows for it.
    struct Setup: Equatable {
        var channels: Int
        var sampleRate: Double
        var bitrates: [Int]

        init(channels: Int, sampleRate: Double) {
            self.channels = channels
            self.sampleRate = sampleRate
            bitrates = AACEncoding.applicableBitrates(sampleRate: sampleRate, channels: channels)
        }

        var minBitrate: Int { bitrates.first ?? 16_000 }
        var maxBitrate: Int { bitrates.last ?? 320_000 }
        func snap(_ bps: Double) -> Int { AACEncoding.snap(bps, to: bitrates) }

        var label: String {
            let rate = sampleRate.truncatingRemainder(dividingBy: 1000) == 0
                ? String(format: "%.0f kHz", sampleRate / 1000) : String(format: "%.1f kHz", sampleRate / 1000)
            return "\(channels == 1 ? "mono" : "stereo") · \(rate)"
        }
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let source = try Self.inspect(input)
        guard source.duration > 0.05 else { throw ToolFailure("“\(input.lastPathComponent)” has no playable length.") }

        // What the profile (and any explicit settings) ask for.
        let wantedChannels: Int
        switch o.channels {
        case .mono: wantedChannels = 1
        case .stereo: wantedChannels = min(2, source.channels)
        case .auto: wantedChannels = o.profile == .music ? min(2, source.channels) : 1
        }
        let rateCap: Double = o.sampleRate.map { Double($0) } ?? (o.profile == .smallest ? 22_050 : 48_000)
        let wantedRate = AudioSettings.aacSampleRate(for: min(source.sampleRate, max(8_000, rateCap)))
        let profileKbps: Int
        switch o.profile {
        case .voice: profileKbps = 64
        case .music: profileKbps = wantedChannels == 1 ? 96 : 128
        case .smallest: profileKbps = 32
        }
        let wantedBps = Double(max(8, o.bitrate ?? profileKbps) * 1_000)
        let output = job.output(for: input, suffix: "-compressed", ext: "m4a")

        guard let targetText = o.fitUnder, !targetText.trimmingCharacters(in: .whitespaces).isEmpty else {
            let setup = Setup(channels: wantedChannels, sampleRate: wantedRate)
            let bps = setup.snap(wantedBps)
            try encode(input, to: output, setup: setup, bitrate: bps, progress: job.progress)
            return ToolProduct(file: output, detail: "AAC \(bps / 1000) kbps · \(setup.label)")
        }

        guard let target = SizeTargets.resolve(targetText) else {
            throw ToolFailure("“\(targetText)” isn't a size.", suggestion: "Use a size like 10MB, or a preset like email.")
        }
        let inputBytes = ByteSize.of(input)
        if inputBytes <= target.bytes {
            throw ToolSkip("Already under \(target.label) (\(ByteSize.format(inputBytes))), so nothing needed doing.")
        }
        // Bits per second the size allows, leaving room for the container.
        let budget = target.budget
        let budgetBps = Double(budget) * 8 * 0.97 / source.duration

        // Lower bitrates sound better in mono and at lower sample rates, so step those down first.
        var candidates = [Setup(channels: wantedChannels, sampleRate: wantedRate)]
        for rate in [wantedRate, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000] where rate <= wantedRate {
            let s = Setup(channels: 1, sampleRate: rate)
            if !candidates.contains(where: { $0.channels == s.channels && $0.sampleRate == s.sampleRate }) { candidates.append(s) }
        }
        let setup = candidates.first(where: { $0.minBitrate <= Int(budgetBps) && ($0.channels == 1 || budgetBps >= 64_000) })
            ?? candidates[candidates.count - 1]
        var notes: [String] = []
        let original = candidates[0]
        if setup.channels != original.channels || setup.sampleRate != original.sampleRate {
            notes.append("Made \(setup.label) to fit \(target.label).")
        }

        let upper = Double(max(setup.minBitrate, min(setup.maxBitrate, Int(wantedBps))))
        let lower = Double(setup.minBitrate)
        let maxAttempts = 4
        let passes = PassProgress(passes: maxAttempts, sink: job.progress)
        let outcome = try await FitUnderSearch.run(
            limit: budget, range: lower...max(lower + 1, upper), initialGuess: min(max(budgetBps, lower), upper),
            maxAttempts: maxAttempts, closeEnough: 0.85
        ) { p in
            let attempt = job.scratchFile(ext: "m4a")
            let bps = setup.snap(p)
            try encode(input, to: attempt, setup: setup, bitrate: bps, progress: passes.sinkForCurrentPass)
            passes.nextPass()
            return FitCandidate(url: attempt, parameter: p)
        }
        let used = setup.snap(outcome.best.parameter)
        try FileManager.default.moveItem(at: outcome.best.url, to: output)
        if !outcome.fits {
            notes.append("Couldn't get under \(target.label): the smallest result was \(ByteSize.format(outcome.best.bytes)). Try trimming it first.")
        }
        return ToolProduct(file: output, notes: notes, detail: "AAC \(used / 1000) kbps · \(setup.label)")
    }

    private func encode(_ input: URL, to output: URL, setup: Setup, bitrate: Int, progress: ProgressSink) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: setup.sampleRate,
            AVNumberOfChannelsKey: setup.channels,
            AVEncoderBitRateKey: bitrate,
        ]
        try AudioTranscoder.convert(input, to: output, settings: settings, progress: progress)
    }

    struct SourceInfo {
        let duration: Double
        let sampleRate: Double
        let channels: Int
    }

    static func inspect(_ url: URL) throws -> SourceInfo {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            if MediaSource.ffmpegOnlyExtensions.contains(url.pathExtension.lowercased()) { throw MediaSource.ffmpegFailure(url) }
            throw ToolFailure("Couldn't open “\(url.lastPathComponent)” as audio.", suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
        let format = file.fileFormat
        let rate = format.sampleRate > 0 ? format.sampleRate : 44_100
        return SourceInfo(duration: Double(file.length) / rate, sampleRate: rate, channels: Int(max(1, format.channelCount)))
    }
}

/// What Apple's AAC encoder accepts for a given setup.
enum AACEncoding {
    /// Bitrates (bits per second, ascending) the AAC encoder allows at this rate and channel count.
    static func applicableBitrates(sampleRate: Double, channels: Int) -> [Int] {
        guard let pcm = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels)) else { return [] }
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        guard let aac = AVAudioFormat(streamDescription: &asbd), let converter = AVAudioConverter(from: pcm, to: aac) else { return [] }
        return Array(Set((converter.applicableEncodeBitRates ?? []).map(\.intValue).filter { $0 > 0 })).sorted()
    }

    /// The highest allowed bitrate at or below `bps` (or the lowest allowed one).
    static func snap(_ bps: Double, to allowed: [Int]) -> Int {
        guard !allowed.isEmpty else { return Int(min(max(bps, 16_000), 320_000)) }
        return allowed.last(where: { Double($0) <= bps + 0.5 }) ?? allowed[0]
    }
}
