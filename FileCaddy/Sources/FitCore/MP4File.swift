import Foundation

/// One MP4/QuickTime box. Containers hold children; everything else keeps its bytes as read.
public struct MP4Box: Equatable, Sendable {
    /// Four characters, Latin 1 ("©nam" is A9 6E 61 6D).
    public var type: String
    public var payload: Data
    public var children: [MP4Box]
    public var isContainer: Bool
    /// Bytes between the header and the children (the version and flags of a full-box `meta`).
    public var prefix: Data

    public init(_ type: String, payload: Data) {
        self.type = type
        self.payload = payload
        children = []
        isContainer = false
        prefix = Data()
    }

    public init(_ type: String, children: [MP4Box], prefix: Data = Data()) {
        self.type = type
        payload = Data()
        self.children = children
        isContainer = true
        self.prefix = prefix
    }

    public func child(_ type: String) -> MP4Box? { children.first { $0.type == type } }

    public func find(_ path: String) -> MP4Box? {
        var box = self
        for part in path.split(separator: ".") {
            guard let next = box.child(String(part)) else { return nil }
            box = next
        }
        return box
    }

    var encoded: Data {
        var body = Data()
        if isContainer {
            body.append(prefix)
            for c in children { body.append(c.encoded) }
        } else {
            body = payload
        }
        var out = Data()
        out.append(MP4Bytes.be32(UInt32(body.count + 8)))
        out.append(MP4Bytes.fourCC(type))
        out.append(body)
        return out
    }

    var size: Int { encoded.count }
}

/// An MP4 / M4A / M4B file, read with its `moov` box in memory and its media data left on disk.
/// Changes iTunes tags, adds chapters, then writes a new file with every chunk offset corrected.
public struct MP4File {
    struct TopBox {
        let type: String
        let offset: Int
        let size: Int
    }

    public struct Chapter: Equatable, Sendable {
        public var title: String
        /// Seconds from the start.
        public var start: Double

        public init(title: String, start: Double) {
            self.title = title
            self.start = start
        }
    }

    private let data: Data
    private let top: [TopBox]
    private let moovIndex: Int
    public var moov: MP4Box
    public var majorBrand: String?
    private var chapterSamples: Data?
    /// Sample data of tracks added by `addSubtitleTracks` (track ID, samples in one chunk).
    var addedTrackSamples: [(UInt32, Data)] = []

    /// Bytes of the original file (sample data), nil when out of range.
    func bytes(at offset: Int, count: Int) -> [UInt8]? {
        guard offset >= 0, count >= 0, offset + count <= data.count else { return nil }
        return [UInt8](data[(data.startIndex + offset)..<(data.startIndex + offset + count)])
    }

    static let containers: Set<String> = ["moov", "trak", "mdia", "minf", "stbl", "udta", "edts", "dinf", "tref", "ilst", "meta"]

    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    public init(data: Data) throws {
        self.data = data
        let notMP4 = ToolFailure("This isn't an MP4 or M4A file FileCaddy can read.", suggestion: "Check it plays in QuickTime Player.")
        var boxes: [TopBox] = []
        var p = 0
        let n = data.count
        while p + 8 <= n {
            let head = [UInt8](data[(data.startIndex + p)..<(data.startIndex + min(n, p + 16))])
            var size = Int(MP4Bytes.u32(head, 0))
            let type = MP4Bytes.typeString(head, 4)
            if size == 1 {
                guard head.count >= 16 else { throw notMP4 }
                size = Int(MP4Bytes.u64(head, 8))
            } else if size == 0 {
                size = n - p
            }
            guard size >= 8, p + size <= n else {
                if boxes.contains(where: { $0.type == "moov" }) { break } // trailing junk
                throw notMP4
            }
            boxes.append(TopBox(type: type, offset: p, size: size))
            p += size
        }
        guard let mi = boxes.firstIndex(where: { $0.type == "moov" }) else { throw notMP4 }
        if boxes.contains(where: { $0.type == "moof" }) {
            throw ToolFailure("This is a streaming-style (fragmented) MP4, which FileCaddy can't tag yet.",
                              suggestion: "Convert it to M4A with Convert Audio first.")
        }
        top = boxes
        moovIndex = mi
        let m = boxes[mi]
        let moovBytes = [UInt8](data[(data.startIndex + m.offset)..<(data.startIndex + m.offset + m.size)])
        guard let parsed = try Self.parse(moovBytes, 0..<moovBytes.count, parent: "").first else { throw notMP4 }
        moov = parsed
        if let ftyp = boxes.first(where: { $0.type == "ftyp" }), ftyp.size >= 12 {
            majorBrand = MP4Bytes.typeString([UInt8](data[(data.startIndex + ftyp.offset + 8)..<(data.startIndex + ftyp.offset + 12)]), 0)
        }
    }

