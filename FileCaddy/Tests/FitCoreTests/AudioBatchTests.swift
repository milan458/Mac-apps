import Foundation
import XCTest
@testable import FitCore

// Edit Audio Tags, Ringtone Maker, Text to Speech and Make Audiobook: the plain-Foundation parts
// (ZIP and DEFLATE, ID3, MP4 tags and chapters, documents to speakable chapters).

final class ZipInflateTests: XCTestCase {
    static let pangrams = String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 40)
        + "Pack my box with five dozen liquor jugs! 0123456789"

    func testInflateDynamicFixedAndStoredBlocks() throws {
        let dynamic = try XCTUnwrap(Data(base64Encoded: "7cvbFYIwEEXRVi4NuEQRtAs/aIBHSIKQkYTwqp6pgzXfZ5/SKEzRNj/UnlaHjjb0cfwH0KI8Zs5DdexoSd9QChYsWLBgwdfC34rduKNmtNrZoLOL4nQoh8FOkTy/OiS4p49n9sqL9+cE"))
        XCTAssertEqual(String(decoding: try Inflate.inflate([UInt8](dynamic)), as: UTF8.self), Self.pangrams)
        let fixed = try XCTUnwrap(Data(base64Encoded: "y0jNyclXyEAiy/OLclIA"))
        XCTAssertEqual(String(decoding: try Inflate.inflate([UInt8](fixed)), as: UTF8.self), "hello hello hello world")
        let stored = try XCTUnwrap(Data(base64Encoded: "AQMA/P9hYmM="))
        XCTAssertEqual(try Inflate.inflate([UInt8](stored)), Array("abc".utf8))
        XCTAssertThrowsError(try Inflate.inflate([UInt8](dynamic.prefix(20))))
    }

    func testReadsADeflatedZipMadeElsewhere() throws {
        // Python's zipfile: "mimetype" stored, one deflated XHTML file.
        let data = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAAAA1VhV1vYassFAAAABQAAAAIAAAAbWltZXR5cGVhcHBsaWNhdGlvbi9lcHViK3ppcFBLAwQUAAAACAANVYVdAB3bqDkAAACFAgAADwAAAE9FQlBTL2NoMS54aHRtbLPJKMnNsbNJyk+ptLPJMLTzz0u10QfSNgV24flFKcUKGalFqXoKo+xRNrXYNvoFdjb6kBSnD05+AFBLAQIUAxQAAAAAAA1VhV1vYassFAAAABQAAAAIAAAAAAAAAAAAAACAAQAAAABtaW1ldHlwZVBLAQIUAxQAAAAIAA1VhV0AHduoOQAAAIUCAAAPAAAAAAAAAAAAAACAAToAAABPRUJQUy9jaDEueGh0bWxQSwUGAAAAAAIAAgBzAAAAoAAAAAAA"))
        let zip = try ZipArchive(data: data)
        XCTAssertEqual(zip.entries.map(\.path), ["mimetype", "OEBPS/ch1.xhtml"])
        XCTAssertEqual(try zip.text("mimetype"), "application/epub+zip")
        let html = try zip.text("OEBPS/ch1.xhtml")
        XCTAssertTrue(html.hasPrefix("<html><body><h1>One</h1><p>Words here. "), html)
        XCTAssertTrue(html.hasSuffix("</p></body></html>"))
    }

    func testStoredZipRoundTripsAndChecksCRC() throws {
        let files = [("a.txt", Data("first".utf8)), ("dir/b.xml", Data("<b>ü</b>".utf8))]
        var data = ZipArchive.stored(files.map { (path: $0.0, data: $0.1) })
        let zip = try ZipArchive(data: data)
        XCTAssertEqual(try zip.read("dir/b.xml"), files[1].1)
        XCTAssertEqual(try zip.read("A.TXT"), files[0].1, "names match without case as a fallback")
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        // Damage the first file's bytes: the CRC check catches it.
        let at = try XCTUnwrap(data.range(of: Data("first".utf8))).lowerBound
        data[at] = UInt8(ascii: "F")
        XCTAssertThrowsError(try ZipArchive(data: data).read("a.txt"))
        XCTAssertThrowsError(try ZipArchive(data: Data("not a zip at all, just words".utf8)))
    }
}

