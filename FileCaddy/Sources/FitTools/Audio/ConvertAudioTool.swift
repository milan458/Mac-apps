import AVFoundation
import Foundation
import FitCore

/// Convert between audio formats: M4A (AAC), WAV, AIFF, FLAC, Apple Lossless.
public struct ConvertAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Format: String, Codable, Sendable, CaseIterable {
            case m4a, wav, aiff, flac, alac, mp3

            var fileExtension: String {
                switch self {
                case .m4a, .alac: return "m4a"
                case .wav: return "wav"
                case .aiff: return "aiff"
                case .flac: return "flac"
                case .mp3: return "mp3"
                }
            }
        }

        public var format: Format = .m4a
        /// AAC bitrate in kbps (M4A only): 128, 192, 256 or 320.
        public var bitrate: Int = 256

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func f(_ format: Format, _ kbps: Int = 256) -> Options { var o = Options(); o.format = format; o.bitrate = kbps; return o }
            return [
                ToolPreset("M4A 256 kbps", detail: "High quality AAC", f(.m4a, 256)),
                ToolPreset("M4A 128 kbps", detail: "Small files, voice and podcasts", f(.m4a, 128)),
                ToolPreset("WAV", detail: "Uncompressed", f(.wav)),
                ToolPreset("AIFF", detail: "Uncompressed, Apple apps", f(.aiff)),
                ToolPreset("FLAC", detail: "Lossless, smaller than WAV", f(.flac)),
                ToolPreset("Apple Lossless", detail: "Lossless M4A for Music", f(.alac)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "convert-audio",
        name: "Convert Audio",
        summary: "Convert audio to M4A, WAV, AIFF, FLAC or Apple Lossless.",
        categories: [.audio],
        accepts: [.audio],
        keywords: ["wav to m4a", "flac", "aac", "aiff", "alac", "audio format", "mp3"],
        pickerRank: 20
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        if o.format == .mp3 {
            throw ToolFailure("MP3 export needs the bundled LAME encoder, which is coming in the next build.",
                              suggestion: "Choose M4A for now: it's smaller and plays everywhere MP3 does.")
        }

        // Read the source format to pick a matching rate and channel count.
        let sourceFormat: AVAudioFormat
        do {
            sourceFormat = try AVAudioFile(forReading: input).fileFormat
        } catch {
            if MediaSource.ffmpegOnlyExtensions.contains(input.pathExtension.lowercased()) { throw MediaSource.ffmpegFailure(input) }
            throw ToolFailure("Couldn't open “\(input.lastPathComponent)” as audio.", suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
        let rate = sourceFormat.sampleRate > 0 ? sourceFormat.sampleRate : 44_100
        let channels = Int(max(1, sourceFormat.channelCount))

        let settings: [String: Any]
        let detail: String
        switch o.format {
        case .m4a:
            let stereo = min(channels, 2)
            var kbps = [128, 192, 256, 320].min(by: { abs($0 - o.bitrate) < abs($1 - o.bitrate) }) ?? 256
            if stereo == 1 { kbps = min(kbps, 160) }
            let aacRate = AudioSettings.aacSampleRate(for: rate)
            let bitrate = AudioSettings.aacBitrate(requested: kbps * 1_000, sampleRate: aacRate, channels: stereo)
            settings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: aacRate,
                AVNumberOfChannelsKey: stereo,
                AVEncoderBitRateKey: bitrate,
            ]
            detail = bitrate < kbps * 1_000
                ? "AAC \(bitrate / 1_000) kbps (the most this \(stereo == 1 ? "mono" : "stereo") \(Int(aacRate / 1_000)) kHz audio can use)"
                : "AAC \(bitrate / 1_000) kbps"
        case .wav, .aiff:
            settings = AudioSettings.filePCM(sampleRate: rate, channels: channels, bigEndian: o.format == .aiff)
            detail = "16-bit PCM"
        case .flac:
            settings = [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitDepthHintKey: 16,
            ]
            detail = "FLAC lossless"
        case .alac:
            settings = [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitDepthHintKey: 16,
            ]
            detail = "Apple Lossless"
        case .mp3:
            throw ToolFailure.notAvailableYet("MP3 export")
        }

        let ext = o.format.fileExtension
        let sameExt = input.pathExtension.lowercased() == ext
        let output = job.output(for: input, suffix: sameExt ? "-converted" : "", ext: ext)
        try AudioTranscoder.convert(input, to: output, settings: settings, progress: job.progress)
        return ToolProduct(file: output, detail: detail)
    }
}
