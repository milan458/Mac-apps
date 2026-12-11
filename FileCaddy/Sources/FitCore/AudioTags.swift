import Foundation

/// The tags Edit Audio Tags shows and changes, the same for MP3 (ID3) and M4A (iTunes atoms).
public struct AudioTags: Equatable, Sendable {
    public struct Artwork: Equatable, Sendable {
        public var data: Data
        /// "image/jpeg" or "image/png".
        public var mimeType: String

        public init(data: Data, mimeType: String) {
            self.data = data
            self.mimeType = mimeType
        }

        /// JPEG or PNG from the first bytes, nil for anything else.
        public static func sniff(_ data: Data) -> Artwork? {
            let b = [UInt8](data.prefix(8))
            if b.count >= 3, b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return Artwork(data: data, mimeType: "image/jpeg") }
            if b.count >= 8, b == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] { return Artwork(data: data, mimeType: "image/png") }
            return nil
        }
    }

    public var title: String?
    public var artist: String?
    public var album: String?
    public var albumArtist: String?
    public var year: String?
    public var track: Int?
    public var trackTotal: Int?
    public var genre: String?
    public var comment: String?
    public var artwork: Artwork?
    /// Beats per minute (ID3 TBPM, iTunes tmpo).
    public var bpm: Int?

    public init(title: String? = nil, artist: String? = nil, album: String? = nil, albumArtist: String? = nil, year: String? = nil,
                track: Int? = nil, trackTotal: Int? = nil, genre: String? = nil, comment: String? = nil, artwork: Artwork? = nil,
                bpm: Int? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.year = year
        self.track = track
        self.trackTotal = trackTotal
        self.genre = genre
        self.comment = comment
        self.artwork = artwork
        self.bpm = bpm
    }

    /// "Title: …" lines for the result text, skipping empty tags.
    public var summary: String {
        var lines: [String] = []
        func add(_ label: String, _ value: String?) {
            if let value, !value.isEmpty { lines.append("\(label): \(value)") }
        }
        add("Title", title)
        add("Artist", artist)
        add("Album", album)
        add("Album artist", albumArtist)
        add("Year", year)
        if let track { add("Track", trackTotal.map { "\(track) of \($0)" } ?? "\(track)") }
        add("Genre", genre)
        add("Comment", comment)
        add("BPM", bpm.map { String($0) })
        if let artwork {
            add("Cover art", "\(artwork.mimeType == "image/png" ? "PNG" : "JPEG"), \(ByteSize.format(Int64(artwork.data.count)))")
        }
        return lines.isEmpty ? "No tags" : lines.joined(separator: "\n")
    }
}

/// What to change. A nil field keeps what the file has; `removeArtwork` drops all pictures.
public struct AudioTagChanges: Equatable, Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var albumArtist: String?
    public var year: String?
    public var track: Int?
    public var trackTotal: Int?
    public var genre: String?
    public var comment: String?
    public var artwork: AudioTags.Artwork?
    public var removeArtwork = false
    /// Beats per minute; 0 removes it.
    public var bpm: Int?

    public init() {}

    public var isEmpty: Bool {
        title == nil && artist == nil && album == nil && albumArtist == nil && year == nil && track == nil && trackTotal == nil
            && genre == nil && comment == nil && artwork == nil && !removeArtwork && bpm == nil
    }

    public func applied(to tags: AudioTags) -> AudioTags {
        var t = tags
        if let title { t.title = title }
        if let artist { t.artist = artist }
        if let album { t.album = album }
        if let albumArtist { t.albumArtist = albumArtist }
        if let year { t.year = year }
        if let track { t.track = track }
        if let trackTotal { t.trackTotal = trackTotal }
        if let genre { t.genre = genre }
        if let comment { t.comment = comment }
        if removeArtwork { t.artwork = nil }
        if let artwork { t.artwork = artwork }
        if let bpm { t.bpm = bpm > 0 ? bpm : nil }
        return t
    }

    /// The names of the changed tags, for the result note ("title, album and cover art").
    public var changedNames: [String] {
        var names: [String] = []
        if title != nil { names.append("title") }
        if artist != nil { names.append("artist") }
        if album != nil { names.append("album") }
        if albumArtist != nil { names.append("album artist") }
        if year != nil { names.append("year") }
        if track != nil || trackTotal != nil { names.append("track number") }
        if genre != nil { names.append("genre") }
        if comment != nil { names.append("comment") }
        if artwork != nil { names.append("cover art") } else if removeArtwork { names.append("cover art (removed)") }
        if bpm != nil { names.append("BPM") }
        return names
    }

    /// "Track 3", "03 - Song", "3. Song", "Disc 1 - 07 Song" → the track number at the start of a file name.
    public static func trackNumber(fromFileName name: String) -> Int? {
        var s = Substring((name as NSString).deletingPathExtension)
        if let r = s.range(of: #"^(disc|cd)\s*\d+\s*[-_. ]+\s*"#, options: [.regularExpression, .caseInsensitive]) { s = s[r.upperBound...] }
        if let r = s.range(of: #"^(track\s*)?\d{1,3}(?=\D|$)"#, options: [.regularExpression, .caseInsensitive]) {
            let digits = s[r].filter(\.isNumber)
            return Int(digits).flatMap { $0 > 0 ? $0 : nil }
        }
        return nil
    }

    /// "03 - Song Name.mp3" → "Song Name"; names without a number stay as they are.
    public static func title(fromFileName name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        var s = Substring(base)
        if let r = s.range(of: #"^(disc|cd)\s*\d+\s*[-_. ]+\s*"#, options: [.regularExpression, .caseInsensitive]) { s = s[r.upperBound...] }
        if let r = s.range(of: #"^(track\s*)?\d{1,3}\s*([-_.)]\s*|\s+)"#, options: [.regularExpression, .caseInsensitive]) {
            let rest = s[r.upperBound...]
            if !rest.trimmingCharacters(in: .whitespaces).isEmpty { s = rest }
        }
        let cleaned = s.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? base : cleaned
    }
}
