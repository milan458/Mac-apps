import Foundation

/// An ID3v2 tag: reads versions 2.2, 2.3 and 2.4, writes 2.3 (or 2.4 when the file already had
/// 2.4). Frames it doesn't change are kept exactly as they were. AVFoundation can read MP3 tags
/// but not write them, so Edit Audio Tags writes them with this.
public struct ID3Tag: Equatable, Sendable {
    public struct Frame: Equatable, Sendable {
        public var id: String
        /// The two flag bytes, kept as read.
        public var flags: [UInt8]
        public var payload: Data

        public init(id: String, flags: [UInt8] = [0, 0], payload: Data) {
            self.id = id
            self.flags = flags
            self.payload = payload
        }
    }

    /// Major version written: 3 or 4.
    public var version: UInt8
    public var frames: [Frame]

    public init(version: UInt8 = 3, frames: [Frame] = []) {
        self.version = version
        self.frames = frames
    }

    // MARK: Reading

    /// The tag at the start of an MP3 (nil when there is none) and where the audio begins.
    public static func read(_ data: Data) -> (tag: ID3Tag?, audioStart: Int) {
        let bytes = [UInt8](data.prefix(10))
        guard bytes.count == 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33,
              (2...4).contains(bytes[3]), bytes[6...9].allSatisfy({ $0 < 0x80 }) else { return (nil, 0) }
        let major = bytes[3]
        let flags = bytes[5]
        let size = syncsafe(bytes[6...9])
        var audioStart = 10 + size + (major == 4 && flags & 0x10 != 0 ? 10 : 0)
        guard audioStart <= data.count else { return (nil, 0) }
        var body = [UInt8](data[data.startIndex + 10 ..< data.startIndex + 10 + size])
        let tagUnsync = flags & 0x80 != 0
        if tagUnsync && major < 4 { body = undoUnsync(body) }
        if flags & 0x40 != 0 && major >= 3, body.count >= 4 {
            // Extended header: skip it.
            let ext = major == 4 ? syncsafe(body[0..<4]) : Int(be32(body, 0)) + 4
            body = ext <= body.count ? Array(body[ext...]) : []
        }
        var frames = major == 2 ? frames22(body) : frames34(body, major: major)
        if major == 4 && tagUnsync {
            frames = frames.map { var f = $0; f.flags[1] |= 0x02; return f }
        }
        // Some files carry a second tag straight after the first; skip it too.
        while audioStart + 10 <= data.count {
            let next = [UInt8](data[data.startIndex + audioStart ..< data.startIndex + audioStart + 10])
            guard next[0] == 0x49, next[1] == 0x44, next[2] == 0x33, next[6...9].allSatisfy({ $0 < 0x80 }) else { break }
            audioStart += 10 + syncsafe(next[6...9]) + (next[3] == 4 && next[5] & 0x10 != 0 ? 10 : 0)
        }
        return (ID3Tag(version: major == 4 ? 4 : 3, frames: frames), min(audioStart, data.count))
    }

