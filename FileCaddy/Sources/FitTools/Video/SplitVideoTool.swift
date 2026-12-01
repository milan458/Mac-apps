import AVFoundation
import Foundation
import FitCore

/// Cut a long video into parts by length, by count, or under a size cap ("parts under 25 MB").
/// Every part is a passthrough export of a time range, so nothing is re-encoded.
public struct SplitVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Parts of `partLength` each (the last one is shorter).
            case duration
            /// `parts` equal parts.
            case count
            /// Parts under `maxPartSize` each.
            case size
        }

        public var mode: Mode = .duration
        /// Length of each part ("10:00", "90", "5m").
        public var partLength: String = "10:00"
        public var parts: Int = 3
        /// A size preset id ("discord", "email") or a size ("25MB").
        public var maxPartSize: String = "25mb"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func size(_ s: String) -> Options { var o = Options(); o.mode = .size; o.maxPartSize = s; return o }
            var halves = Options(); halves.mode = .count; halves.parts = 2
            return [
                ToolPreset("Every 10 minutes", detail: "Parts of 10:00", Options()),
                ToolPreset("Into 2 halves", detail: "Two equal parts", halves),
                ToolPreset("Parts under 25 MB", detail: "Email attachments", size("25mb")),
                ToolPreset("Parts under 20 MB", detail: "Discord uploads", size("discord")),
            ]
        }
    }

    /// More parts than this is almost certainly a typo ("every 1 second").
    static let maxParts = 500
    /// A remainder shorter than this joins the previous part instead of becoming its own file.
    static let minTail = 2.0

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "split-video",
        name: "Split Video",
        summary: "Cut a long video into parts by length, by count, or under a size like 25 MB, without re-encoding.",
        categories: [.video],
        accepts: [.video],
        keywords: ["split", "cut", "parts", "chunks", "segments", "pieces", "divide", "25 mb", "upload limit", "fit under"],
        pickerRank: 45,
        maxParallel: 2
    )

    /// Part boundaries (start, end) for equal-length parts; a tiny remainder joins the last part.
    static func ranges(duration: Double, partLength: Double) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        var start = 0.0
        while start < duration - 0.001 {
            var end = min(duration, start + partLength)
            if duration - end < minTail { end = duration }
            out.append((start, end))
            start = end
        }
        return out
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let source = try await MediaSource.load(input)
        _ = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let duration = source.duration
        let (fileType, ext): (AVFileType, String) = {
            switch input.pathExtension.lowercased() {
            case "mp4": return (.mp4, "mp4")
            case "m4v": return (.m4v, "m4v")
            default: return (.mov, "mov")
            }
        }()

        func export(_ index: Int, _ start: Double, _ end: Double, progress: @escaping ProgressSink) async throws -> URL {
            let url = job.output(for: input, suffix: "-part-\(index)", ext: ext)
            let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                    end: CMTime(seconds: end, preferredTimescale: 600))
            try await Exporter.export(source.asset, preset: AVAssetExportPresetPassthrough, to: url, fileType: fileType,
                                      timeRange: range, progress: progress)
            return url
        }

        var files: [ProducedFile] = []
        var notes: [String] = []

        switch o.mode {
        case .duration, .count:
            let length: Double
            if o.mode == .duration {
                let text = o.partLength.trimmingCharacters(in: .whitespaces)
                guard let l = TimeCode.parse(text), l > 0 else {
                    throw ToolFailure("“\(text)” isn't a length for each part.", suggestion: "Use minutes:seconds (10:00) or seconds (90).")
                }
                guard l >= 1 else { throw ToolFailure("Each part must be at least 1 second long.") }
                guard duration > l + Self.minTail else {
                    throw ToolSkip("Already shorter than \(TimeCode.format(l)) (\(TimeCode.format(duration))), so there's nothing to split.")
                }
                length = l
            } else {
                guard o.parts >= 2 else { throw ToolFailure("Split into at least 2 parts.") }
                guard o.parts <= Self.maxParts else { throw ToolFailure("Split into at most \(Self.maxParts) parts.") }
                length = duration / Double(o.parts)
                guard length >= 1 else {
                    throw ToolFailure("\(o.parts) parts would be shorter than a second each (the video is \(TimeCode.format(duration))).")
                }
            }
            // Equal parts by count must not lose a sliver to rounding: compute exact boundaries.
            let ranges: [(Double, Double)]
            if o.mode == .count {
                let n = Double(o.parts)
                ranges = (0..<o.parts).map { i -> (Double, Double) in
                    let k = Double(i)
                    return (duration * k / n, duration * (k + 1) / n)
                }
            } else {
                ranges = Self.ranges(duration: duration, partLength: length)
            }
            guard ranges.count <= Self.maxParts else {
                throw ToolFailure("That would make \(ranges.count) parts.", suggestion: "Choose a longer length for each part.")
            }
            for (i, r) in ranges.enumerated() {
                try Task.checkCancellation()
                let n = Double(ranges.count)
                let url = try await export(i + 1, r.0, r.1) { f in job.progress((Double(i) + f) / n) }
                files.append(ProducedFile(url: url))
            }
            notes.append("\(ranges.count) parts of about \(TimeCode.format(length)) each")

        case .size:
            let text = o.maxPartSize.trimmingCharacters(in: .whitespaces)
            guard let target = SizeTargets.resolve(text) else {
                throw ToolFailure("“\(text)” isn't a size.", suggestion: "Use a size like 25MB, or a preset like discord or email.")
            }
            let inputBytes = ByteSize.of(input)
            if inputBytes <= target.bytes {
                throw ToolSkip("Already under \(target.label) (\(ByteSize.format(inputBytes))), so there's nothing to split.")
            }
            let budget = Double(target.budget)
            // Estimate from the overall bitrate, then verify each part and shorten it if it came out too big.
            var bytesPerSecond = Double(inputBytes) / duration
            var start = 0.0
            var index = 1
            var over: [Int] = []
            while start < duration - 0.001 {
                try Task.checkCancellation()
                guard index <= Self.maxParts else {
                    throw ToolFailure("That would make more than \(Self.maxParts) parts.", suggestion: "Choose a bigger size for each part.")
                }
                var length = budget * 0.95 / bytesPerSecond
                guard length >= 1 else {
                    throw ToolFailure("\(target.label) is too small for this video: a second of it is about \(ByteSize.format(Int64(bytesPerSecond))).",
                                      suggestion: "Compress it first, or choose a bigger size.")
                }
                var made: URL?
                var bytes: Int64 = 0
                var end = start
                for attempt in 0..<4 {
                    end = min(duration, start + length)
                    if attempt == 0 && end < duration && duration - end < Self.minTail {
                        // Leave no sliver at the end, as long as the part still fits (checked below).
                        end = duration
                    }
                    let p0 = start / duration, p1 = max(p0, end / duration)
                    let candidate = try await export(index, start, end) { f in job.progress(min(0.99, p0 + (p1 - p0) * f)) }
                    bytes = ByteSize.of(candidate)
                    if Double(bytes) <= budget || end - start <= 1 || attempt == 3 {
                        made = candidate
                        break
                    }
                    // Too big (a busier section, or keyframe overhead): shorten in proportion and retry.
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
                notes = ["\(files.count) parts, but part\(over.count == 1 ? "" : "s") \(which) came out over \(target.label). Compress the video first for a better fit."]
            }
        }
        job.progress(1)
        return ToolProduct(files: files, notes: notes, detail: "Lossless (no re-encode)")
    }
}
