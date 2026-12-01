import CoreGraphics
import Foundation
import FitCore

/// Compress Images: smaller files, same format, metadata stripped by default.
/// Optional "fit under" target searches quality first, then scale.
public struct CompressImagesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Level: String, Codable, Sendable, CaseIterable {
            case light, balanced, strong

            public var quality: Double {
                switch self {
                case .light: return 0.85
                case .balanced: return 0.72
                case .strong: return 0.55
                }
            }
        }

        public var level: Level = .balanced
        /// "" = off; otherwise a size ("2MB", "500KB") or a target id ("discord").
        public var fitUnder: String = ""
        public var metadata: MetadataPolicy = .stripAll
        /// 0 = keep the pixel size; otherwise shrink so the long edge is at most this.
        public var maxLongEdge: Int = 0

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var light = Options(); light.level = .light
            var balanced = Options(); balanced.level = .balanced
            var strong = Options(); strong.level = .strong
            var web = Options(); web.level = .balanced; web.maxLongEdge = 2048
            var mb2 = Options(); mb2.fitUnder = "2MB"
            var kb500 = Options(); kb500.fitUnder = "500KB"
            return [
                ToolPreset("Light", detail: "Barely visible change", light),
                ToolPreset("Balanced", detail: "Good default", balanced),
                ToolPreset("Strong", detail: "Smallest files", strong),
                ToolPreset("Web", detail: "Max 2048 px, balanced", web),
                ToolPreset("Fit under 2 MB", mb2),
                ToolPreset("Fit under 500 KB", kb500),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "compress-images", name: "Compress Images",
                       summary: "Make photos and images smaller without visible loss.",
                       categories: [.images], accepts: [.image], isFree: true, outputMustBeSmaller: true,
                       keywords: ["shrink", "optimise", "optimize", "reduce", "jpg", "png", "heic", "size"],
                       pickerRank: 10)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let o = job.options
        if ImageFormat.of(input) == .gif {
            throw ToolSkip("GIFs aren't compressed yet: re-encoding would drop the animation.")
        }

        var target: SizeTarget?
        if !o.fitUnder.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let t = SizeTargets.resolve(o.fitUnder) else {
                throw ToolFailure("“\(o.fitUnder)” isn't a size.", suggestion: "Use something like 2MB or 500KB.")
            }
            target = t
            if ByteSize.of(input) <= t.bytes {
                throw ToolSkip("Already under \(ByteSize.format(t.bytes)), so nothing needed doing.")
            }
        }

        let loaded = try ImageIOSupport.load(input, maxPixelSize: o.maxLongEdge > 0 ? o.maxLongEdge : nil)
        job.progress(0.1)
        let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
        let metadata = ImageIOSupport.metadata(from: loaded.properties, policy: o.metadata)
        let final = job.output(for: input, suffix: "-compressed", ext: ImageToolSupport.fileExtension(for: format, input: input))

        guard let fitTarget = target else {
            try ImageToolSupport.encode(loaded.image, quality: o.level.quality, format: format, metadata: metadata, to: final)
            let detail = format.isLossy ? "\(format.title) · quality \(ImageToolSupport.percent(o.level.quality))" : "\(format.title) · lossless"
            return ToolProduct(file: final, detail: detail)
        }

        // Fit under: quality first (lossy formats), then scale.
        let limit = fitTarget.budget
        var notes: [String] = []
        var outcome: FitOutcome?
        var usedQuality = o.level.quality

        if format.isLossy {
            let byQuality = try await FitUnderSearch.run(limit: limit, range: 0.3...0.95, initialGuess: o.level.quality, maxAttempts: 6) { q in
                try Task.checkCancellation()
                let url = job.scratchFile(ext: format.fileExtension)
                try ImageToolSupport.encode(loaded.image, quality: q, format: format, metadata: metadata, to: url)
                return FitCandidate(url: url, parameter: q)
            }
            job.progress(0.6)
            if byQuality.fits {
                outcome = byQuality
                usedQuality = byQuality.best.parameter
            } else {
                // Estimate the scale from the smallest attempt, then search scale at a modest quality.
                let guess = min(1, sqrt(Double(limit) / Double(max(byQuality.best.bytes, 1))))
                try? FileManager.default.removeItem(at: byQuality.best.url)
                usedQuality = 0.6
                outcome = try await scaleSearch(job, image: loaded.image, format: format, quality: 0.6, metadata: metadata, limit: limit, guess: guess)
                notes.append("Resized to fit the size limit.")
            }
        } else {
            let fullURL = job.scratchFile(ext: format.fileExtension)
            try ImageToolSupport.encode(loaded.image, quality: nil, format: format, metadata: metadata, to: fullURL)
            let fullBytes = ByteSize.of(fullURL)
            if fullBytes <= limit {
                let saved = try ImageToolSupport.finalize(fullURL, as: final)
                return ToolProduct(file: saved, detail: "\(format.title) · lossless")
            } else {
                try? FileManager.default.removeItem(at: fullURL)
                let guess = min(1, sqrt(Double(limit) / Double(max(fullBytes, 1))))
                outcome = try await scaleSearch(job, image: loaded.image, format: format, quality: nil, metadata: metadata, limit: limit, guess: guess)
                notes.append("\(format.title) is lossless, so the image was resized to fit.")
            }
        }

        guard let result = outcome else { throw ToolFailure("Couldn't compress this image.") }
        if !result.fits {
            notes.append("Couldn't get under \(ByteSize.format(fitTarget.bytes)); the smallest result was \(ByteSize.format(result.best.bytes)).")
        }
        let saved = try ImageToolSupport.finalize(result.best.url, as: final)
        var detail = format.isLossy ? "\(format.title) · quality \(ImageToolSupport.percent(usedQuality))" : "\(format.title) · lossless"
        if let size = ImageIOSupport.pixelSize(saved), size.width != loaded.width {
            detail += " · \(size.width)×\(size.height)"
        }
        return ToolProduct(file: saved, notes: notes, detail: detail)
    }

    private func scaleSearch(_ job: ToolJob<Options>, image: CGImage, format: ImageFormat, quality: Double?,
                             metadata: [CFString: Any], limit: Int64, guess: Double) async throws -> FitOutcome {
        try await FitUnderSearch.run(limit: limit, range: 0.05...1.0, initialGuess: max(0.05, guess * 0.95), maxAttempts: 6) { s in
            try Task.checkCancellation()
            let url = job.scratchFile(ext: format.fileExtension)
            try ImageToolSupport.encode(image, scale: s, quality: quality, format: format, metadata: metadata, to: url)
            return FitCandidate(url: url, parameter: s)
        }
    }
}