    static func parse(_ b: [UInt8], _ range: Range<Int>, parent: String) throws -> [MP4Box] {
        var out: [MP4Box] = []
        var p = range.lowerBound
        while p + 8 <= range.upperBound {
            var size = Int(MP4Bytes.u32(b, p))
            let type = MP4Bytes.typeString(b, p + 4)
            var header = 8
            if size == 1 {
                guard p + 16 <= range.upperBound else { break }
                size = Int(MP4Bytes.u64(b, p + 8))
                header = 16
            } else if size == 0 {
                size = range.upperBound - p
            }
            guard size >= header, p + size <= range.upperBound else {
                if size == 0 || type == "\0\0\0\0" { break } // zero padding at the end of udta
                throw ToolFailure("Part of this file's index is damaged.", suggestion: "Check it plays in QuickTime Player.")
            }
            let body = (p + header)..<(p + size)
            if containers.contains(type) || parent == "ilst" {
                var prefix = 0
                if type == "meta", body.count >= 12 {
                    // iTunes `meta` is a full box (4 bytes of version and flags); QuickTime's isn't.
                    if MP4Bytes.typeString(b, body.lowerBound + 4) != "hdlr" { prefix = 4 }
                }
                let kids = try parse(b, (body.lowerBound + prefix)..<body.upperBound, parent: type)
                out.append(MP4Box(type, children: kids, prefix: Data(b[body.lowerBound..<(body.lowerBound + prefix)])))
            } else {
                out.append(MP4Box(type, payload: Data(b[body])))
            }
            p += size
        }
        return out
    }

    // MARK: Tracks

    var traks: [MP4Box] { moov.children.filter { $0.type == "trak" } }

    static func trackID(_ trak: MP4Box) -> UInt32? {
        guard let tkhd = trak.child("tkhd")?.payload, tkhd.count >= 24 else { return nil }
        let b = [UInt8](tkhd)
        return MP4Bytes.u32(b, b[0] == 1 ? 20 : 12)
    }

    static func handler(_ trak: MP4Box) -> String? {
        guard let hdlr = trak.find("mdia.hdlr")?.payload, hdlr.count >= 12 else { return nil }
        return MP4Bytes.typeString([UInt8](hdlr), 8)
    }

    /// Movie length in seconds, from `mvhd`.
    public var duration: Double {
        guard let mvhd = moov.child("mvhd")?.payload, mvhd.count >= 32 else { return 0 }
        let b = [UInt8](mvhd)
        if b[0] == 1 {
            let scale = Double(MP4Bytes.u32(b, 20))
            return scale > 0 ? Double(MP4Bytes.u64(b, 24)) / scale : 0
        }
        let scale = Double(MP4Bytes.u32(b, 12))
        return scale > 0 ? Double(MP4Bytes.u32(b, 16)) / scale : 0
    }

    // MARK: Tags

    private static let textKeys: [(String, WritableKeyPath<AudioTags, String?>)] = [
        ("©nam", \.title), ("©ART", \.artist), ("©alb", \.album), ("aART", \.albumArtist), ("©day", \.year),
        ("©gen", \.genre), ("©cmt", \.comment),
    ]

    var ilst: MP4Box? { moov.find("udta.meta.ilst") }

