import AVFoundation
import Foundation
import FitCore

/// The hero tool: make a video smaller, or fit it under a destination's upload limit.
public struct CompressVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Quality: String, Codable, Sendable, CaseIterable {
            case light, balanced, strong
        }

        public var quality: Quality = .balanced
        /// A size target: preset id ("discord", "email", "whatsapp") or a size ("10MB", "300KB").
        /// When set, quality is chosen automatically to fit.
        public var fitUnder: String?
        public var codec: VideoCodec = .h264
        public var container: VideoContainer = .mp4
        /// Cap the short side (1080 = 1080p). nil keeps the resolution.
        public var maxShortSide: Int?
        public var maxFrameRate: Double?
        public var removeAudio: Bool = false
        /// Off by default: people complain when location and dates disappear.
        public var stripMetadata: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func target(_ id: String) -> Options { var o = Options(); o.fitUnder = id; return o }
            var light = Options(); light.quality = .light
            var strong = Options(); strong.quality = .strong; strong.codec = .hevc
            var screen = Options()
            screen.quality = .balanced
            screen.codec = .hevc
            screen.maxShortSide = 1080
            screen.maxFrameRate = 30
            return [
                ToolPreset("Discord 20 MB", detail: "Free Discord upload limit", target("discord")),
                ToolPreset("Discord 50 MB", detail: "Nitro Basic upload limit", target("discord-nitro-basic")),
                ToolPreset("Email 25 MB", detail: "Gmail and Outlook attachments", target("email")),
                ToolPreset("WhatsApp", detail: "16 MB video limit", target("whatsapp")),
                ToolPreset("iMessage", detail: "100 MB", target("imessage")),
                ToolPreset("Light", detail: "Barely visible change", light),
                ToolPreset("Balanced", detail: "Good quality, much smaller", Options()),
                ToolPreset("Strong", detail: "Smallest, HEVC", strong),
                ToolPreset("Screen recording", detail: "≤1080p, ≤30 fps, HEVC", screen),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "compress-video",
        name: "Compress Video",
        summary: "Shrink videos, or fit them under Discord, email or WhatsApp limits.",
        categories: [.video],
        accepts: [.video],
        outputMustBeSmaller: true,
        keywords: ["shrink", "reduce", "smaller", "discord", "size", "mp4", "fit under", "screen recording"],
        pickerRank: 10,
        maxParallel: 2
    )

    /// Bits per pixel per frame for each quality, for H.264; HEVC needs ~30% less.
    static func bitsPerPixel(_ q: Options.Quality, codec: VideoCodec) -> Double {
        let base: Double
        switch q {
        case .light: base = 0.10
        case .balanced: base = 0.07
        case .strong: base = 0.045
        }
        return codec == .hevc ? base * 0.7 : base
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        try await compress(job, suffix: "-compressed",
                           bitsPerPixel: Self.bitsPerPixel(job.options.quality, codec: job.options.codec),
                           toolName: descriptor.name)
    }

    /// The engine behind Compress Video and its tuned wrappers (Screen Recording to MP4): quality mode
    /// spends `bitsPerPixel`, fit-under mode searches for the bitrate that fits.
    func compress(_ job: ToolJob<Options>, suffix: String, bitsPerPixel: Double, toolName: String) async throws -> ToolProduct {
        let o = job.options
        let source = try await MediaSource.load(job.input)
        let video = try source.requireVideo(toolName)
        try source.requireDuration()

        let fps = min(video.frameRate, o.maxFrameRate ?? video.frameRate)
        var size = VideoMath.scaled(video.displaySize, maxShortSide: o.maxShortSide)
        var audioBitrate: Int? = (o.removeAudio || source.audioTracks.isEmpty) ? nil : 128_000
        let metadata = o.stripMetadata ? [] : source.metadata
        let output = job.output(for: job.input, suffix: suffix, ext: o.container.fileExtension)
        var notes: [String] = []

        guard let targetText = o.fitUnder, !targetText.trimmingCharacters(in: .whitespaces).isEmpty else {
            // Quality mode: bitrate from a bits-per-pixel model, kept below the source's own bitrate.
            var bitrate = VideoMath.bitrate(bitsPerPixel: bitsPerPixel, size: size, fps: fps)
            if video.dataRate > 0 { bitrate = min(bitrate, video.dataRate * 0.85) }
            let settings = VideoEncodeSettings(codec: o.codec, container: o.container, videoBitrate: bitrate, outputSize: size,
                                               frameRate: fps, audioBitrate: audioBitrate, metadata: metadata)
            let kept = try await VideoTranscoder.transcode(source, to: output, settings: settings, progress: job.progress)
            if !kept { notes.append("Metadata couldn't be kept in this format.") }
            return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(o.codec))
        }

        guard let target = SizeTargets.resolve(targetText) else {
            throw ToolFailure("“\(targetText)” isn't a size.", suggestion: "Use a size like 10MB, or a preset like discord or email.")
        }
        let budget = target.budget
        let inputBytes = ByteSize.of(job.input)
        if inputBytes <= target.bytes {
            throw ToolSkip("Already under \(target.label) (\(ByteSize.format(inputBytes))), so nothing needed doing.")
        }

        // Spend the budget: audio first (smaller for tight targets), the rest on video.
        let duration = source.duration
        let totalRate = Double(budget) * 8 / duration
        if audioBitrate != nil {
            if totalRate < 600_000 { audioBitrate = 64_000 } else if totalRate < 1_500_000 { audioBitrate = 96_000 }
        }
        let videoBits = Double(budget) * 8 * 0.97 - Double(audioBitrate ?? 0) * duration
        guard videoBits > 0 else {
            throw ToolFailure("\(target.label) is too small for a video this long (\(TimeCode.format(duration))).",
                              suggestion: "Trim it first, or turn on Remove audio.")
        }
        var videoRate = videoBits / duration
        if video.dataRate > 0 { videoRate = min(videoRate, video.dataRate * 0.9) }

        // Too few bits per pixel looks blocky: step the resolution down until it's reasonable.
        var frameRate = fps
        let minBpp = o.codec == .hevc ? 0.025 : 0.035
        if VideoMath.bitsPerPixel(videoRate, size: size, fps: frameRate) < minBpp && frameRate > 30 { frameRate = 30 }
        for short in VideoMath.shortSides {
            guard VideoMath.bitsPerPixel(videoRate, size: size, fps: frameRate) < minBpp else { break }
            if Double(short) < Double(min(size.width, size.height)) {
                size = VideoMath.scaled(video.displaySize, maxShortSide: short)
            }
        }
        let original = VideoMath.scaled(video.displaySize, maxShortSide: o.maxShortSide)
        var lower = max(20_000, videoRate * 0.25)
        let upper = max(lower + 1, video.dataRate > 0 ? min(videoRate * 1.6, video.dataRate * 0.95) : videoRate * 1.6)
        let maxAttempts = 4
        let passes = PassProgress(passes: maxAttempts, sink: job.progress)
        var metadataLost = false
        var strictRate = false
        func search() async throws -> FitOutcome {
            // A retry starts from the lowest rate: one encode then tells whether this size can fit at all.
            let guess = strictRate ? lower : min(max(videoRate, lower), upper)
            return try await FitUnderSearch.run(
                limit: budget, range: lower...upper, initialGuess: guess,
                maxAttempts: maxAttempts, closeEnough: 0.85
            ) { bitrate in
                let attempt = job.scratchFile(ext: o.container.fileExtension)
                var settings = VideoEncodeSettings(codec: o.codec, container: o.container, videoBitrate: bitrate, outputSize: size,
                                                   frameRate: frameRate, audioBitrate: audioBitrate, metadata: metadata)
                settings.strictRate = strictRate
                let kept = try await VideoTranscoder.transcode(source, to: attempt, settings: settings, progress: passes.sinkForCurrentPass)
                if !kept { metadataLost = true }
                passes.nextPass()
                return FitCandidate(url: attempt, parameter: bitrate)
            }
        }
        var outcome = try await search()
        // Grainy video can stay too big however low the bitrate is set: the encoder has a floor for each
        // picture size. Then only a smaller picture fits.
        while !outcome.fits {
            let short = Double(min(size.width, size.height))
            // File size follows the number of pixels, so skip sizes that are clearly still too big.
            let aim = short * (Double(budget) / Double(max(outcome.best.bytes, 1))).squareRoot() * 1.25
            let smaller = VideoMath.shortSides.filter { Double($0) < short }
            if let next = smaller.first(where: { Double($0) <= aim }) ?? smaller.last {
                size = VideoMath.scaled(video.displaySize, maxShortSide: next)
            } else if frameRate > 15 {
                frameRate = 15
            } else {
                break
            }
            strictRate = true
            // The encoder spends more than asked on grainy video, so ask for much less.
            lower = 20_000
            let retry: FitOutcome
            do {
                retry = try await search()
            } catch {
                try? FileManager.default.removeItem(at: outcome.best.url)
                throw error
            }
            try? FileManager.default.removeItem(at: outcome.best.url)
            outcome = retry
        }
        if size != original { notes.append("Scaled to \(Int(size.width))×\(Int(size.height)) to fit \(target.label).") }
        if frameRate < 24, frameRate < fps { notes.append("Lowered to \(Int(frameRate)) frames a second to fit.") }

        try FileManager.default.moveItem(at: outcome.best.url, to: output)
        if !outcome.fits {
            notes.append("Couldn't get under \(target.label): the smallest result was \(ByteSize.format(outcome.best.bytes)). Try trimming it or removing the audio.")
        }
        if metadataLost { notes.append("Metadata couldn't be kept in this format.") }
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(o.codec))
    }
}