final class ID3TagTests: XCTestCase {
    /// MPEG-1 Layer III frames of silence (128 kbps, 44.1 kHz): a real, playable MP3.
    static func silentMP3(frames: Int = 40) -> Data {
        var d = Data()
        for _ in 0..<frames {
            d.append(contentsOf: [0xFF, 0xFB, 0x90, 0x00])
            d.append(Data(count: 413))
        }
        return d
    }

    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4, 5])

    func testWritesTagsToAnUntaggedMP3() throws {
        var changes = AudioTagChanges()
        changes.title = "Song"
        changes.artist = "Artist"
        changes.album = "Album"
        changes.year = "2024"
        changes.track = 3
        changes.trackTotal = 12
        changes.genre = "Pop"
        changes.comment = "Nice"
        changes.artwork = AudioTags.Artwork(data: Self.png, mimeType: "image/png")
        let audio = Self.silentMP3()
        let (out, tags) = try ID3Tag.rewrite(mp3: audio, changes: changes)
        XCTAssertTrue(out.starts(with: Data("ID3".utf8)))
        XCTAssertEqual(out[3], 3, "writes ID3v2.3 by default")
        XCTAssertTrue(out.suffix(audio.count) == audio, "audio is untouched")
        let read = ID3Tag.tags(ofMP3: out)
        XCTAssertEqual(read, tags)
        XCTAssertEqual(read.title, "Song")
        XCTAssertEqual(read.artist, "Artist")
        XCTAssertEqual(read.album, "Album")
        XCTAssertEqual(read.year, "2024")
        XCTAssertEqual(read.track, 3)
        XCTAssertEqual(read.trackTotal, 12)
        XCTAssertEqual(read.genre, "Pop")
        XCTAssertEqual(read.comment, "Nice")
        XCTAssertEqual(read.artwork, AudioTags.Artwork(data: Self.png, mimeType: "image/png"))
        XCTAssertEqual(ID3Tag.read(out).audioStart, out.count - audio.count)
    }

    func testKeepsOtherFramesAndChangesOnlyWhatsAsked() throws {
        var first = AudioTagChanges()
        first.title = "Old title"
        first.album = "Kept album"
        var (data, _) = try ID3Tag.rewrite(mp3: Self.silentMP3(), changes: first)
        // A frame FileCaddy doesn't know, added by hand, survives the next edit.
        var tag = try XCTUnwrap(ID3Tag.read(data).tag)
        tag.frames.append(ID3Tag.Frame(id: "TBPM", payload: Data([0]) + Data("120".utf8)))
        data = tag.encoded() + Self.silentMP3()

        var second = AudioTagChanges()
        second.title = "Ünïcode tïtle ✓"
        let (out, tags) = try ID3Tag.rewrite(mp3: data, changes: second)
        XCTAssertEqual(tags.title, "Ünïcode tïtle ✓")
        XCTAssertEqual(tags.album, "Kept album")
        let reread = try XCTUnwrap(ID3Tag.read(out).tag)
        XCTAssertEqual(reread.text("TBPM"), "120")
        XCTAssertEqual(reread.frames.filter { $0.id == "TIT2" }.count, 1)
        // Not Latin 1, so v2.3 stores it as UTF-16 with a byte-order mark.
        XCTAssertEqual(reread.frames.first { $0.id == "TIT2" }?.payload.first, 1)

        var clear = AudioTagChanges()
        clear.album = ""
        clear.removeArtwork = true
        XCTAssertNil(try ID3Tag.rewrite(mp3: out, changes: clear).tags.album)
    }

    func testReadsVersion24AndKeepsIt() throws {
        // A 2.4 tag with a UTF-8 title, a TDRC date and syncsafe sizes.
        func frame(_ id: String, _ text: String) -> Data {
            let body = Data([3]) + Data(text.utf8)
            return Data(id.utf8) + ID3Tag.syncsafeBytes(body.count) + Data([0, 0]) + body
        }
        let frames = frame("TIT2", "Grüße") + frame("TDRC", "2019-05-01") + frame("TRCK", "7")
        let tag = Data([0x49, 0x44, 0x33, 4, 0, 0]) + ID3Tag.syncsafeBytes(frames.count + 20) + frames + Data(count: 20)
        let mp3 = tag + Self.silentMP3()
        let tags = ID3Tag.tags(ofMP3: mp3)
        XCTAssertEqual(tags.title, "Grüße")
        XCTAssertEqual(tags.year, "2019")
        XCTAssertEqual(tags.track, 7)

        var changes = AudioTagChanges()
        changes.year = "2020"
        let (out, after) = try ID3Tag.rewrite(mp3: mp3, changes: changes)
        XCTAssertEqual(out[3], 4)
        XCTAssertEqual(after.year, "2020")
        XCTAssertEqual(after.title, "Grüße")
        XCTAssertNil(ID3Tag.read(out).tag?.text("TYER"))
    }

    func testReadsVersion22AndUnsynchronisation() throws {
        // ID3v2.2: three-letter frame ids and three-byte sizes, converted to 2.3 on read.
        let body = Data("TT2".utf8) + Data([0, 0, 6, 0]) + Data("Title".utf8) + Data("TP1".utf8) + Data([0, 0, 3, 0]) + Data("Me".utf8)
        let v22 = Data([0x49, 0x44, 0x33, 2, 0, 0]) + ID3Tag.syncsafeBytes(body.count) + body + Self.silentMP3()
        let tags = ID3Tag.tags(ofMP3: v22)
        XCTAssertEqual(tags.title, "Title")
        XCTAssertEqual(tags.artist, "Me")
        XCTAssertEqual(ID3Tag.read(v22).tag?.version, 3)

        XCTAssertEqual(ID3Tag.undoUnsync([0xFF, 0x00, 0xE0, 0x41, 0xFF, 0x00, 0x00]), [0xFF, 0xE0, 0x41, 0xFF, 0x00])
        XCTAssertEqual(ID3Tag.genreName("(13)"), "Pop")
        XCTAssertEqual(ID3Tag.genreName("17"), "Rock")
        XCTAssertEqual(ID3Tag.genreName("(4)Disco Funk"), "Disco Funk")
        XCTAssertEqual(ID3Tag.genreName("Synthwave"), "Synthwave")
    }

    func testUpdatesAnID3v1TagAndRefusesNonMP3() throws {
        var v1 = Data("TAG".utf8) + Data(count: 125)
        v1[127] = 17
        let mp3 = Self.silentMP3() + v1
        var changes = AudioTagChanges()
        changes.title = "Short"
        changes.track = 5
        let (out, _) = try ID3Tag.rewrite(mp3: mp3, changes: changes)
        let tail = [UInt8](out.suffix(128))
        XCTAssertEqual(Array(tail[0..<3]), Array("TAG".utf8))
        XCTAssertEqual(String(decoding: tail[3..<8], as: UTF8.self), "Short")
        XCTAssertEqual(tail[126], 5)
        XCTAssertEqual(tail[127], 17, "genre byte kept")
        XCTAssertThrowsError(try ID3Tag.rewrite(mp3: Data(repeating: 0x41, count: 2000), changes: changes))
    }

    func testTrackNumbersAndTitlesFromFileNames() {
        XCTAssertEqual(AudioTagChanges.trackNumber(fromFileName: "03 - Song.mp3"), 3)
        XCTAssertEqual(AudioTagChanges.trackNumber(fromFileName: "Track 12.m4a"), 12)
        XCTAssertEqual(AudioTagChanges.trackNumber(fromFileName: "Disc 1 - 07 Tune.mp3"), 7)
        XCTAssertNil(AudioTagChanges.trackNumber(fromFileName: "Song.mp3"))
        XCTAssertNil(AudioTagChanges.trackNumber(fromFileName: "2024 Mix.mp3"))
        XCTAssertEqual(AudioTagChanges.title(fromFileName: "03 - Song Name.mp3"), "Song Name")
        XCTAssertEqual(AudioTagChanges.title(fromFileName: "05. Other_Song.mp3"), "Other Song")
        XCTAssertEqual(AudioTagChanges.title(fromFileName: "Plain.mp3"), "Plain")
    }
}