    public var tags: AudioTags {
        var t = AudioTags()
        guard let ilst else { return t }
        for (key, path) in Self.textKeys {
            if let v = Self.dataValue(ilst.child(key)).flatMap({ String(data: $0.value, encoding: .utf8) }), !v.isEmpty {
                t[keyPath: path] = key == "©day" ? String(v.prefix(4)) : v
            }
        }
        if t.genre == nil, let g = Self.dataValue(ilst.child("gnre"))?.value, g.count >= 2 {
            let n = Int(g[g.startIndex]) << 8 | Int(g[g.startIndex + 1])
            if n >= 1, n <= ID3Tag.genres.count { t.genre = ID3Tag.genres[n - 1] }
        }
        if let v = Self.dataValue(ilst.child("trkn"))?.value, v.count >= 6 {
            let b = [UInt8](v)
            let track = Int(b[2]) << 8 | Int(b[3]), total = Int(b[4]) << 8 | Int(b[5])
            t.track = track > 0 ? track : nil
            t.trackTotal = total > 0 ? total : nil
        }
        if let v = Self.dataValue(ilst.child("tmpo"))?.value, v.count >= 2 {
            let b = [UInt8](v)
            let bpm = Int(b[0]) << 8 | Int(b[1])
            t.bpm = bpm > 0 ? bpm : nil
        }
        if let covr = ilst.child("covr") {
            for d in covr.children where d.type == "data" && d.payload.count > 8 {
                if let art = AudioTags.Artwork.sniff(d.payload.dropFirst(8)) { t.artwork = AudioTags.Artwork(data: Data(art.data), mimeType: art.mimeType); break }
            }
        }
        return t
    }

    /// The first `data` box of an ilst item: (type, value).
    static func dataValue(_ item: MP4Box?) -> (type: UInt32, value: Data)? {
        guard let d = item?.children.first(where: { $0.type == "data" }), d.payload.count >= 8 else { return nil }
        let b = [UInt8](d.payload.prefix(4))
        return (MP4Bytes.u32(b, 0) & 0x00FF_FFFF, Data(d.payload.dropFirst(8)))
    }

    static func item(_ key: String, type: UInt32, value: Data) -> MP4Box {
        var payload = MP4Bytes.be32(type)
        payload.append(MP4Bytes.be32(0))
        payload.append(value)
        return MP4Box(key, children: [MP4Box("data", payload: payload)])
    }

    public mutating func apply(_ changes: AudioTagChanges) {
        var items: [(String, MP4Box?)] = []
        let textChanges: [(String, String?)] = [
            ("©nam", changes.title), ("©ART", changes.artist), ("©alb", changes.album), ("aART", changes.albumArtist),
            ("©day", changes.year), ("©gen", changes.genre), ("©cmt", changes.comment),
        ]
        for (key, value) in textChanges {
            guard let value else { continue }
            items.append((key, value.isEmpty ? nil : Self.item(key, type: 1, value: Data(value.utf8))))
            if key == "©gen" { items.append(("gnre", nil)) }
        }
        if changes.track != nil || changes.trackTotal != nil {
            let current = tags
            let track = changes.track ?? current.track ?? 0
            let total = changes.trackTotal ?? current.trackTotal ?? 0
            let value = Data([0, 0, UInt8(track >> 8 & 0xFF), UInt8(track & 0xFF), UInt8(total >> 8 & 0xFF), UInt8(total & 0xFF), 0, 0])
            items.append(("trkn", track > 0 ? Self.item("trkn", type: 0, value: value) : nil))
        }
        if let bpm = changes.bpm {
            let value = Data([UInt8(min(bpm, 65_535) >> 8 & 0xFF), UInt8(min(bpm, 65_535) & 0xFF)])
            items.append(("tmpo", bpm > 0 ? Self.item("tmpo", type: 21, value: value) : nil))
        }
        if let art = changes.artwork {
            items.append(("covr", Self.item("covr", type: art.mimeType == "image/png" ? 14 : 13, value: art.data)))
        } else if changes.removeArtwork {
            items.append(("covr", nil))
        }
        setItems(items)
    }

    /// Marks the file as an audiobook (iTunes media kind 2).
    public mutating func markAsAudiobook() {
        setItems([("stik", Self.item("stik", type: 21, value: Data([2])))])
        majorBrand = "M4B "
    }

