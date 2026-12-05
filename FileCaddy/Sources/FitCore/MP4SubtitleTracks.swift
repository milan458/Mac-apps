import Foundation

/// One subtitle track to add to an MP4 or MOV (Add Subtitle Track).
public struct SubtitleTrackSpec: Sendable, Equatable {
    public var cues: [SubtitleCue]
    /// A language identifier ("fr", "pt-BR"); empty when unknown.
    public var language: String
    /// Selected when the video starts playing (players still let viewers switch it off).
    public var isDefault: Bool
    /// Shown even with subtitles off: only the lines for foreign speech or signs.
    public var isForced: Bool

    public init(cues: [SubtitleCue], language: String, isDefault: Bool = false, isForced: Bool = false) {
        self.cues = cues
        self.language = language
        self.isDefault = isDefault
        self.isForced = isForced
    }
}

/// A subtitle track read back from a file.
public struct EmbeddedSubtitleTrack: Sendable, Equatable {
    public var trackID: UInt32
    /// ISO 639-2 code from the media header ("fra"), nil for "und".
    public var languageCode: String?
    /// From the `elng` box ("pt-BR"), when there is one.
    public var extendedLanguage: String?
    public var isEnabled: Bool
    public var cues: [SubtitleCue]
}

/// Languages as subtitle files name them and as MP4 files store them.
public enum SubtitleLanguage {
    /// ISO 639-1 → ISO 639-2/T (the three letters MP4 and MOV media headers hold).
    static let threeLetter: [String: String] = [
        "af": "afr", "am": "amh", "ar": "ara", "az": "aze", "be": "bel", "bg": "bul", "bn": "ben", "bs": "bos", "ca": "cat",
        "cs": "ces", "cy": "cym", "da": "dan", "de": "deu", "el": "ell", "en": "eng", "eo": "epo", "es": "spa", "et": "est",
        "eu": "eus", "fa": "fas", "fi": "fin", "fil": "fil", "fr": "fra", "ga": "gle", "gl": "glg", "gu": "guj", "he": "heb",
        "hi": "hin", "hr": "hrv", "hu": "hun", "hy": "hye", "id": "ind", "is": "isl", "it": "ita", "ja": "jpn", "ka": "kat",
        "kk": "kaz", "km": "khm", "kn": "kan", "ko": "kor", "lo": "lao", "lt": "lit", "lv": "lav", "mk": "mkd", "ml": "mal",
        "mn": "mon", "mr": "mar", "ms": "msa", "mt": "mlt", "my": "mya", "nb": "nob", "ne": "nep", "nl": "nld", "nn": "nno",
        "no": "nor", "pa": "pan", "pl": "pol", "pt": "por", "ro": "ron", "ru": "rus", "si": "sin", "sk": "slk", "sl": "slv",
        "sq": "sqi", "sr": "srp", "sv": "swe", "sw": "swa", "ta": "tam", "te": "tel", "th": "tha", "tl": "tgl", "tr": "tur",
        "uk": "ukr", "ur": "urd", "uz": "uzb", "vi": "vie", "zh": "zho", "zu": "zul",
    ]

    static let names: [String: String] = [
        "english": "en", "french": "fr", "francais": "fr", "german": "de", "deutsch": "de", "spanish": "es", "espanol": "es",
        "italian": "it", "portuguese": "pt", "dutch": "nl", "swedish": "sv", "norwegian": "no", "danish": "da", "finnish": "fi",
        "polish": "pl", "russian": "ru", "ukrainian": "uk", "czech": "cs", "hungarian": "hu", "romanian": "ro", "greek": "el",
        "turkish": "tr", "arabic": "ar", "hebrew": "he", "hindi": "hi", "japanese": "ja", "korean": "ko", "chinese": "zh",
        "thai": "th", "vietnamese": "vi", "indonesian": "id",
    ]

    /// Words in subtitle file names that aren't languages.
    static let flagWords: Set<String> = ["forced", "sdh", "cc", "hi", "default", "full", "sub", "subs", "subtitles"]

    /// The ISO 639-2 code for a language identifier ("fr", "fra", "pt-BR", "French"), nil if unknown.
    public static func isoCode(_ id: String) -> String? {
        let base = id.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { String($0).lowercased() } ?? ""
        if let three = threeLetter[base] { return three }
        if base.count == 3, base.allSatisfy({ $0.isASCII && $0.isLetter }) { return base }
        if let named = names[base] { return threeLetter[named] }
        return nil
    }

