import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Cut a long recording into parts by length, by count, under a size, or at its pauses. WAV, AIFF,
/// CAF and FLAC are cut sample-exact; M4A and AAC are copied without re-encoding where possible.
public struct SplitAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Parts of `partLength` each (the last one is shorter).
            case duration
            /// `parts` equal parts.
            case count
            /// Parts under `maxPartSize` each.
            case size
            /// At pauses of at least `minSilence` seconds.
            case silence
        }

        public var mode: Mode = .duration
        /// Length of each part ("10:00", "90", "5m").
        public var partLength: String = "10:00"
        public var parts: Int = 3
        /// A size preset id ("email") or a size ("25MB").
        public var maxPartSize: String = "25mb"
        /// Quieter than this (dBFS) counts as a pause.
        public var threshold: Double = -40
        /// Pauses at least this long (seconds) are split at.
        public var minSilence: Double = 2
        /// No part shorter than this (seconds) when splitting at pauses.
        public var minPartLength: Double = 10

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var halves = Options(); halves.mode = .count; halves.parts = 2
            var pauses = Options(); pauses.mode = .silence
            var size = Options(); size.mode = .size
            return [
                ToolPreset("Every 10 minutes", detail: "Parts of 10:00", Options()),
                ToolPreset("Into 2 halves", detail: "Two equal parts", halves),
                ToolPreset("At pauses", detail: "Splits where it goes quiet for 2 seconds", pauses),
                ToolPreset("Parts under 25 MB", detail: "Email attachments", size),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "split-audio",
        name: "Split Audio",
        summary: "Cut a long recording into parts by length, by size or at its pauses.",
        categories: [.audio],
        accepts: [.audio],
        keywords: ["split", "cut", "parts", "chunks", "segments", "pieces", "divide", "tracks", "silence", "pauses",
                   "25 mb", "upload limit", "long recording"],
        pickerRank: 45,
        maxParallel: 2
    )

    /// Rate pauses are looked for at.
    static let analysisRate = 16_000.0

    enum Format {
        /// Sample-exact copy in the same format.
        case lossless
        /// Copied without re-encoding into M4A, falling back to AAC.
        case passthrough
        /// Re-encoded to AAC in M4A (formats macOS can't write).
        case aac
    }

    static func format(for ext: String) -> Format {
        switch ext {
        case "wav", "aif", "aiff", "aifc", "caf", "flac": return .lossless
        case "m4a", "m4b", "aac", "mp4": return .passthrough
        default: return .aac
        }
    }

    final class Notes {
        var reencoded = false
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        let ext = input.pathExtension.lowercased()
        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(name)” has no sound to split.") }
        try source.requireDuration()
        let duration = source.duration
        let format = Self.format(for: ext)
        let outExt = format == .lossless ? ext : "m4a"
        let flags = Notes()

        func export(_ index: Int, _ start: Double, _ end: Double, progress: @escaping ProgressSink) async throws -> URL {
            let url = job.output(for: input, suffix: "-part-\(index)", ext: outExt)
            let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 44_100),
                                    end: CMTime(seconds: end, preferredTimescale: 44_100))
            switch format {
            case .lossless:
                try AudioTranscoder.copySection(input, to: url, start: start, end: end, progress: progress)
            case .passthrough:
                do {
                    try await Exporter.export(source.asset, preset: AVAssetExportPresetPassthrough, to: url, fileType: .m4a,
                                              timeRange: range, progress: progress)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    flags.reencoded = true
                    try await Exporter.export(source.asset, preset: AVAssetExportPresetAppleM4A, to: url, fileType: .m4a,
                                              timeRange: range, progress: progress)
                }
            case .aac:
                try await Exporter.export(source.asset, preset: AVAssetExportPresetAppleM4A, to: url, fileType: .m4a,
                                          timeRange: range, progress: progress)
            }
            return url
        }

        var files: [ProducedFile] = []
        var notes: [String] = []

        func exportAll(_ spans: [AudioSpan], from start: Double = 0) async throws -> [ProducedFile] {
            guard spans.count <= SplitPlan.maxParts else {
                throw ToolFailure("That would make \(spans.count) parts.", suggestion: "Choose longer parts.")
            }
            let n = Double(spans.count)
            var made: [ProducedFile] = []
            for (i, span) in spans.enumerated() {
                try Task.checkCancellation()
                let url = try await export(i + 1, span.start, span.end) { f in
                    let done: Double = (Double(i) + f) / n
                    job.progress(start + (1 - start) * done)
                }
                made.append(ProducedFile(url: url))
            }
            return made
        }

        switch o.mode {
        case .duration:
            let text = o.partLength.trimmingCharacters(in: .whitespaces)
            guard let length = TimeCode.parse(text), length > 0 else {
                throw ToolFailure("“\(text)” isn't a length for each part.", suggestion: "Use minutes:seconds (10:00) or seconds (90).")
            }
            guard length >= 1 else { throw ToolFailure("Each part must be at least 1 second long.") }
            guard duration > length + SplitPlan.minTail else {
                throw ToolSkip("Already shorter than \(TimeCode.format(length)) (\(TimeCode.format(duration))), so there's nothing to split.")
            }
            guard duration / length <= Double(SplitPlan.maxParts) else {
                throw ToolFailure("That would make more than \(SplitPlan.maxParts) parts.", suggestion: "Choose a longer length for each part.")
            }
            let spans = SplitPlan.byLength(duration: duration, partLength: length)
            files = try await exportAll(spans)
            notes.append("\(spans.count) parts of about \(TimeCode.format(length)) each")

        case .count:
            guard o.parts >= 2 else { throw ToolFailure("Split into at least 2 parts.") }
            guard o.parts <= SplitPlan.maxParts else { throw ToolFailure("Split into at most \(SplitPlan.maxParts) parts.") }
            guard duration / Double(o.parts) >= 1 else {
                throw ToolFailure("\(o.parts) parts would be shorter than a second each (the recording is \(TimeCode.format(duration))).")
            }
            let spans = SplitPlan.equal(duration: duration, parts: o.parts)
            files = try await exportAll(spans)
            notes.append("\(spans.count) parts of \(TimeCode.format(duration / Double(o.parts))) each")

        case .silence:
            guard o.threshold.isFinite, (-80 ... -10).contains(o.threshold) else {
                throw ToolFailure("The threshold has to be between −80 and −10 dB.", suggestion: "−40 dB suits most recordings.")
            }
            guard o.minSilence.isFinite, (0.1...60).contains(o.minSilence) else {
                throw ToolFailure("The shortest pause to split at has to be between 0.1 and 60 seconds.")
            }
            let minPart = o.minPartLength.isFinite ? max(1, o.minPartLength) : 10
            job.status("Finding pauses…")
            var detector = SilenceDetector(sampleRate: Self.analysisRate, threshold: o.threshold, minimumLength: o.minSilence)
            try PCMDecoder.read(source, sampleRate: Self.analysisRate, channels: min(2, max(1, source.audioChannels)),
                                progress: { job.progress($0 * 0.3) }) {
                detector.process($0)
            }
            let silences = detector.finish()
            let cuts = SilencePlan.cuts(duration: duration, silences: silences, minimumPart: minPart)
            guard !cuts.isEmpty else {
                // Pauses were found, but every split would leave a part under Shortest part.
                if !SilencePlan.cuts(duration: duration, silences: silences, minimumPart: 0.01).isEmpty {
                    throw ToolSkip("Splitting at its pauses would leave a part shorter than \(RemoveSilencesTool.seconds(minPart)), "
                        + "the Shortest part setting. Lower Shortest part to split this \(TimeCode.format(duration)) recording.")
                }
                let higher = o.threshold < -35 ? " If the background is noisy, try a higher threshold such as −35 dB."
                    : o.threshold < -25 ? " If the background is noisy, try a higher threshold such as −25 dB." : ""
                throw ToolSkip("No pauses of \(RemoveSilencesTool.seconds(o.minSilence)) or more quieter than "
                    + "\(Decibels.format(o.threshold, decimals: 0)) dB to split at." + higher)
            }
            job.status("Saving parts…")
            let spans = SplitPlan.between(cuts: cuts, duration: duration)
            files = try await exportAll(spans, from: 0.3)
            notes.append("\(spans.count) parts, split at pauses")

        case .size:
            let text = o.maxPartSize.trimmingCharacters(in: .whitespaces)
            guard let target = SizeTargets.resolve(text) else {
                throw ToolFailure("“\(text)” isn't a size.", suggestion: "Use a size like 25MB, or a preset like email.")
            }
            let inputBytes = ByteSize.of(input)
            if inputBytes <= target.bytes {
                throw ToolSkip("Already under \(target.label) (\(ByteSize.format(inputBytes))), so there's nothing to split.")
            }
            let budget = Double(target.budget)
            // Estimate from the overall bitrate, then check each part and shorten it if it came out too big.
            var bytesPerSecond = Double(inputBytes) / duration
            var start = 0.0
            var index = 1
            var over: [Int] = []
            while start < duration - 0.001 {
                try Task.checkCancellation()
                guard index <= SplitPlan.maxParts else {
                    throw ToolFailure("That would make more than \(SplitPlan.maxParts) parts.", suggestion: "Choose a bigger size for each part.")
                }
                var length = budget * 0.95 / bytesPerSecond
                guard length >= 1 else {
                    throw ToolFailure("\(target.label) is too small for this recording: a second of it is about \(ByteSize.format(Int64(bytesPerSecond))).",
                                      suggestion: "Compress it first, or choose a bigger size.")
                }
                var made: URL?
                var bytes: Int64 = 0
                var end = start
                for attempt in 0..<4 {
                    end = min(duration, start + length)
                    if attempt == 0 && end < duration && duration - end < SplitPlan.minTail { end = duration }
                    let p0 = start / duration, p1 = max(p0, end / duration)
                    let candidate = try await export(index, start, end) { f in job.progress(min(0.99, p0 + (p1 - p0) * f)) }
                    bytes = ByteSize.of(candidate)
                    if Double(bytes) <= budget || end - start <= 1 || attempt == 3 {
                        made = candidate
                        break
                    }
                    try? FileManager.default.removeItem(at: candidate)
                    length = max(1, (end - start) * budget / Double(bytes) * 0.95)
                }
                guard let url = made else { throw ToolFailure("Couldn't make part \(index).") }
                if Double(bytes) > Double(target.bytes) { over.append(index) }
                files.append(ProducedFile(url: url))
                if end - start > 0.5 { bytesPerSecond = max(bytesPerSecond * 0.5, Double(bytes) / (end - start)) }
                start = end
                index += 1
            }
            notes.append("\(files.count) parts under \(target.label)")
            if !over.isEmpty {
                let which = over.map(String.init).joined(separator: ", ")
                notes = ["\(files.count) parts, but part\(over.count == 1 ? "" : "s") \(which) came out over \(target.label). Compress the recording first for a better fit."]
            }
        }

        job.progress(1)
        let detail: String
        switch format {
        case .lossless: detail = "Lossless (sample-exact)"
        case .passthrough: detail = flags.reencoded ? "AAC" : "Lossless (no re-encode)"
        case .aac:
            detail = "AAC"
            notes.append("Saved as M4A: macOS can't write \(ext.uppercased()) files.")
        }
        if format == .passthrough && flags.reencoded {
            notes.append("Re-encoded as AAC (the original couldn't be copied as-is).")
        }
        return ToolProduct(files: files, notes: notes, detail: detail)
    }
}