    private mutating func setItems(_ items: [(String, MP4Box?)]) {
        guard !items.isEmpty else { return }
        var udta = moov.child("udta") ?? MP4Box("udta", children: [])
        var meta = udta.child("meta") ?? MP4Box("meta", children: [Self.metaHandler()], prefix: Data(count: 4))
        if meta.prefix.isEmpty && meta.child("hdlr") == nil { meta.prefix = Data(count: 4) }
        var ilst = meta.child("ilst") ?? MP4Box("ilst", children: [])
        for (key, box) in items {
            if let i = ilst.children.firstIndex(where: { $0.type == key }) {
                if let box { ilst.children[i] = box } else { ilst.children.remove(at: i) }
                ilst.children.removeAll { $0.type == key && $0 != box }
            } else if let box {
                ilst.children.append(box)
            }
        }
        Self.replace(&meta, ilst)
        Self.replace(&udta, meta)
        Self.replace(&moov, udta)
    }

    static func metaHandler() -> MP4Box {
        var p = Data(count: 8)
        p.append(MP4Bytes.fourCC("mdir"))
        p.append(MP4Bytes.fourCC("appl"))
        p.append(Data(count: 9))
        return MP4Box("hdlr", payload: p)
    }

    /// Replaces the first child of that type, or appends it.
    static func replace(_ parent: inout MP4Box, _ child: MP4Box) {
        if let i = parent.children.firstIndex(where: { $0.type == child.type }) {
            parent.children[i] = child
        } else {
            parent.children.append(child)
        }
    }

    // MARK: Chapters

    /// Chapters from the QuickTime chapter track (what Apple's apps read), else from a Nero `chpl`.
    public var chapters: [Chapter] {
        if let c = quickTimeChapters(), !c.isEmpty { return c }
        return neroChapters()
    }

    private func quickTimeChapters() -> [Chapter]? {
        guard let audio = traks.first(where: { Self.handler($0) == "soun" }),
              let chap = audio.find("tref.chap")?.payload, chap.count >= 4 else { return nil }
        let id = MP4Bytes.u32([UInt8](chap), 0)
        guard let trak = traks.first(where: { Self.trackID($0) == id }),
              let stbl = trak.find("mdia.minf.stbl"),
              let mdhd = trak.find("mdia.mdhd")?.payload, mdhd.count >= 20 else { return nil }
        let mb = [UInt8](mdhd)
        let scale = Double(MP4Bytes.u32(mb, mb[0] == 1 ? 20 : 12))
        guard scale > 0 else { return nil }
        let offsets = Self.sampleOffsets(stbl)
        let times = Self.sampleTimes(stbl)
        var out: [Chapter] = []
        for (i, (offset, size)) in offsets.enumerated() where i < times.count {
            guard size >= 2, offset + size <= data.count else { continue }
            let sample = [UInt8](data[(data.startIndex + offset)..<(data.startIndex + offset + size)])
            let length = Int(sample[0]) << 8 | Int(sample[1])
            let text = String(decoding: sample[2..<min(sample.count, 2 + length)], as: UTF8.self)
            out.append(Chapter(title: text, start: Double(times[i]) / scale))
        }
        return out
    }

    private func neroChapters() -> [Chapter] {
        guard let chpl = moov.find("udta.chpl")?.payload, chpl.count >= 9 else { return [] }
        let b = [UInt8](chpl)
        let count = Int(b[8])
        var p = 9
        var out: [Chapter] = []
        for _ in 0..<count {
            guard p + 9 <= b.count else { break }
            let start = Double(MP4Bytes.u64(b, p)) / 10_000_000
            let length = Int(b[p + 8])
            guard p + 9 + length <= b.count else { break }
            out.append(Chapter(title: String(decoding: b[(p + 9)..<(p + 9 + length)], as: UTF8.self), start: start))
            p += 9 + length
        }
        return out
    }