final class MP4FileTests: XCTestCase {
    static let audioBytes = Data("AUDIODATA".utf8)

    static func box(_ type: String, _ payload: Data) -> Data { MP4Box(type, payload: payload).encoded }
    static func container(_ type: String, _ children: [Data]) -> Data {
        var body = Data()
        children.forEach { body.append($0) }
        return box(type, body)
    }
    static func be32(_ v: UInt32) -> Data { MP4Bytes.be32(v) }

    /// A tiny but well-formed M4A: one sound track whose single sample is `audioBytes`.
    static func m4a(moovFirst: Bool) -> Data {
        let ftyp = box("ftyp", Data("M4A ".utf8) + Data(count: 4) + Data("M4A mp42isom".utf8))
        func moov(offset: UInt32) -> Data {
            var mvhd = Data(count: 100)
            mvhd.replaceSubrange(12..<16, with: be32(1000))
            mvhd.replaceSubrange(16..<20, with: be32(10_000))
            mvhd.replaceSubrange(96..<100, with: be32(2))
            var tkhd = Data(count: 84)
            tkhd[3] = 3
            tkhd.replaceSubrange(12..<16, with: be32(1))
            var mdhd = Data(count: 24)
            mdhd.replaceSubrange(12..<16, with: be32(44_100))
            mdhd.replaceSubrange(16..<20, with: be32(441_000))
            let hdlr = Data(count: 8) + Data("soun".utf8) + Data(count: 13)
            let stbl = container("stbl", [
                box("stsd", Data(count: 8)),
                box("stts", Data(count: 4) + be32(1) + be32(1) + be32(441_000)),
                box("stsc", Data(count: 4) + be32(1) + be32(1) + be32(1) + be32(1)),
                box("stsz", Data(count: 4) + be32(UInt32(audioBytes.count)) + be32(1)),
                box("stco", Data(count: 4) + be32(1) + be32(offset)),
            ])
            let minf = container("minf", [box("smhd", Data(count: 8)), stbl])
            let mdia = container("mdia", [box("mdhd", mdhd), box("hdlr", hdlr), minf])
            return container("moov", [box("mvhd", mvhd), container("trak", [box("tkhd", tkhd), mdia])])
        }
        let mdat = box("mdat", audioBytes)
        let moovSize = moov(offset: 0).count
        if moovFirst {
            return ftyp + moov(offset: UInt32(ftyp.count + moovSize + 8)) + mdat
        }
        return ftyp + mdat + moov(offset: UInt32(ftyp.count + 8))
    }

