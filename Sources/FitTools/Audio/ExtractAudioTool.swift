import AVFoundation
import Foundation
import FitCore

/// Pull the soundtrack out of a video.
public struct ExtractAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Format: String, Codable, Sendable, CaseIterable {
            case m4a, wav, aiff, mp3
        }

        /// M4A copies the original AAC audio untouched when it can.
        public var format: Format = .m4a

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var wav = Options(); wav.format = .wav
            var aiff = Options(); aiff.format = .aiff
            return [
                ToolPreset("M4A", detail: "Original quality when possible", Options()),
                ToolPreset("WAV", detail: "Uncompressed, for editing", wav),
                ToolPreset("AIFF", detail: "Uncompressed, Apple apps", aiff),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "extract-audio",
        name: "Extract Audio",
        summary: "Save the soundtrack of a video as M4A, WAV or AIFF.",
        categories: [.audio],
        accepts: [.video],
        keywords: ["audio from video", "soundtrack", "rip audio", "m4a", "wav", "video to audio"],
        pickerRank: 60
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        guard !source.audioTracks.isEmpty else {
            throw ToolFailure("“\(job.input.lastPathComponent)” has no audio track.")
        }
        try source.requireDuration()

        switch o.format {
        case .mp3:
            throw ToolFailure("MP3 export needs the bundled LAME encoder, which is coming in the next build.",
                              suggestion: "Choose M4A for now: it's smaller and plays everywhere MP3 does.")
        case .wav, .aiff:
            let output = job.output(for: job.input, suffix: "", ext: o.format == .wav ? "wav" : "aiff")
            try await PCMExtractor.extract(source, to: output, fileType: o.format == .wav ? .wav : .aiff, progress: job.progress)
            return ToolProduct(file: output, detail: "Uncompressed 16-bit PCM")
        case .m4a:
            let output = job.output(for: job.input, suffix: "", ext: "m4a")
            let composition = try Exporter.audioOnlyComposition(source)
            if source.audioCodec == kAudioFormatMPEG4AAC {
                do {
                    try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: .m4a,
                                              progress: job.progress)
                    return ToolProduct(file: output, detail: "Original AAC audio (no re-encode)")
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Fall through to re-encoding.
                }
            }
            try await Exporter.export(composition, preset: AVAssetExportPresetAppleM4A, to: output, fileType: .m4a,
                                      progress: job.progress)
            return ToolProduct(file: output, detail: "AAC")
        }
    }
}