    /// (file offset, size) of every sample in a sample table.
    static func sampleOffsets(_ stbl: MP4Box) -> [(Int, Int)] {
        guard let stsz = stbl.child("stsz")?.payload, stsz.count >= 12, let stsc = stbl.child("stsc")?.payload, stsc.count >= 8 else { return [] }
        let sz = [UInt8](stsz)
        let fixed = Int(MP4Bytes.u32(sz, 4)), count = Int(MP4Bytes.u32(sz, 8))
        var sizes: [Int] = []
        for i in 0..<count {
            let o = 12 + i * 4
            sizes.append(fixed != 0 ? fixed : (o + 4 <= sz.count ? Int(MP4Bytes.u32(sz, o)) : 0))
        }
        var chunkOffsets: [Int] = []
        let wide = stbl.child("stco") == nil
        if let table = stbl.child(wide ? "co64" : "stco")?.payload, table.count >= 8 {
            let b = [UInt8](table)
            let step = wide ? 8 : 4
            for i in 0..<Int(MP4Bytes.u32(b, 4)) {
                let o = 8 + i * step
                guard o + step <= b.count else { break }
                chunkOffsets.append(wide ? Int(MP4Bytes.u64(b, o)) : Int(MP4Bytes.u32(b, o)))
            }
        }
        let sc = [UInt8](stsc)
        let runs = (0..<Int(MP4Bytes.u32(sc, 4))).compactMap { i -> (first: Int, perChunk: Int)? in
            let o = 8 + i * 12
            return o + 12 <= sc.count ? (Int(MP4Bytes.u32(sc, o)), Int(MP4Bytes.u32(sc, o + 4))) : nil
        }
        var out: [(Int, Int)] = []
        var sample = 0
        for (ci, chunkOffset) in chunkOffsets.enumerated() {
            let chunk = ci + 1
            let perChunk = runs.last(where: { $0.first <= chunk })?.perChunk ?? 0
            var o = chunkOffset
            for _ in 0..<perChunk where sample < sizes.count {
                out.append((o, sizes[sample]))
                o += sizes[sample]
                sample += 1
            }
        }
        return out
    }

    /// Start time of every sample, in the media's timescale.
    static func sampleTimes(_ stbl: MP4Box) -> [Int] {
        guard let stts = stbl.child("stts")?.payload, stts.count >= 8 else { return [] }
        let b = [UInt8](stts)
        var t = 0
        var out: [Int] = []
        for i in 0..<Int(MP4Bytes.u32(b, 4)) {
            let o = 8 + i * 8
            guard o + 8 <= b.count else { break }
            let count = Int(MP4Bytes.u32(b, o)), delta = Int(MP4Bytes.u32(b, o + 4))
            for _ in 0..<count { out.append(t); t += delta }
        }
        return out
    }