    /// The bytes the sound track's first chunk offset points at.
    static func firstSample(_ data: Data) throws -> Data {
        let file = try MP4File(data: data)
        let trak = try XCTUnwrap(file.moov.children.first { $0.type == "trak" && MP4File.handler($0) == "soun" })
        let (offset, size) = try XCTUnwrap(MP4File.sampleOffsets(try XCTUnwrap(trak.find("mdia.minf.stbl"))).first)
        return data[offset..<(offset + size)]
    }

    func testTagsAndChaptersRoundTripInBothLayouts() throws {
        for moovFirst in [true, false] {
            let original = Self.m4a(moovFirst: moovFirst)
            XCTAssertEqual(try Self.firstSample(original), Self.audioBytes)
            var file = try MP4File(data: original)
            XCTAssertEqual(file.duration, 10, accuracy: 0.001)
            XCTAssertEqual(file.tags, AudioTags())

            var changes = AudioTagChanges()
            changes.title = "Café ©"
            changes.artist = "Writer"
            changes.album = "Book"
            changes.year = "2025"
            changes.track = 2
            changes.trackTotal = 9
            changes.artwork = AudioTags.Artwork(data: ID3TagTests.png, mimeType: "image/png")
            file.apply(changes)
            try file.setChapters([.init(title: "Opening", start: 0.2), .init(title: "Middle", start: 4), .init(title: "Ünïcode end", start: 8.5),
                                  .init(title: "Past the end", start: 12)])
            file.markAsAudiobook()
            let out = try file.encoded()

            XCTAssertEqual(try Self.firstSample(out), Self.audioBytes, "chunk offsets follow the moved media (moov first: \(moovFirst))")
            let reread = try MP4File(data: out)
            XCTAssertEqual(reread.majorBrand, "M4B ")
            let tags = reread.tags
            XCTAssertEqual(tags.title, "Café ©")
            XCTAssertEqual(tags.artist, "Writer")
            XCTAssertEqual(tags.album, "Book")
            XCTAssertEqual(tags.year, "2025")
            XCTAssertEqual(tags.track, 2)
            XCTAssertEqual(tags.trackTotal, 9)
            XCTAssertEqual(tags.artwork?.mimeType, "image/png")
            XCTAssertEqual(MP4File.dataValue(reread.moov.find("udta.meta.ilst.stik"))?.value, Data([2]))
            XCTAssertEqual(reread.chapters.map(\.title), ["Opening", "Middle", "Ünïcode end"])
            XCTAssertEqual(reread.chapters.map(\.start), [0, 4, 8.5])
            XCTAssertEqual(reread.moov.children.filter { $0.type == "trak" }.count, 2)

            // Doing it again replaces the chapters instead of adding a second chapter track.
            var again = reread
            try again.setChapters([.init(title: "Only", start: 0)])
            let twice = try MP4File(data: try again.encoded())
            XCTAssertEqual(twice.chapters, [.init(title: "Only", start: 0)])
            XCTAssertEqual(twice.moov.children.filter { $0.type == "trak" }.count, 2)
            XCTAssertEqual(twice.tags.title, "Café ©")
            XCTAssertEqual(try Self.firstSample(try again.encoded()), Self.audioBytes)
        }
    }