    /// A tidy identifier for what the user typed or the file name said ("FR" → "fr", "pt_br" → "pt-BR").
    public static func identifier(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        if let named = names[s.lowercased()] { return named }
        let parts = s.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let first = parts.first?.lowercased(), (2...3).contains(first.count), first.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        guard isoCode(first) != nil, threeLetter[first] != nil || threeLetter.values.contains(first) else { return nil }
        let rest = parts.dropFirst().map { $0.count == 4 ? $0.prefix(1).uppercased() + $0.dropFirst().lowercased() : $0.uppercased() }
        guard rest.allSatisfy({ (2...4).contains($0.count) && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }) else { return nil }
        return ([first] + rest).joined(separator: "-")
    }

    /// The language and "forced" mark in a subtitle file's name: "Movie.fr.srt" → ("fr", false),
    /// "Movie.en.forced.srt" → ("en", true). Only the parts after the video's own name count when
    /// `videoName` is given, so "Paris.srt" for "Paris.mov" isn't read as a language.
    public static func fromFileName(_ fileName: String, videoName: String? = nil) -> (language: String?, forced: Bool) {
        var base = (fileName as NSString).deletingPathExtension
        if let videoName {
            let v = (videoName as NSString).deletingPathExtension
            if base.lowercased().hasPrefix(v.lowercased()) { base = String(base.dropFirst(v.count)) } else if base.lowercased() == v.lowercased() { base = "" }
        }
        var parts = base.split(separator: ".").map(String.init)
        if videoName == nil, !parts.isEmpty { parts.removeFirst() } // the title itself
        var language: String?
        var forced = false
        var sawHi = false
        for part in parts.reversed() {
            let lower = part.lowercased()
            if lower == "forced" { forced = true; continue }
            // "hi" usually means "hearing impaired" next to a language; alone it may be Hindi.
            if lower == "hi" { sawHi = true; continue }
            if flagWords.contains(lower) { continue }
            if language == nil, let id = identifier(part) { language = id }
        }
        if language == nil && sawHi { language = "hi" }
        return (language, forced)
    }

    static func packed(_ iso: String?) -> [UInt8] {
        let code = Array((iso ?? "und").lowercased().utf8)
        guard code.count == 3, code.allSatisfy({ $0 >= 0x61 && $0 <= 0x7A }) else { return [0x55, 0xC4] }
        let v = (UInt16(code[0] - 0x60) << 10) | (UInt16(code[1] - 0x60) << 5) | UInt16(code[2] - 0x60)
        return [UInt8(v >> 8), UInt8(v & 0xFF)]
    }

    static func unpacked(_ b0: UInt8, _ b1: UInt8) -> String? {
        let v = UInt16(b0) << 8 | UInt16(b1)
        let chars = [(v >> 10) & 0x1F, (v >> 5) & 0x1F, v & 0x1F].map { Character(Unicode.Scalar(UInt8($0 + 0x60))) }
        let s = String(chars)
        return s == "und" || chars.contains(where: { !$0.isLetter }) ? nil : s
    }
}

/// The on-screen timeline of a subtitle file as 3GPP timed text samples: one sample per stretch
/// of time with the same text, empty samples for the gaps, overlapping cues shown together.
public enum TimedTextSamples {
    public struct Sample: Equatable, Sendable {
        /// Milliseconds.
        public var start: Int
        public var duration: Int
        public var text: String
    }