    /// Replaces any chapters with these: a QuickTime chapter track (Apple Books, Music, QuickTime,
    /// VLC) plus a Nero `chpl` list (other players). Starts are seconds; the first is moved to 0.
    public mutating func setChapters(_ list: [Chapter]) throws {
        removeChapters()
        let total = duration
        guard total > 0 else { throw ToolFailure("This file has no length, so it can't have chapters.") }
        var chapters = list.filter { $0.start < total - 0.001 }.sorted { $0.start < $1.start }
        guard !chapters.isEmpty else { return }
        chapters[0].start = 0
        guard let audioIndex = moov.children.firstIndex(where: { $0.type == "trak" && Self.handler($0) == "soun" }),
              Self.trackID(moov.children[audioIndex]) != nil,
              var mvhd = moov.child("mvhd"), mvhd.payload.count >= 100 else {
            throw ToolFailure("This file has no sound track to add chapters to.")
        }

        // Next free track ID.
        var mv = [UInt8](mvhd.payload)
        let nextAt = mv[0] == 1 ? 108 : 96
        guard nextAt + 4 <= mv.count else { throw ToolFailure("Part of this file's index is damaged.") }
        let usedMax = traks.compactMap(Self.trackID).max() ?? 0
        let chapterID = max(MP4Bytes.u32(mv, nextAt), usedMax + 1)
        mv.replaceSubrange(nextAt..<(nextAt + 4), with: MP4Bytes.be32(chapterID + 1))
        mvhd.payload = Data(mv)
        Self.replace(&moov, mvhd)

        // Samples: 16-bit length, UTF-8 title, then an `encd` box saying it's UTF-8.
        let encd: [UInt8] = [0, 0, 0, 12, 0x65, 0x6E, 0x63, 0x64, 0, 0, 1, 0]
        var samples = Data()
        var sizes: [Int] = []
        for c in chapters {
            var title = Array(c.title.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
            if title.isEmpty { title = Array("Chapter".utf8) }
            title = Array(title.prefix(1024))
            var s = Data([UInt8(title.count >> 8), UInt8(title.count & 0xFF)])
            s.append(contentsOf: title)
            s.append(contentsOf: encd)
            samples.append(s)
            sizes.append(s.count)
        }
        let totalMs = max(1, Int((total * 1000).rounded()))
        var starts = chapters.map { min(totalMs - 1, Int(($0.start * 1000).rounded())) }
        for i in 1..<max(1, starts.count) { starts[i] = max(starts[i], starts[i - 1] + 1) }
        let deltas = starts.enumerated().map { i, s in (i + 1 < starts.count ? starts[i + 1] : max(totalMs, s + 1)) - s }

        let movieScale = mv[0] == 1 ? MP4Bytes.u32(mv, 20) : MP4Bytes.u32(mv, 12)
        let movieDuration = mv[0] == 1 ? MP4Bytes.u64(mv, 24) : UInt64(MP4Bytes.u32(mv, 16))
        let trak = Self.chapterTrak(id: chapterID, movieDuration: movieDuration, movieScale: movieScale, deltas: deltas, sizes: sizes)
        moov.children.insert(trak, at: (moov.children.lastIndex { $0.type == "trak" } ?? moov.children.count - 1) + 1)

        // The sound track points at it.
        var audio = moov.children[audioIndex]
        var tref = audio.child("tref") ?? MP4Box("tref", children: [])
        tref.children.removeAll { $0.type == "chap" }
        tref.children.append(MP4Box("chap", payload: MP4Bytes.be32(chapterID)))
        if audio.child("tref") == nil {
            audio.children.insert(tref, at: (audio.children.firstIndex { $0.type == "tkhd" } ?? -1) + 1)
        } else {
            Self.replace(&audio, tref)
        }
        moov.children[audioIndex] = audio

        // Nero chapters for players that don't read QuickTime chapter tracks.
        if chapters.count <= 255 {
            var chpl = Data([1, 0, 0, 0, 0, 0, 0, 0, UInt8(chapters.count)])
            for (i, c) in chapters.enumerated() {
                chpl.append(MP4Bytes.be64(UInt64(starts[i]) * 10_000))
                var title = Array(c.title.utf8.prefix(255))
                while !title.isEmpty, String(bytes: title, encoding: .utf8) == nil { title.removeLast() }
                chpl.append(UInt8(title.count))
                chpl.append(contentsOf: title)
            }
            var udta = moov.child("udta") ?? MP4Box("udta", children: [])
            udta.children.removeAll { $0.type == "chpl" }
            udta.children.insert(MP4Box("chpl", payload: chpl), at: 0)
            Self.replace(&moov, udta)
        }
        chapterSamples = samples
    }

    /// Removes chapter tracks the sound track points at, and any `chpl`.
    mutating func removeChapters() {
        var chapterIDs: Set<UInt32> = []
        for i in moov.children.indices where moov.children[i].type == "trak" {
            guard var tref = moov.children[i].child("tref") else { continue }
            for chap in tref.children where chap.type == "chap" {
                let b = [UInt8](chap.payload)
                for k in stride(from: 0, to: b.count - 3, by: 4) { chapterIDs.insert(MP4Bytes.u32(b, k)) }
            }
            tref.children.removeAll { $0.type == "chap" }
            if tref.children.isEmpty {
                moov.children[i].children.removeAll { $0.type == "tref" }
            } else {
                Self.replace(&moov.children[i], tref)
            }
        }
        moov.children.removeAll { box in
            box.type == "trak" && chapterIDs.contains(Self.trackID(box) ?? 0) && Self.handler(box) == "text"
        }
        if var udta = moov.child("udta") {
            udta.children.removeAll { $0.type == "chpl" }
            Self.replace(&moov, udta)
        }
        chapterSamples = nil
    }

    static func chapterTrak(id: UInt32, movieDuration: UInt64, movieScale: UInt32, deltas: [Int], sizes: [Int]) -> MP4Box {
        let mediaDuration = UInt64(deltas.reduce(0, +))
        var tkhd = Data()
        let long = movieDuration > UInt64(UInt32.max)
        tkhd.append(contentsOf: [long ? 1 : 0, 0, 0, 2]) // in movie, not enabled: never shown as text
        tkhd.append(Data(count: long ? 16 : 8))
        tkhd.append(MP4Bytes.be32(id))
        tkhd.append(Data(count: 4))
        tkhd.append(long ? MP4Bytes.be64(movieDuration) : MP4Bytes.be32(UInt32(movieDuration)))
        tkhd.append(Data(count: 8)) // reserved
        tkhd.append(Data(count: 8)) // layer, alternate group, volume, reserved
        for v: UInt32 in [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] { tkhd.append(MP4Bytes.be32(v)) }
        tkhd.append(Data(count: 8)) // width, height

        var mdhd = Data(count: 12)
        mdhd.append(MP4Bytes.be32(1000))
        mdhd.append(MP4Bytes.be32(UInt32(min(mediaDuration, UInt64(UInt32.max)))))
        mdhd.append(contentsOf: [0x55, 0xC4, 0, 0]) // "und"

        var hdlr = Data(count: 8)
        hdlr.append(MP4Bytes.fourCC("text"))
        hdlr.append(Data(count: 12))
        hdlr.append(Data("Chapters\0".utf8))

        // QuickTime needs this undocumented `text` box in `gmhd` for chapter tracks.
        var gmin = Data(count: 4)
        gmin.append(contentsOf: [0, 0x40, 0x80, 0, 0x80, 0, 0x80, 0, 0, 0, 0, 0])
        var gtext = Data([0, 1])
        for v: UInt32 in [0, 0, 0, 1, 0, 0, 0, 0x4000] { gtext.append(MP4Bytes.be32(v)) }
        gtext.append(contentsOf: [0, 0])
        let gmhd = MP4Box("gmhd", children: [MP4Box("gmin", payload: gmin), MP4Box("text", payload: gtext)])

        var dref = Data([0, 0, 0, 0, 0, 0, 0, 1])
        dref.append(MP4Box("url ", payload: Data([0, 0, 0, 1])).encoded)
        let dinf = MP4Box("dinf", children: [MP4Box("dref", payload: dref)])

        // A QuickTime text sample description: display flags, justification, colours, box, font.
        var entry = Data(count: 6)
        entry.append(contentsOf: [0, 1])
        entry.append(Data(count: 4 + 4 + 6 + 8 + 8 + 2 + 2 + 1 + 2 + 6 + 1))
        var stsd = Data([0, 0, 0, 0, 0, 0, 0, 1])
        stsd.append(MP4Box("text", payload: entry).encoded)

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
        let minf = MP4Box("minf", children: [gmhd, dinf, stbl])
        let mdia = MP4Box("mdia", children: [MP4Box("mdhd", payload: mdhd), MP4Box("hdlr", payload: hdlr), minf])
        return MP4Box("trak", children: [MP4Box("tkhd", payload: tkhd), mdia])
    }

    // MARK: Writing

    /// Writes the changed file. Media data is copied as is; chunk offsets after `moov` move by
    /// however much `moov` grew, and the chapter titles go in their own `mdat` right after it.
    public func write(to url: URL) throws {
        let moovBox = top[moovIndex]
        var newMoov = moov
        let firstSize = newMoov.size
        // Samples of tracks added here (chapter titles, subtitles) go in one new `mdat` after `moov`.
        var added = Data()
        var fixedOffsets: [UInt32: Int] = [:]
        let addedStart = moovBox.offset + firstSize + 8
        if let chapterSamples, let chapterID = Self.chapterTrackID(in: newMoov) {
            fixedOffsets[chapterID] = addedStart + added.count
            added.append(chapterSamples)
        }
        for (id, samples) in addedTrackSamples {
            fixedOffsets[id] = addedStart + added.count
            added.append(samples)
        }
        let chapterMdat: Data? = fixedOffsets.isEmpty ? nil : {
            var d = MP4Bytes.be32(UInt32(added.count + 8))
            d.append(MP4Bytes.fourCC("mdat"))
            d.append(added)
            return d
        }()
        let delta = firstSize - moovBox.size + (chapterMdat?.count ?? 0)
        let moovEnd = moovBox.offset + moovBox.size
        for i in newMoov.children.indices where newMoov.children[i].type == "trak" {
            let fixed = Self.trackID(newMoov.children[i]).flatMap { fixedOffsets[$0] }
            try Self.shiftOffsets(&newMoov.children[i], after: moovEnd, by: delta, setTo: fixed)
        }
        let moovData = newMoov.encoded
        guard moovData.count == firstSize else { throw ToolFailure("Couldn't rebuild this file's index.") }

        _ = FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            throw ToolFailure("Couldn't create “\(url.lastPathComponent)”.", suggestion: "Check there's free space on the disk.")
        }
        defer { try? handle.close() }
        for (i, box) in top.enumerated() {
            if i == moovIndex {
                handle.write(moovData)
                if let chapterMdat { handle.write(chapterMdat) }
            } else if box.type == "ftyp", let brand = majorBrand, box.size >= 12 {
                var ftyp = Data(data[(data.startIndex + box.offset)..<(data.startIndex + box.offset + box.size)])
                ftyp.replaceSubrange(8..<12, with: MP4Bytes.fourCC(brand))
                handle.write(ftyp)
            } else {
                var p = box.offset
                let end = box.offset + box.size
                while p < end {
                    let n = min(8 << 20, end - p)
                    handle.write(data[(data.startIndex + p)..<(data.startIndex + p + n)])
                    p += n
                }
            }
        }
    }