    func testClearingTagsAndRefusingOtherFiles() throws {
        var file = try MP4File(data: Self.m4a(moovFirst: true))
        var set = AudioTagChanges()
        set.title = "T"
        set.genre = "Jazz"
        file.apply(set)
        var clear = AudioTagChanges()
        clear.title = ""
        file.apply(clear)
        let out = try MP4File(data: try file.encoded())
        XCTAssertNil(out.tags.title)
        XCTAssertEqual(out.tags.genre, "Jazz")
        XCTAssertThrowsError(try MP4File(data: Data("ID3 this is an mp3 really".utf8)))
    }
}

final class SpokenDocumentTests: XCTestCase {
    func testMarkdownChaptersAtTheRepeatedHeadingLevel() {
        let md = """
        ---
        title: "My Book"
        ---
        # My Book

        Some opening words with **bold**, a [link](https://example.com) and `code`.

        ## Chapter One

        First paragraph
        continues here.

        ### A smaller heading

        - item one
        - item two

        ```
        let code = "skipped"
        ```

        ## Chapter Two

        | Name | Age |
        |------|-----|
        | Ann  | 30  |

        Last words. ![picture](a.png)
        """
        let doc = SpokenText.document(SpokenText.blocks(markdown: md), fallbackTitle: "file")
        XCTAssertEqual(doc.title, "My Book")
        XCTAssertEqual(doc.chapters.map(\.title), ["Introduction", "Chapter One", "Chapter Two"])
        XCTAssertEqual(doc.chapters[0].text, "Some opening words with bold, a link and code.")
        XCTAssertEqual(doc.chapters[1].text, "First paragraph continues here.\n\nA smaller heading\n\nitem one\n\nitem two")
        XCTAssertEqual(doc.chapters[2].text, "Name, Age\n\nAnn, 30\n\nLast words.")
    }

    func testPlainTextChapterHeadingsAndOneParagraphPerLine() {
        let text = "Title page words\n\nChapter 1\n\nIt was a dark\nand stormy night.\n\nCHAPTER 2: The End\n\nDone."
        let doc = SpokenText.document(SpokenText.blocks(plainText: text), fallbackTitle: "story")
        XCTAssertEqual(doc.title, "story")
        XCTAssertEqual(doc.chapters.map(\.title), ["Introduction", "Chapter 1", "CHAPTER 2: The End"])
        XCTAssertEqual(doc.chapters[1].text, "It was a dark and stormy night.")

        let lines = SpokenText.blocks(plainText: "One line.\nAnother line.\nA third.")
        XCTAssertEqual(lines, [.paragraph("One line."), .paragraph("Another line."), .paragraph("A third.")])
        let single = SpokenText.document(lines, fallbackTitle: "notes")
        XCTAssertEqual(single.chapters.map(\.title), ["notes"])
        XCTAssertFalse(SpokenText.isPlainHeading("Chapter and verse were quoted at length by everyone in the room, all evening long"))
    }

