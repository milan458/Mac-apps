import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Compress PDF (hero). Light/Medium/Strong, or "fit under" a size limit.
public struct CompressPDFTool: FileTool {
    public struct Options: ToolOptions {
        public var level: PDFCompressionLevel = .medium
        /// Empty = no target. A preset id ("email", "10mb") or a size ("8MB").
        public var fitUnder: String = ""
        /// Only needed for password-protected PDFs.
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<CompressPDFTool.Options>] {
            var light = Options(); light.level = .light
            var medium = Options(); medium.level = .medium
            var strong = Options(); strong.level = .strong
            func fit(_ t: SizeTarget) -> ToolPreset<CompressPDFTool.Options> {
                var o = Options(); o.fitUnder = t.id
                return ToolPreset("Fit under \(t.name)", detail: t.detail, o)
            }
            return [
                ToolPreset("Light", detail: PDFCompressionLevel.light.detail, light),
                ToolPreset("Medium", detail: PDFCompressionLevel.medium.detail, medium),
                ToolPreset("Strong", detail: PDFCompressionLevel.strong.detail, strong),
            ] + SizeTargets.pdf.map(fit)
        }
    }

    public let descriptor = ToolDescriptor(
        id: "compress-pdf",
        name: "Compress PDF",
        summary: "Shrink PDFs, or fit them under an upload limit.",
        categories: [.pdf],
        accepts: [.pdf],
        outputMustBeSmaller: true,
        keywords: ["shrink", "reduce", "smaller", "size", "email", "upload", "fit under"],
        pickerRank: 10
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let opts = job.options
        let password = opts.password.isEmpty ? nil : opts.password
        let final = job.output(for: input, suffix: "-compressed", ext: "pdf")
        let fm = FileManager.default

        let goal = opts.fitUnder.trimmingCharacters(in: .whitespaces)
        guard !goal.isEmpty else {
            try await PDFCompressionEngine.compress(input, level: opts.level, password: password, to: final, progress: job.progress)
            return ToolProduct(file: final, detail: "\(opts.level.title) compression")
        }

        guard let target = SizeTargets.resolve(goal) else {
            throw ToolFailure("“\(goal)” isn't a size.", suggestion: "Use a size like 10MB, or a preset like email.")
        }
        let budget = target.budget
        let inputBytes = ByteSize.of(input)
        if inputBytes <= budget {
            throw ToolSkip("Already under \(target.label) (\(ByteSize.format(inputBytes))), so nothing was changed.")
        }

        // 1. Try the levels in order of quality; keep the first that fits.
        var smallest: (url: URL, bytes: Int64, label: String)?
        let levels = PDFCompressionLevel.allCases
        for (i, level) in levels.enumerated() {
            try Task.checkCancellation()
            let attempt = job.scratchFile(ext: "pdf")
            try await PDFCompressionEngine.compress(input, level: level, password: password, to: attempt) { f in
                job.progress((Double(i) + f) / Double(levels.count) * 0.5)
            }
            let bytes = ByteSize.of(attempt)
            if bytes <= budget {
                if let s = smallest { try? fm.removeItem(at: s.url) }
                try fm.moveItem(at: attempt, to: final)
                return ToolProduct(file: final, notes: ["Fits \(target.label) with \(level.title) compression."],
                                   detail: "\(level.title) compression")
            }
            if let s = smallest, s.bytes <= bytes {
                try? fm.removeItem(at: attempt)
            } else {
                if let s = smallest { try? fm.removeItem(at: s.url) }
                smallest = (attempt, bytes, "\(level.title) compression")
            }
        }

        // 2. Re-render every page as an image, searching resolution/quality to fit.
        var attemptsMade = 0.0
        let outcome = try await FitUnderSearch.run(limit: budget, range: 0...1, initialGuess: 0.6, maxAttempts: 6) { p in
            let attempt = job.scratchFile(ext: "pdf")
            let dpi = CGFloat(40 + p * 110)
            let quality = 0.25 + p * 0.5
            try await PDFCompressionEngine.rasterizeAll(input, password: password, dpi: dpi, quality: quality, to: attempt)
            attemptsMade += 1
            job.progress(0.5 + min(attemptsMade / 6, 1) * 0.5)
            return FitCandidate(url: attempt, parameter: p)
        }

        if outcome.fits {
            if let s = smallest { try? fm.removeItem(at: s.url) }
            try fm.moveItem(at: outcome.best.url, to: final)
            return ToolProduct(file: final,
                               notes: ["Fits \(target.label). To get there, pages were turned into images, so text is no longer selectable."],
                               detail: "Pages re-rendered as images")
        }

        // Nothing fit: keep whichever result is smallest, and say so.
        if let s = smallest, s.bytes <= outcome.best.bytes {
            try? fm.removeItem(at: outcome.best.url)
            try fm.moveItem(at: s.url, to: final)
            return ToolProduct(file: final,
                               notes: ["Couldn't get under \(target.label): the smallest result was \(ByteSize.format(s.bytes))."],
                               detail: s.label)
        }
        if let s = smallest { try? fm.removeItem(at: s.url) }
        try fm.moveItem(at: outcome.best.url, to: final)
        return ToolProduct(file: final,
                           notes: ["Couldn't get under \(target.label): the smallest result was \(ByteSize.format(outcome.best.bytes)). Pages were turned into images, so text is no longer selectable."],
                           detail: "Pages re-rendered as images")
    }

    /// Sizes for the side-by-side Light / Medium / Strong preview.
    public static func previewSizes(for url: URL, password: String? = nil) async throws -> [(level: PDFCompressionLevel, bytes: Int64)] {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("FileCaddy-preview-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        var results: [(level: PDFCompressionLevel, bytes: Int64)] = []
        for level in PDFCompressionLevel.allCases {
            try Task.checkCancellation()
            let out = dir.appendingPathComponent("\(level.rawValue).pdf")
            try await PDFCompressionEngine.compress(url, level: level, password: password, to: out)
            results.append((level: level, bytes: ByteSize.of(out)))
        }
        return results
    }
}