    private static func frames34(_ body: [UInt8], major: UInt8) -> [Frame] {
        var frames: [Frame] = []
        var p = 0
        while p + 10 <= body.count {
            let idBytes = Array(body[p..<(p + 4)])
            guard idBytes.allSatisfy({ ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x30 && $0 <= 0x39) }) else { break }
            var size = Int(be32(body, p + 4))
            if major == 4 {
                // 2.4 sizes are syncsafe, but iTunes used to write plain ones; take whichever lands on a frame.
                let safe = syncsafe(body[(p + 4)..<(p + 8)])
                let plainLooksRight = body[(p + 4)..<(p + 8)].contains { $0 >= 0x80 } || (!looksLikeFrame(body, at: p + 10 + safe) && looksLikeFrame(body, at: p + 10 + size))
                if !plainLooksRight { size = safe }
            }
            guard size >= 0, p + 10 + size <= body.count else { break }
            let id = String(decoding: idBytes, as: UTF8.self)
            frames.append(Frame(id: id, flags: [body[p + 8], body[p + 9]], payload: Data(body[(p + 10)..<(p + 10 + size)])))
            p += 10 + size
        }
        return frames
    }

    private static func looksLikeFrame(_ body: [UInt8], at p: Int) -> Bool {
        if p == body.count { return true }
        guard p + 4 <= body.count else { return false }
        if body[p] == 0 { return true } // padding
        return body[p..<(p + 4)].allSatisfy { ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x30 && $0 <= 0x39) }
    }

    /// ID3v2.2 frames converted to 2.3 ids; frames with no 2.3 equivalent are dropped.
    private static func frames22(_ body: [UInt8]) -> [Frame] {
        let map = ["TT1": "TIT1", "TT2": "TIT2", "TT3": "TIT3", "TP1": "TPE1", "TP2": "TPE2", "TP3": "TPE3", "TP4": "TPE4",
                   "TAL": "TALB", "TRK": "TRCK", "TPA": "TPOS", "TYE": "TYER", "TCO": "TCON", "TCM": "TCOM", "TXT": "TEXT",
                   "TEN": "TENC", "TCR": "TCOP", "TBP": "TBPM", "COM": "COMM", "PIC": "APIC", "ULT": "USLT"]
        var frames: [Frame] = []
        var p = 0
        while p + 6 <= body.count {
            let idBytes = Array(body[p..<(p + 3)])
            guard idBytes.allSatisfy({ ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x30 && $0 <= 0x39) }) else { break }
            let size = Int(body[p + 3]) << 16 | Int(body[p + 4]) << 8 | Int(body[p + 5])
            guard p + 6 + size <= body.count else { break }
            let old = String(decoding: idBytes, as: UTF8.self)
            var payload = Data(body[(p + 6)..<(p + 6 + size)])
            if let id = map[old] {
                if id == "APIC", payload.count >= 5 {
                    // PIC: encoding, 3-letter image format, type, description, data → APIC with a MIME type.
                    let format = String(decoding: payload[payload.startIndex + 1 ..< payload.startIndex + 4], as: UTF8.self).uppercased()
                    var converted = Data([payload[payload.startIndex]])
                    converted.append(Data((format == "PNG" ? "image/png" : "image/jpeg").utf8))
                    converted.append(0)
                    converted.append(payload[(payload.startIndex + 4)...])
                    payload = converted
                }
                frames.append(Frame(id: id, payload: payload))
            }
            p += 6 + size
        }
        return frames
    }

    // MARK: Tags

    public var tags: AudioTags {
        var t = AudioTags()
        t.title = text("TIT2")
        t.artist = text("TPE1")
        t.album = text("TALB")
        t.albumArtist = text("TPE2")
        if let y = text("TYER") ?? text("TDRC") ?? text("TDRL") { t.year = String(y.prefix(4)) }
        if let trck = text("TRCK") {
            let parts = trck.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            t.track = parts.first.flatMap { Int($0) }
            t.trackTotal = parts.count > 1 ? Int(parts[1]) : nil
        }
        t.genre = text("TCON").map(Self.genreName)
        t.comment = comment
        t.artwork = artwork
        if let bpm = text("TBPM").flatMap({ Double($0) }), bpm > 0, bpm < 1_000 { t.bpm = Int(bpm.rounded()) }
        return t
    }

    /// The first value of a text frame, or nil.
    public func text(_ id: String) -> String? {
        guard let frame = frames.first(where: { $0.id == id }), let data = readable(frame), let enc = data.first else { return nil }
        let value = Self.decode([UInt8](data.dropFirst()), encoding: enc)
        let first = value.split(separator: "\u{0}", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var comment: String? {
        for frame in frames where frame.id == "COMM" {
            guard let data = readable(frame), data.count > 4 else { continue }
            let b = [UInt8](data)
            let enc = b[0]
            let (description, rest) = Self.splitTerminated(Array(b[4...]), encoding: enc)
            let desc = Self.decode(description, encoding: enc)
            if desc.hasPrefix("iTun") { continue }
            let text = Self.decode(rest, encoding: enc).trimmingCharacters(in: CharacterSet(charactersIn: "\u{0}").union(.whitespacesAndNewlines))
            if !text.isEmpty { return text }
        }
        return nil
    }

    private var artwork: AudioTags.Artwork? {
        var best: AudioTags.Artwork?
        for frame in frames where frame.id == "APIC" {
            guard let data = readable(frame), data.count > 4 else { continue }
            let b = [UInt8](data)
            let enc = b[0]
            guard let mimeEnd = b[1...].firstIndex(of: 0), mimeEnd + 1 < b.count else { continue }
            let type = b[mimeEnd + 1]
            let (_, image) = Self.splitTerminated(Array(b[(mimeEnd + 2)...]), encoding: enc)
            guard let art = AudioTags.Artwork.sniff(Data(image)) else { continue }
            if type == 3 { return art }
            if best == nil { best = art }
        }
        return best
    }

    /// The frame's payload with 2.4 per-frame unsynchronisation and data-length bytes undone; nil
    /// for compressed or encrypted frames.
    private func readable(_ frame: Frame) -> Data? { Self.readable(frame, version: version) }

    private static func readable(_ frame: Frame, version: UInt8) -> Data? {
        let f = frame.flags.count == 2 ? frame.flags[1] : 0
        if version == 4 {
            if f & 0x0C != 0 { return nil }
            var b = [UInt8](frame.payload)
            if f & 0x01 != 0 { b = b.count >= 4 ? Array(b[4...]) : [] }
            if f & 0x02 != 0 { b = Self.undoUnsync(b) }
            return Data(b)
        }
        if f & 0xC0 != 0 { return nil }
        return frame.payload
    }

    // MARK: Changing

    public mutating func apply(_ changes: AudioTagChanges) {
        func set(_ id: String, _ value: String?) {
            guard let value else { return }
            frames.removeAll { $0.id == id }
            if !value.isEmpty { frames.append(textFrame(id, value)) }
        }
        set("TIT2", changes.title)
        set("TPE1", changes.artist)
        set("TALB", changes.album)
        set("TPE2", changes.albumArtist)
        set("TCON", changes.genre)
        set("TBPM", changes.bpm.map { $0 > 0 ? String($0) : "" })
        if let year = changes.year {
            frames.removeAll { ["TYER", "TDRC", "TDAT", "TIME", "TORY"].contains($0.id) }
            if !year.isEmpty { frames.append(textFrame(version == 4 ? "TDRC" : "TYER", year)) }
        }
        if changes.track != nil || changes.trackTotal != nil {
            let current = tags
            let track = changes.track ?? current.track
            let total = changes.trackTotal ?? current.trackTotal
            frames.removeAll { $0.id == "TRCK" }
            if let track, track > 0 {
                frames.append(textFrame("TRCK", total.map { "\(track)/\($0)" } ?? "\(track)"))
            }
        }
        if let comment = changes.comment {
            let v = version
            frames.removeAll { frame in
                guard frame.id == "COMM" else { return false }
                guard let data = Self.readable(frame, version: v), data.count > 4 else { return true }
                let b = [UInt8](data)
                return !Self.decode(Self.splitTerminated(Array(b[4...]), encoding: b[0]).0, encoding: b[0]).hasPrefix("iTun")
            }
            if !comment.isEmpty {
                let (enc, body) = encodeText(comment)
                var payload = Data([enc])
                payload.append(Data("eng".utf8))
                payload.append(Data(Self.terminator(enc)))
                payload.append(body)
                frames.append(Frame(id: "COMM", payload: payload))
            }
        }
        if changes.removeArtwork || changes.artwork != nil { frames.removeAll { $0.id == "APIC" } }
        if let art = changes.artwork {
            var payload = Data([0])
            payload.append(Data(art.mimeType.utf8))
            payload.append(contentsOf: [0, 3, 0]) // front cover, empty description
            payload.append(art.data)
            frames.append(Frame(id: "APIC", payload: payload))
        }
    }

    private func textFrame(_ id: String, _ value: String) -> Frame {
        let (enc, body) = encodeText(value)
        var payload = Data([enc])
        payload.append(body)
        return Frame(id: id, payload: payload)
    }

    /// 2.4: UTF-8. 2.3: Latin 1 when it fits, else UTF-16 with a byte-order mark.
    private func encodeText(_ value: String) -> (UInt8, Data) {
        if version == 4 { return (3, Data(value.utf8)) }
        if let latin = value.data(using: .isoLatin1) { return (0, latin) }
        var d = Data([0xFF, 0xFE])
        for unit in value.utf16 { d.append(UInt8(unit & 0xFF)); d.append(UInt8(unit >> 8)) }
        return (1, d)
    }

    // MARK: Writing

    /// The whole tag: header, frames and `padding` zero bytes (room for later edits).
    public func encoded(padding: Int = 1024) -> Data {
        var body = Data()
        for frame in frames {
            body.append(Data(frame.id.utf8.prefix(4)))
            let n = frame.payload.count
            body.append(version == 4 ? Self.syncsafeBytes(n) : Data([UInt8(n >> 24 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)]))
            body.append(contentsOf: frame.flags.count == 2 ? frame.flags : [0, 0])
            body.append(frame.payload)
        }
        body.append(Data(count: max(0, padding)))
        var out = Data([0x49, 0x44, 0x33, version, 0, 0])
        out.append(Self.syncsafeBytes(body.count))
        out.append(body)
        return out
    }

    /// The MP3 with its tag replaced by one carrying `changes`, and the tags it now has. An ID3v1
    /// tag at the end, if any, is updated to match.
    public static func rewrite(mp3 data: Data, changes: AudioTagChanges) throws -> (data: Data, tags: AudioTags) {
        let (existing, audioStart) = read(data)
        var end = data.count
        var hadV1 = false
        if end - audioStart >= 128 {
            let tail = data[(data.startIndex + end - 128)...]
            if tail.prefix(3) == Data("TAG".utf8) { end -= 128; hadV1 = true }
        }
        guard end > audioStart, findsMPEGFrame(data, from: audioStart, to: end) else {
            throw ToolFailure("This doesn't look like an MP3 file.", suggestion: "Check it plays in Music or QuickTime Player.")
        }
        var tag = existing ?? ID3Tag()
        tag.apply(changes)
        var out = tag.encoded()
        out.append(data[(data.startIndex + audioStart)..<(data.startIndex + end)])
        let tags = tag.tags
        if hadV1 { out.append(v1(tags, genre: data[data.startIndex + data.count - 1])) }
        return (out, tags)
    }

    /// The tags of an MP3 (empty when it has none).
    public static func tags(ofMP3 data: Data) -> AudioTags {
        read(data).tag?.tags ?? AudioTags()
    }

    static func findsMPEGFrame(_ data: Data, from start: Int, to end: Int) -> Bool {
        let limit = min(end, start + 256 * 1024)
        guard limit - start >= 4 else { return false }
        let b = [UInt8](data[(data.startIndex + start)..<(data.startIndex + limit)])
        var i = 0
        while i + 3 < b.count {
            if b[i] == 0xFF, b[i + 1] & 0xE0 == 0xE0, b[i + 1] & 0x06 != 0, b[i + 2] & 0xF0 != 0xF0, b[i + 2] & 0x0C != 0x0C { return true }
            i += 1
        }
        return false
    }

    private static func v1(_ t: AudioTags, genre: UInt8) -> Data {
        func field(_ s: String?, _ n: Int) -> Data {
            let latin = (s ?? "").unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : UInt8(ascii: "?") }
            var d = Data(latin.prefix(n))
            d.append(Data(count: n - d.count))
            return d
        }
        var d = Data("TAG".utf8)
        d.append(field(t.title, 30)); d.append(field(t.artist, 30)); d.append(field(t.album, 30)); d.append(field(t.year, 4))
        d.append(field(t.comment, 28)); d.append(0); d.append(UInt8(clamping: t.track ?? 0)); d.append(genre)
        return d
    }

    // MARK: Bytes

    static func syncsafe<C: Collection>(_ b: C) -> Int where C.Element == UInt8 {
        b.reduce(0) { $0 << 7 | Int($1 & 0x7F) }
    }

    static func syncsafeBytes(_ n: Int) -> Data {
        Data([UInt8(n >> 21 & 0x7F), UInt8(n >> 14 & 0x7F), UInt8(n >> 7 & 0x7F), UInt8(n & 0x7F)])
    }

    static func be32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
    }

    static func undoUnsync(_ b: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(b.count)
        var i = 0
        while i < b.count {
            out.append(b[i])
            if b[i] == 0xFF, i + 1 < b.count, b[i + 1] == 0 { i += 2 } else { i += 1 }
        }
        return out
    }

    static func terminator(_ encoding: UInt8) -> [UInt8] { encoding == 1 || encoding == 2 ? [0, 0] : [0] }

    /// Splits at the first string terminator for this encoding: (before, after).
    static func splitTerminated(_ b: [UInt8], encoding: UInt8) -> ([UInt8], [UInt8]) {
        if encoding == 1 || encoding == 2 {
            var i = 0
            while i + 1 < b.count {
                if b[i] == 0 && b[i + 1] == 0 { return (Array(b[..<i]), Array(b[(i + 2)...])) }
                i += 2
            }
            return (b, [])
        }
        if let i = b.firstIndex(of: 0) { return (Array(b[..<i]), Array(b[(i + 1)...])) }
        return (b, [])
    }

    static func decode(_ b: [UInt8], encoding: UInt8) -> String {
        switch encoding {
        case 1:
            if b.count >= 2, b[0] == 0xFE, b[1] == 0xFF { return utf16(Array(b[2...]), bigEndian: true) }
            if b.count >= 2, b[0] == 0xFF, b[1] == 0xFE { return utf16(Array(b[2...]), bigEndian: false) }
            return utf16(b, bigEndian: false)
        case 2:
            return utf16(b, bigEndian: true)
        case 3:
            return String(decoding: b, as: UTF8.self)
        default:
            return String(b.map { Character(Unicode.Scalar($0)) })
        }
    }

    private static func utf16(_ b: [UInt8], bigEndian: Bool) -> String {
        var units: [UInt16] = []
        var i = 0
        while i + 1 < b.count {
            units.append(bigEndian ? UInt16(b[i]) << 8 | UInt16(b[i + 1]) : UInt16(b[i + 1]) << 8 | UInt16(b[i]))
            i += 2
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// "(13)", "13" and "(13)Pop" → "Pop"; other text is kept.
    static func genreName(_ raw: String) -> String {
        var s = raw
        if s.hasPrefix("("), let close = s.firstIndex(of: ")") {
            let number = s[s.index(after: s.startIndex)..<close]
            let rest = s[s.index(after: close)...]
            if !rest.isEmpty { return String(rest) }
            s = String(number)
        }
        if let n = Int(s), n >= 0, n < genres.count { return genres[n] }
        return raw
    }

    static let genres = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal", "New Age", "Oldies",
        "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial", "Alternative", "Ska", "Death Metal", "Pranks",
        "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk", "Fusion", "Trance", "Classical", "Instrumental",
        "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise", "AlternRock", "Bass", "Soul", "Punk", "Space", "Meditative",
        "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic", "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk",
        "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta", "Top 40", "Christian Rap", "Pop/Funk", "Jungle",
        "Native American", "Cabaret", "New Wave", "Psychedelic", "Rave", "Showtunes", "Trailer", "Lo-Fi", "Tribal", "Acid Punk",
        "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock",
    ]
}