    func testHTMLHeadingsAndSkippedParts() {
        let html = "<html><head><title>x</title><style>p{}</style></head><body><nav>Menu</nav><h1>Big</h1><div>Loose <b>text</b><p>Para one.</p></div><h2>Sub</h2><ul><li>A</li><li>B</li></ul><script>var a</script></body></html>"
        XCTAssertEqual(SpokenText.blocks(html: html), [
            .heading(level: 1, text: "Big"), .paragraph("Loose text"), .paragraph("Para one."), .heading(level: 2, text: "Sub"),
            .paragraph("A"), .paragraph("B"),
        ])
    }

    func testWordDocumentHeadingsTitleAndAuthor() throws {
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
        <w:p><w:pPr><w:pStyle w:val="Title"/></w:pPr><w:r><w:t>The Report</w:t></w:r></w:p>
        <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Summary</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve">Sales went </w:t></w:r><w:r><w:rPr><w:b/></w:rPr><w:t>up</w:t></w:r><w:r><w:tab/><w:t>a lot.</w:t></w:r><w:del><w:r><w:delText>gone</w:delText></w:r></w:del></w:p>
        <w:p><w:pPr><w:pStyle w:val="Kop1"/></w:pPr><w:r><w:t>Details</w:t></w:r></w:p>
        <w:p><w:r><w:t>More &amp; more.</w:t></w:r></w:p>
        </w:body></w:document>
        """
        let styles = """
        <w:styles xmlns:w="x"><w:style w:type="paragraph" w:styleId="Kop1"><w:name w:val="heading 1"/></w:style>
        <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style></w:styles>
        """
        let core = "<cp:coreProperties xmlns:dc=\"d\"><dc:title></dc:title><dc:creator>Sam Writer</dc:creator></cp:coreProperties>"
        let data = ZipArchive.stored([("[Content_Types].xml", Data("<Types/>".utf8)), ("word/document.xml", Data(document.utf8)),
                                      ("word/styles.xml", Data(styles.utf8)), ("docProps/core.xml", Data(core.utf8))])
        let doc = try SpokenText.docx(data, fallbackTitle: "report")
        XCTAssertEqual(doc.title, "The Report")
        XCTAssertEqual(doc.author, "Sam Writer")
        XCTAssertEqual(doc.chapters, [.init(title: "Summary", text: "Sales went up a lot."), .init(title: "Details", text: "More & more.")])
        XCTAssertThrowsError(try SpokenText.docx(ZipArchive.stored([("x.txt", Data("x".utf8))]), fallbackTitle: "x"))
    }

    static func epub(drm: Bool = false) -> Data {
        let container = "<container><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"
        let opf = """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:title>A Small Book</dc:title><dc:creator>Jo Author</dc:creator><meta name="cover" content="cov"/></metadata>
        <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        <item id="cov" href="images/cover.png" media-type="image/png"/>
        <item id="c0" href="Text/cover.xhtml" media-type="application/xhtml+xml"/>
        <item id="c1" href="Text/ch%201.xhtml" media-type="application/xhtml+xml"/>
        <item id="c2" href="Text/ch2.xhtml" media-type="application/xhtml+xml"/></manifest>
        <spine><itemref idref="c0"/><itemref idref="c1"/><itemref idref="c2"/></spine></package>
        """
        let nav = "<html><body><nav epub:type=\"toc\"><ol><li><a href=\"Text/ch%201.xhtml\">The Beginning</a></li><li><a href=\"Text/ch2.xhtml#x\">Second</a></li></ol></nav></body></html>"
        let cover = "<html><body><img src=\"../images/cover.png\"/></body></html>"
        let ch1 = "<?xml version=\"1.0\"?><html><head><title>t</title></head><body><h1>The Beginning</h1><p>Once upon a time.</p><p>The end of one.</p></body></html>"
        let ch2 = "<html><body><h2>Chapter Two</h2><p>Then <i>more</i> happened.</p></body></html>"
        var files: [(path: String, data: Data)] = [
            ("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data(container.utf8)),
            ("OEBPS/content.opf", Data(opf.utf8)), ("OEBPS/nav.xhtml", Data(nav.utf8)), ("OEBPS/images/cover.png", ID3TagTests.png),
            ("OEBPS/Text/cover.xhtml", Data(cover.utf8)), ("OEBPS/Text/ch 1.xhtml", Data(ch1.utf8)), ("OEBPS/Text/ch2.xhtml", Data(ch2.utf8)),
        ]
        if drm {
            files.append(("META-INF/encryption.xml", Data("<encryption><EncryptedData><CipherData><CipherReference URI=\"OEBPS/Text/ch2.xhtml\"/></CipherData></EncryptedData></encryption>".utf8)))
        }
        return ZipArchive.stored(files)
    }

    func testEPUBChaptersFromTheTableOfContents() throws {
        let doc = try SpokenText.epub(Self.epub(), fallbackTitle: "book")
        XCTAssertEqual(doc.title, "A Small Book")
        XCTAssertEqual(doc.author, "Jo Author")
        XCTAssertEqual(doc.cover?.mimeType, "image/png")
        XCTAssertEqual(doc.chapters, [
            .init(title: "The Beginning", text: "Once upon a time.\n\nThe end of one."),
            .init(title: "Second", text: "Chapter Two\n\nThen more happened."),
        ])
        XCTAssertThrowsError(try SpokenText.epub(Self.epub(drm: true), fallbackTitle: "book")) { error in
            XCTAssertTrue((error as? ToolFailure)?.message.contains("DRM") ?? false, "\(error)")
        }
    }

    func testPDFTextIsReflowed() {
        let page = """
        Chapter 3
        This is a long printed line of text that wraps at the
        edge of the page and contin-
        ues on the next one.
        Short end.
        12
        A new paragraph starts here and it is also quite a long line.
        """
        XCTAssertEqual(SpokenText.reflow(pdfText: page), [
            .heading(level: 1, text: "Chapter 3"),
            .paragraph("This is a long printed line of text that wraps at the edge of the page and continues on the next one."),
            .paragraph("Short end."),
            .paragraph("A new paragraph starts here and it is also quite a long line."),
        ])
    }

    func testPiecesAndSplitting() {
        let doc = SpokenDocument(title: "T", chapters: [.init(title: "One", text: "Hello there.\n\nSecond paragraph."), .init(title: "Two", text: "End.")])
        XCTAssertEqual(SpokenText.pieces(doc, chapterTitles: true), [
            .chapter(0), .text("One"), .pause(0.8), .text("Hello there."), .pause(0.35), .text("Second paragraph."),
            .chapter(1), .pause(1.2), .text("Two"), .pause(0.8), .text("End."),
        ])
        XCTAssertEqual(SpokenText.pieces(doc, chapterTitles: false).filter { if case .text = $0 { return true }; return false }.count, 3)

        let long = (1...30).map { "Sentence number \($0) is here." }.joined(separator: " ")
        let parts = SpokenText.split(long, maxLength: 100)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 100 }, "\(parts)")
        XCTAssertEqual(parts.joined(separator: " "), long)
        let noStops = String(repeating: "word ", count: 100)
        XCTAssertTrue(SpokenText.split(noStops, maxLength: 50).allSatisfy { $0.count <= 50 })
        XCTAssertEqual(SpokenText.split(String(repeating: "x", count: 120), maxLength: 50).joined(), String(repeating: "x", count: 120))
    }

    func testRingtoneSectionFindsTheLoudestStretch() {
        let levels = [0.1, 0.1, 0.2, 0.9, 0.9, 0.8, 0.2, 0.1]
        XCTAssertEqual(RingtonePlan.liveliestStart(levels: levels, length: 3), 3)
        XCTAssertEqual(RingtonePlan.liveliestStart(levels: [0.5, 0.5, 0.5], length: 5), 0)
        let auto = RingtonePlan.section(start: nil, seconds: 3, duration: 8, levels: levels)
        XCTAssertEqual(auto.start, 3)
        XCTAssertEqual(auto.length, 3)
        let clamped = RingtonePlan.section(start: 100, seconds: 60, duration: 50)
        XCTAssertEqual(clamped.length, 40)
        XCTAssertEqual(clamped.start, 10)
        let short = RingtonePlan.section(start: 0, seconds: 30, duration: 12)
        XCTAssertEqual(short.length, 12)
    }
}
