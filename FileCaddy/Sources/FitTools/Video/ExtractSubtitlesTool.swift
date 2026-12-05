import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Save the subtitle and closed caption tracks inside MP4, M4V and MOV files as .srt (or .vtt)
/// files, one per track, named with the track's language so players pick them up.
/// Reads 3GPP timed text (iTunes, HandBrake, phone recordings), QuickTime text, WebVTT in MP4 and
/// CEA-608 closed captions.
public struct ExtractSubtitlesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Format: String, Codable, Sendable, CaseIterable {
            case srt, vtt
        }

        public var format: Format = .srt
        /// Also save closed captions (CC tracks), not just subtitles.
        public var includeCaptions: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var vtt = Options(); vtt.format = .vtt
            var subsOnly = Options(); subsOnly.includeCaptions = false
            return [
                ToolPreset("SRT", detail: "Plays in most players and editors", Options()),
                ToolPreset("WebVTT", detail: "For web video", vtt),
                ToolPreset("Subtitles only", detail: "Leave out closed captions", subsOnly),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "extract-subtitles",
        name: "Extract Subtitles",
        summary: "Save the subtitle and caption tracks inside MP4 and MOV files as SRT files.",
        categories: [.video],
        accepts: [.video],
        keywords: ["subtitles", "srt", "captions", "closed captions", "cc", "embedded subtitles", "rip subtitles", "tx3g"],
        pickerRank: 66,
        maxParallel: 2
    )

    struct Sample {
        var start: Double
        var duration: Double
        var bytes: [UInt8]
        var subtype: FourCharCode
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        if MediaSource.ffmpegOnlyExtensions.contains(ext) {
            throw ToolFailure("Subtitles inside \(ext.uppercased()) files need the ffmpeg engine, which isn't in this build yet.",
                              suggestion: "MP4, M4V and MOV files work now.")
        }
        let asset = AVURLAsset(url: input)
        var tracks: [AVAssetTrack] = []
        let duration: Double
        do {
            for type in [AVMediaType.subtitle, .text] {
                tracks += try await asset.loadTracks(withMediaType: type)
            }
            if o.includeCaptions {
                tracks += try await asset.loadTracks(withMediaType: .closedCaption)
            }
            duration = try await asset.load(.duration).seconds
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ToolFailure.unreadable(input)
        }
        guard !tracks.isEmpty else {
            throw ToolSkip("“\(input.lastPathComponent)” has no subtitle tracks. Subtitles drawn into the picture can't be pulled out; Transcribe can make new ones from the speech.")
        }

        var files: [ProducedFile] = []
        var notes: [String] = []
        var names: Set<String> = []
        var languages: [String] = []
        let base = input.deletingPathExtension().lastPathComponent
        for (n, track) in tracks.enumerated() {
            try Task.checkCancellation()
            let label = tracks.count > 1 ? "Track \(n + 1)" : "The subtitle track"
            let samples = try Self.samples(of: track, in: asset, name: input.lastPathComponent)
            job.progress(Double(n + 1) / Double(tracks.count) * 0.95)
            let cues: [SubtitleCue]
            switch Self.cues(from: samples, end: duration) {
            case .cues(let found): cues = found
            case .unsupported(let code):
                notes.append("\(label) is in a caption format FileCaddy can't read yet (\(code)).")
                continue
            }
            guard !cues.isEmpty else {
                notes.append("\(label) has no text in it.")
                continue
            }

            let (languageCode, extendedTag, characteristics) = try await track.load(.languageCode, .extendedLanguageTag, .mediaCharacteristics)
            let language = Self.language(code: languageCode, tag: extendedTag)
            var tag = language ?? (tracks.count > 1 ? "track\(n + 1)" : "subtitles")
            if characteristics.contains(.containsOnlyForcedSubtitles) { tag += ".forced" }
            if track.mediaType == .closedCaption { tag += ".cc" }
            var name = "\(base).\(tag).\(o.format.rawValue)"
            var copy = 2
            while names.contains(name) {
                name = "\(base).\(tag)-\(copy).\(o.format.rawValue)"
                copy += 1
            }
            names.insert(name)

            let text: String
            switch o.format {
            case .srt: text = Subtitles.srt(cues.map { SubtitleCue(start: $0.start, end: $0.end, text: SubtitleText.forSRT($0.text)) })
            case .vtt: text = Subtitles.vtt(cues.map { SubtitleCue(start: $0.start, end: $0.end, text: SubtitleText.forVTT($0.text)) })
            }
            let url = job.output(named: name)
            try SubtitleFiles.write(text, to: url)
            files.append(ProducedFile(url: url))
            languages.append(language.map(Self.languageName) ?? "Unknown language")
            notes.append("\(label): \(cues.count) subtitle\(cues.count == 1 ? "" : "s")" + (language.map { " (\(Self.languageName($0)))" } ?? ""))
        }
        guard !files.isEmpty else {
            throw ToolFailure("The subtitle tracks in “\(input.lastPathComponent)” couldn't be read.",
                              suggestion: notes.joined(separator: " "))
        }
        job.progress(1)
        let detail = "\(files.count) track\(files.count == 1 ? "" : "s") · " + languages.joined(separator: ", ")
        return ToolProduct(files: files, notes: notes, detail: detail)
    }

    // MARK: Reading

    /// Every sample's bytes and times, in order. Buffers holding several samples are split.
    static func samples(of track: AVAssetTrack, in asset: AVAsset, name: String) throws -> [Sample] {
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch {
            throw ToolFailure("Couldn't read “\(name)”: \(MediaPump.describe(error)).")
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw ToolFailure("Couldn't read the subtitles in “\(name)”.", suggestion: "Check the video plays in QuickTime Player.")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw ToolFailure("Couldn't read “\(name)”: \(MediaPump.describe(reader.error)).")
        }
        var out: [Sample] = []
        while let buffer = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            let count = CMSampleBufferGetNumSamples(buffer)
            guard count > 0, let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let subtype = CMSampleBufferGetFormatDescription(buffer).map { CMFormatDescriptionGetMediaSubType($0) } ?? 0
            let length = CMBlockBufferGetDataLength(block)
            var bytes = [UInt8](repeating: 0, count: length)
            guard length == 0 || CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: &bytes) == noErr else { continue }

            var sizes = [Int](repeating: 0, count: count)
            var sizeEntries: CMItemCount = 0
            CMSampleBufferGetSampleSizeArray(buffer, entryCount: count, arrayToFill: &sizes, entriesNeededOut: &sizeEntries)
            if sizeEntries == 1 { sizes = Array(repeating: sizes[0], count: count) }
            var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
            var timingEntries: CMItemCount = 0
            CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &timingEntries)

            let start = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            let whole = CMSampleBufferGetDuration(buffer).seconds
            guard start.isFinite else { continue }
            if count == 1 || (sizeEntries != count && sizeEntries != 1) || sizes.reduce(0, +) != length {
                out.append(Sample(start: start, duration: whole.isFinite ? whole : 0, bytes: bytes, subtype: subtype))
                continue
            }
            var offset = 0
            let each = whole.isFinite ? whole / Double(count) : 0
            for i in 0..<count {
                let piece = Array(bytes[offset..<(offset + sizes[i])])
                offset += sizes[i]
                var t = start + Double(i) * each, d = each
                if timingEntries == count {
                    let pts = timings[i].presentationTimeStamp.seconds, dur = timings[i].duration.seconds
                    if pts.isFinite { t = pts }
                    if dur.isFinite { d = dur }
                }
                out.append(Sample(start: t, duration: d, bytes: piece, subtype: subtype))
            }
        }
        if reader.status == .failed {
            throw ToolFailure("Couldn't read the subtitles in “\(name)”: \(MediaPump.describe(reader.error)).",
                              suggestion: "Check the video plays to the end in QuickTime Player.")
        }
        return out.sorted { $0.start < $1.start }
    }

    enum Decoded {
        case cues([SubtitleCue])
        case unsupported(String)
    }

    static func fourCC(_ s: String) -> FourCharCode {
        s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
    }

    static func fourCCText(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    /// The cues in a track's samples. A sample without a usable length lasts until the next one.
    static func cues(from samples: [Sample], end: Double) -> Decoded {
        guard let subtype = samples.first?.subtype else { return .cues([]) }
        func stop(_ i: Int) -> Double {
            let s = samples[i]
            if s.duration > 0 { return s.start + s.duration }
            return i + 1 < samples.count ? samples[i + 1].start : max(end, s.start + 2)
        }
        if subtype == fourCC("tx3g") || subtype == fourCC("text") || subtype == fourCC("wvtt") {
            let isVTT = subtype == fourCC("wvtt")
            var cues: [SubtitleCue] = []
            for (i, sample) in samples.enumerated() {
                let text = isVTT ? EmbeddedSubtitles.webVTTSample(sample.bytes) : (EmbeddedSubtitles.timedText(sample.bytes) ?? "")
                guard !text.isEmpty else { continue }
                cues.append(SubtitleCue(start: sample.start, end: stop(i), text: text))
            }
            return .cues(EmbeddedSubtitles.tidy(cues))
        }
        if subtype == fourCC("c608") {
            var decoder = CEA608Decoder()
            for sample in samples {
                let pairs = EmbeddedSubtitles.captionPairs(sample.bytes)
                let step = pairs.isEmpty ? 0 : (sample.duration > 0 ? sample.duration : 1.0 / 30) / Double(pairs.count)
                for (k, pair) in pairs.enumerated() {
                    decoder.feed(pair.0, pair.1, at: sample.start + Double(k) * step)
                }
            }
            return .cues(decoder.finish(at: end))
        }
        return .unsupported(fourCCText(subtype))
    }

    /// "en" from the track's "eng" or "en-GB"; nil when the track doesn't say ("und").
    static func language(code: String?, tag: String?) -> String? {
        if let tag, !tag.isEmpty, tag != "und" {
            return SubtitleTranslation.languageID(tag) ?? tag
        }
        guard let code, !code.isEmpty, code != "und" else { return nil }
        return Locale.LanguageCode(code).identifier(.alpha2) ?? code
    }

    static func languageName(_ id: String) -> String {
        Locale(identifier: "en").localizedString(forIdentifier: id) ?? SubtitleTranslation.languageName(id)
    }
}