    /// Cue text as plain lines: tags and `{\an8}`-style codes removed, line breaks kept.
    static func displayText(_ text: String) -> String {
        let cleaned = SubtitleText.decodeEntities(SubtitleText.removeTags(SubtitleText.removeBraceTags(text), keeping: []))
        return cleaned.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Samples covering 0…the last cue's end, clipped to `limit` seconds when given.
    public static func samples(for cues: [SubtitleCue], limit: Double? = nil) -> [Sample] {
        let end = limit.map { Int(($0 * 1000).rounded()) }
        var spans: [(start: Int, end: Int, text: String)] = []
        for cue in cues {
            let text = displayText(cue.text)
            guard !text.isEmpty, cue.end > cue.start else { continue }
            var a = max(0, Int((cue.start * 1000).rounded())), b = Int((cue.end * 1000).rounded())
            if let end { a = min(a, end); b = min(b, end) }
            guard b > a else { continue }
            spans.append((a, b, text))
        }
        guard !spans.isEmpty else { return [] }
        spans.sort { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        let bounds = Array(Set(spans.flatMap { [$0.start, $0.end] })).sorted()
        var out: [Sample] = []
        var cursor = 0
        for k in 0..<(bounds.count - 1) {
            let a = bounds[k], b = bounds[k + 1]
            let showing = spans.filter { $0.start <= a && $0.end >= b }.map(\.text)
            guard !showing.isEmpty else { continue }
            let text = showing.joined(separator: "\n")
            if a > cursor { out.append(Sample(start: cursor, duration: a - cursor, text: "")) }
            if let last = out.last, last.text == text, last.start + last.duration == a {
                out[out.count - 1].duration += b - a
            } else {
                out.append(Sample(start: a, duration: b - a, text: text))
            }
            cursor = b
        }
        return out
    }

    /// A tx3g sample: 16-bit length, then UTF-8.
    static func encode(_ text: String) -> Data {
        var bytes = Array(text.utf8)
        if bytes.count > 65_535 { bytes = Array(bytes.prefix(65_535)) }
        var d = Data([UInt8(bytes.count >> 8), UInt8(bytes.count & 0xFF)])
        d.append(contentsOf: bytes)
        return d
    }
}

extension MP4File {
    /// The first video track's display size from its `tkhd` (0×0 when there's no video).
    public var videoSize: (width: Double, height: Double) {
        for trak in traks where Self.handler(trak) == "vide" {
            guard let tkhd = trak.child("tkhd")?.payload, tkhd.count >= 84 else { continue }
            let b = [UInt8](tkhd)
            let at = b[0] == 1 ? 88 : 76
            guard at + 8 <= b.count else { continue }
            return (Double(MP4Bytes.u32(b, at)) / 65_536, Double(MP4Bytes.u32(b, at + 4)) / 65_536)
        }
        return (0, 0)
    }

    /// Adds soft subtitle tracks (3GPP timed text, the kind Apple's players, VLC and most TVs
    /// switch on and off). The picture and sound are copied as they are when the file is written.
    /// All the subtitle tracks share one alternate group so players offer them as choices.
    public mutating func addSubtitleTracks(_ specs: [SubtitleTrackSpec]) throws {
        let total = duration
        guard total > 0 else { throw ToolFailure("This video has no length, so subtitles can't be added to it.") }
        guard var mvhd = moov.child("mvhd"), mvhd.payload.count >= 100 else {
            throw ToolFailure("Part of this file's index is damaged.", suggestion: "Check it plays in QuickTime Player.")
        }
        var mv = [UInt8](mvhd.payload)
        let nextAt = mv[0] == 1 ? 108 : 96
        guard nextAt + 4 <= mv.count else { throw ToolFailure("Part of this file's index is damaged.") }
        let movieScale = Double(mv[0] == 1 ? MP4Bytes.u32(mv, 20) : MP4Bytes.u32(mv, 12))
        var nextID = max(MP4Bytes.u32(mv, nextAt), (traks.compactMap(Self.trackID).max() ?? 0) + 1)

        // One alternate group for every subtitle track, old and new.
        var usedGroups: Set<Int> = []
        var subtitleGroup: Int?
        for trak in traks {
            guard let tkhd = trak.child("tkhd")?.payload, tkhd.count >= 84 else { continue }
            let b = [UInt8](tkhd)
            let at = b[0] == 1 ? 46 : 34
            let group = Int(b[at]) << 8 | Int(b[at + 1])
            usedGroups.insert(group)
            if Self.handler(trak) == "sbtl" && group != 0 { subtitleGroup = group }
        }
        let group = subtitleGroup ?? ((usedGroups.max() ?? 0) + 1)
        let (videoWidth, videoHeight) = videoSize
        let width = videoWidth > 0 ? videoWidth : 640, height = videoHeight > 0 ? videoHeight : 360

        var insertAt = (moov.children.lastIndex { $0.type == "trak" } ?? (moov.children.count - 1)) + 1
        for spec in specs {
            let samples = TimedTextSamples.samples(for: spec.cues, limit: total)
            guard !samples.isEmpty else {
                throw ToolFailure("None of the subtitles fall within the video (\(TimeCode.format(total))).",
                                  suggestion: "Check they're for this video, or move them with Shift Subtitle Timing.")
            }
            var data = Data()
            var sizes: [Int] = []
            for s in samples {
                let d = TimedTextSamples.encode(s.text)
                data.append(d)
                sizes.append(d.count)
            }
            let mediaDuration = samples.last.map { $0.start + $0.duration } ?? 0
            let movieDuration = UInt64((Double(mediaDuration) / 1000 * movieScale).rounded())
            let enabled = spec.isDefault
            let trak = Self.subtitleTrak(id: nextID, movieDuration: movieDuration, width: width, height: height, group: group,
                                         enabled: enabled, spec: spec, deltas: samples.map(\.duration), sizes: sizes)
            moov.children.insert(trak, at: insertAt)
            insertAt += 1
            addedTrackSamples.append((nextID, data))
            nextID += 1
        }
        mv.replaceSubrange(nextAt..<(nextAt + 4), with: MP4Bytes.be32(nextID))
        mvhd.payload = Data(mv)
        Self.replace(&moov, mvhd)
    }

    static func subtitleTrak(id: UInt32, movieDuration: UInt64, width: Double, height: Double, group: Int, enabled: Bool,
                             spec: SubtitleTrackSpec, deltas: [Int], sizes: [Int]) -> MP4Box {
        let long = movieDuration > UInt64(UInt32.max)
        var tkhd = Data()
        tkhd.append(contentsOf: [long ? 1 : 0, 0, 0, enabled ? 3 : 2]) // in movie; enabled = selected by default
        tkhd.append(Data(count: long ? 16 : 8))
        tkhd.append(MP4Bytes.be32(id))
        tkhd.append(Data(count: 4))
        tkhd.append(long ? MP4Bytes.be64(movieDuration) : MP4Bytes.be32(UInt32(movieDuration)))
        tkhd.append(Data(count: 8))
        tkhd.append(contentsOf: [0, 0]) // layer
        tkhd.append(contentsOf: [UInt8((group >> 8) & 0xFF), UInt8(group & 0xFF)])
        tkhd.append(contentsOf: [0, 0, 0, 0]) // volume, reserved
        for v: UInt32 in [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] { tkhd.append(MP4Bytes.be32(v)) }
        tkhd.append(MP4Bytes.be32(UInt32(width * 65_536)))
        tkhd.append(MP4Bytes.be32(UInt32(height * 65_536)))

        let mediaDuration = UInt32(min(UInt64(UInt32.max), UInt64(deltas.reduce(0, +))))
        var mdhd = Data(count: 12)
        mdhd.append(MP4Bytes.be32(1000))
        mdhd.append(MP4Bytes.be32(mediaDuration))
        mdhd.append(contentsOf: SubtitleLanguage.packed(SubtitleLanguage.isoCode(spec.language)))
        mdhd.append(contentsOf: [0, 0])

        var hdlr = Data(count: 8)
        hdlr.append(MP4Bytes.fourCC("sbtl"))
        hdlr.append(Data(count: 12))
        hdlr.append(0) // empty name (valid as a C string and as QuickTime's counted string)

        var dref = Data([0, 0, 0, 0, 0, 0, 0, 1])
        dref.append(MP4Box("url ", payload: Data([0, 0, 0, 1])).encoded)
        let dinf = MP4Box("dinf", children: [MP4Box("dref", payload: dref)])

        // 3GPP timed text sample description: centred at the bottom, white sans-serif text.
        let w = Int(width.rounded()), h = Int(height.rounded())
        let fontSize = UInt8(max(12, min(255, h / 18)))
        var entry = Data(count: 6)
        entry.append(contentsOf: [0, 1]) // data reference index
        entry.append(MP4Bytes.be32(spec.isForced ? 0x8000_0000 : 0)) // display flags: some samples forced
        entry.append(contentsOf: [1, 0xFF]) // horizontal: centre; vertical: bottom
        entry.append(contentsOf: [0, 0, 0, 0]) // background RGBA
        for v in [0, 0, h, w] { entry.append(contentsOf: [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]) } // text box
        entry.append(contentsOf: [0, 0, 0, 0, 0, 1, 0, fontSize, 0xFF, 0xFF, 0xFF, 0xFF]) // default style
        var ftab = Data([0, 1, 0, 1])
        let fontName = Array("Sans-Serif".utf8)
        ftab.append(UInt8(fontName.count))
        ftab.append(contentsOf: fontName)
        entry.append(MP4Box("ftab", payload: ftab).encoded)
        var stsd = Data([0, 0, 0, 0, 0, 0, 0, 1])
        stsd.append(MP4Box("tx3g", payload: entry).encoded)

        var stts = Data(count: 4)
        stts.append(MP4Bytes.be32(UInt32(deltas.count)))
        for d in deltas { stts.append(MP4Bytes.be32(1)); stts.append(MP4Bytes.be32(UInt32(d))) }
        var stsc = Data(count: 4)
        stsc.append(MP4Bytes.be32(1))
        stsc.append(MP4Bytes.be32(1)); stsc.append(MP4Bytes.be32(UInt32(sizes.count))); stsc.append(MP4Bytes.be32(1))
        var stsz = Data(count: 8)
        stsz.append(MP4Bytes.be32(UInt32(sizes.count)))
        for s in sizes { stsz.append(MP4Bytes.be32(UInt32(s))) }
        var stco = Data(count: 4)
        stco.append(MP4Bytes.be32(1))
        stco.append(MP4Bytes.be32(0)) // set when written
        let stbl = MP4Box("stbl", children: [
            MP4Box("stsd", payload: stsd), MP4Box("stts", payload: stts), MP4Box("stsc", payload: stsc),
            MP4Box("stsz", payload: stsz), MP4Box("stco", payload: stco),
        ])
        let minf = MP4Box("minf", children: [MP4Box("nmhd", payload: Data(count: 4)), dinf, stbl])
        var mdiaChildren = [MP4Box("mdhd", payload: mdhd), MP4Box("hdlr", payload: hdlr), minf]
        if spec.language.contains("-") {
            var elng = Data(count: 4)
            elng.append(Data(spec.language.utf8))
            elng.append(0)
            mdiaChildren.insert(MP4Box("elng", payload: elng), at: 1)
        }
        let mdia = MP4Box("mdia", children: mdiaChildren)
        return MP4Box("trak", children: [MP4Box("tkhd", payload: tkhd), mdia])
    }

    /// Removes the subtitle and text tracks (not chapters) and returns how many there were. Their
    /// samples stay in the file's media data, unused.
    @discardableResult
    public mutating func removeSubtitleTracks() -> Int {
        let chapters = Self.chapterTrackID(in: moov)
        let before = moov.children.count
        moov.children.removeAll { box in
            guard box.type == "trak", let handler = Self.handler(box) else { return false }
            return (handler == "sbtl" || handler == "subt" || handler == "text") && Self.trackID(box) != chapters
        }
        return before - moov.children.count
    }

    /// The timed text subtitle tracks in the file, as written (not counting chapter tracks).
    public var subtitleTracks: [EmbeddedSubtitleTrack] {
        let chapters = Self.chapterTrackID(in: moov)
        var out: [EmbeddedSubtitleTrack] = []
        for trak in traks {
            guard let handler = Self.handler(trak), handler == "sbtl" || handler == "text" || handler == "subt",
                  let id = Self.trackID(trak), id != chapters,
                  let stbl = trak.find("mdia.minf.stbl"),
                  let mdhd = trak.find("mdia.mdhd")?.payload, mdhd.count >= 24 else { continue }
            let mb = [UInt8](mdhd)
            let long = mb[0] == 1
            let scale = Double(MP4Bytes.u32(mb, long ? 20 : 12))
            let langAt = long ? 32 : 20
            guard scale > 0, langAt + 2 <= mb.count else { continue }
            let elng = trak.find("mdia.elng")?.payload.dropFirst(4)
            let extended = elng.map { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
            let tkhd = [UInt8](trak.child("tkhd")?.payload ?? Data())
            let times = Self.sampleTimes(stbl)
            let offsets = Self.sampleOffsets(stbl)
            var mediaEnd = 0
            if let stts = stbl.child("stts")?.payload, stts.count >= 8 {
                let b = [UInt8](stts)
                for i in 0..<Int(MP4Bytes.u32(b, 4)) where 8 + i * 8 + 8 <= b.count {
                    mediaEnd += Int(MP4Bytes.u32(b, 8 + i * 8)) * Int(MP4Bytes.u32(b, 12 + i * 8))
                }
            }
            var cues: [SubtitleCue] = []
            for (i, (offset, size)) in offsets.enumerated() where i < times.count {
                guard let bytes = bytes(at: offset, count: size), let text = EmbeddedSubtitles.timedText(bytes), !text.isEmpty else { continue }
                let end = i + 1 < times.count ? times[i + 1] : mediaEnd
                cues.append(SubtitleCue(start: Double(times[i]) / scale, end: Double(end) / scale, text: text))
            }
            out.append(EmbeddedSubtitleTrack(trackID: id, languageCode: SubtitleLanguage.unpacked(mb[langAt], mb[langAt + 1]),
                                             extendedLanguage: extended.flatMap { $0.isEmpty ? nil : $0 },
                                             isEnabled: tkhd.count >= 4 && tkhd[3] & 1 != 0, cues: cues))
        }
        return out
    }
}