    /// The whole changed file in memory (small files and tests).
    public func encoded() throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mp4-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try write(to: url)
        return try Data(contentsOf: url)
    }

    static func chapterTrackID(in moov: MP4Box) -> UInt32? {
        for trak in moov.children where trak.type == "trak" && handler(trak) == "soun" {
            if let chap = trak.find("tref.chap")?.payload, chap.count >= 4 { return MP4Bytes.u32([UInt8](chap), 0) }
        }
        return nil
    }

    private static func shiftOffsets(_ box: inout MP4Box, after moovEnd: Int, by delta: Int, setTo fixed: Int?) throws {
        if box.isContainer {
            for i in box.children.indices { try shiftOffsets(&box.children[i], after: moovEnd, by: delta, setTo: fixed) }
            return
        }
        guard box.type == "stco" || box.type == "co64", box.payload.count >= 8 else { return }
        var b = [UInt8](box.payload)
        let wide = box.type == "co64"
        let count = Int(MP4Bytes.u32(b, 4))
        for k in 0..<count {
            let o = 8 + k * (wide ? 8 : 4)
            guard o + (wide ? 8 : 4) <= b.count else { break }
            let old = wide ? Int(MP4Bytes.u64(b, o)) : Int(MP4Bytes.u32(b, o))
            let new = fixed ?? (old >= moovEnd ? old + delta : old)
            if wide {
                b.replaceSubrange(o..<(o + 8), with: MP4Bytes.be64(UInt64(new)))
            } else {
                guard new <= Int(UInt32.max) else {
                    throw ToolFailure("This file is too large to change its tags or chapters.", suggestion: "Files over 4 GB aren't supported yet.")
                }
                b.replaceSubrange(o..<(o + 4), with: MP4Bytes.be32(UInt32(new)))
            }
        }
        box.payload = Data(b)
    }
}

enum MP4Bytes {
    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
    }

    static func u64(_ b: [UInt8], _ i: Int) -> UInt64 { UInt64(u32(b, i)) << 32 | UInt64(u32(b, i + 4)) }

    static func be32(_ v: UInt32) -> Data { Data([UInt8(v >> 24), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]) }

    static func be64(_ v: UInt64) -> Data {
        var d = be32(UInt32(v >> 32))
        d.append(be32(UInt32(v & 0xFFFF_FFFF)))
        return d
    }

    static func typeString(_ b: [UInt8], _ i: Int) -> String {
        guard i + 4 <= b.count else { return "" }
        return String(b[i..<(i + 4)].map { Character(Unicode.Scalar($0)) })
    }

    static func fourCC(_ s: String) -> Data {
        Data(s.unicodeScalars.prefix(4).map { UInt8(truncatingIfNeeded: $0.value) })
    }
}
