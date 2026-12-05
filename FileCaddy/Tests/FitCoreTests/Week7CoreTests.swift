import Foundation
import XCTest
@testable import FitCore

/// A minimal MP4 written in code: ftyp, a 10-second movie with one video track whose single
/// chunk of "picture" bytes sits in an mdat before or after moov.
enum MP4Fixtures {
    static func box(_ type: String, _ payload: Data) -> Data { MP4Box(type, payload: payload).encoded }

    static func movie(moovFirst: Bool, width: Int = 1280, height: Int = 720) throws -> (Data, Data) {
        let picture = Data((0..<4000).map { UInt8($0 % 251) })
        func moov(chunkOffset: UInt32) -> MP4Box {
            var mvhd = Data(count: 12)
            mvhd.append(MP4Bytes.be32(1000))      // timescale
            mvhd.append(MP4Bytes.be32(10_000))    // 10 s
            mvhd.append(MP4Bytes.be32(0x0001_0000)); mvhd.append(contentsOf: [1, 0]); mvhd.append(Data(count: 10))
            for v: UInt32 in [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] { mvhd.append(MP4Bytes.be32(v)) }
            mvhd.append(Data(count: 24))
            mvhd.append(MP4Bytes.be32(2))         // next track ID
            var tkhd = Data([0, 0, 0, 3]) + Data(count: 8)
            tkhd.append(MP4Bytes.be32(1)); tkhd.append(Data(count: 4)); tkhd.append(MP4Bytes.be32(10_000)); tkhd.append(Data(count: 16))
            for v: UInt32 in [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] { tkhd.append(MP4Bytes.be32(v)) }
            tkhd.append(MP4Bytes.be32(UInt32(width) << 16)); tkhd.append(MP4Bytes.be32(UInt32(height) << 16))
            var mdhd = Data(count: 12); mdhd.append(MP4Bytes.be32(1000)); mdhd.append(MP4Bytes.be32(10_000)); mdhd.append(contentsOf: [0x55, 0xC4, 0, 0])
            var hdlr = Data(count: 8); hdlr.append(MP4Bytes.fourCC("vide")); hdlr.append(Data(count: 13))
            var stco = Data(count: 4); stco.append(MP4Bytes.be32(1)); stco.append(MP4Bytes.be32(chunkOffset))
            var stsz = Data(count: 4); stsz.append(MP4Bytes.be32(UInt32(picture.count))); stsz.append(MP4Bytes.be32(1))
            var stsc = Data(count: 4); stsc.append(MP4Bytes.be32(1)); stsc.append(MP4Bytes.be32(1)); stsc.append(MP4Bytes.be32(1)); stsc.append(MP4Bytes.be32(1))
            var stts = Data(count: 4); stts.append(MP4Bytes.be32(1)); stts.append(MP4Bytes.be32(1)); stts.append(MP4Bytes.be32(10_000))
            let stbl = MP4Box("stbl", children: [MP4Box("stts", payload: stts), MP4Box("stsc", payload: stsc), MP4Box("stsz", payload: stsz), MP4Box("stco", payload: stco)])
            let mdia = MP4Box("mdia", children: [MP4Box("mdhd", payload: mdhd), MP4Box("hdlr", payload: hdlr), MP4Box("minf", children: [stbl])])
            return MP4Box("moov", children: [MP4Box("mvhd", payload: mvhd), MP4Box("trak", children: [MP4Box("tkhd", payload: tkhd), mdia])])
        }
        var ftypPayload = MP4Bytes.fourCC("isom"); ftypPayload.append(Data(count: 4)); ftypPayload.append(MP4Bytes.fourCC("isom"))
        let ftyp = box("ftyp", ftypPayload)
        let mdat = box("mdat", picture)
        if moovFirst {
            let size = moov(chunkOffset: 0).size
            return (ftyp + moov(chunkOffset: UInt32(ftyp.count + size + 8)).encoded + mdat, picture)
        }
        return (ftyp + mdat + moov(chunkOffset: UInt32(ftyp.count + 8)).encoded, picture)
    }
}

final class Week7CoreTests: XCTestCase {
    // MARK: Add Subtitle Track

    func testTimedTextSamplesFillGapsAndMergeOverlaps() {
        let cues = [
            SubtitleCue(start: 1, end: 2, text: "<i>Hello</i>"),
            SubtitleCue(start: 1.5, end: 3, text: "{\\an8}World"),
            SubtitleCue(start: 5, end: 6, text: "Line one\nLine two"),
            SubtitleCue(start: 9, end: 12, text: "Late"),
        ]
        let s = TimedTextSamples.samples(for: cues, limit: 10)
        XCTAssertEqual(s.map(\.text), ["", "Hello", "Hello\nWorld", "World", "", "Line one\nLine two", "", "Late"])
        XCTAssertEqual(s.map(\.start), [0, 1000, 1500, 2000, 3000, 5000, 6000, 9000])
        XCTAssertEqual(s.last?.duration, 1000) // clipped at the movie's end
        // Contiguous: each sample starts where the last ended.
        for k in 1..<s.count { XCTAssertEqual(s[k].start, s[k - 1].start + s[k - 1].duration) }
    }

    func testLanguageFromFileNames() {
        XCTAssertEqual(SubtitleLanguage.fromFileName("Movie.fr.srt").language, "fr")
        XCTAssertEqual(SubtitleLanguage.fromFileName("Movie.pt-br.srt").language, "pt-BR")
        XCTAssertEqual(SubtitleLanguage.fromFileName("Movie.en.forced.srt").language, "en")
        XCTAssertTrue(SubtitleLanguage.fromFileName("Movie.en.forced.srt").forced)
        XCTAssertEqual(SubtitleLanguage.fromFileName("Movie.English.srt").language, "en")
        XCTAssertEqual(SubtitleLanguage.fromFileName("Movie.en.hi.srt").language, "en")
        XCTAssertNil(SubtitleLanguage.fromFileName("Movie.srt").language)
        XCTAssertNil(SubtitleLanguage.fromFileName("Paris.srt", videoName: "Paris.mov").language)
        XCTAssertEqual(SubtitleLanguage.fromFileName("Paris.de.vtt", videoName: "Paris.mov").language, "de")
        XCTAssertEqual(SubtitleLanguage.isoCode("fr"), "fra")
        XCTAssertEqual(SubtitleLanguage.isoCode("pt-BR"), "por")
        XCTAssertEqual(SubtitleLanguage.packed("eng"), [0x15, 0xC7])
        XCTAssertEqual(SubtitleLanguage.unpacked(0x15, 0xC7), "eng")
        XCTAssertNil(SubtitleLanguage.unpacked(0x55, 0xC4))
    }

    func testSubtitleTracksAreAddedWithoutTouchingThePicture() throws {
        for moovFirst in [true, false] {
            let (bytes, picture) = try MP4Fixtures.movie(moovFirst: moovFirst)
            var file = try MP4File(data: bytes)
            XCTAssertEqual(file.videoSize.width, 1280)
            XCTAssertEqual(file.subtitleTracks.count, 0)
            try file.addSubtitleTracks([
                SubtitleTrackSpec(cues: [SubtitleCue(start: 1, end: 2.5, text: "Bonjour"), SubtitleCue(start: 4, end: 5, text: "Au revoir")],
                                  language: "fr", isDefault: true),
                SubtitleTrackSpec(cues: [SubtitleCue(start: 0, end: 3, text: "Hello"), SubtitleCue(start: 20, end: 21, text: "after the end")],
                                  language: "pt-BR"),
            ])
            let out = try MP4File(data: try file.encoded())
            let tracks = out.subtitleTracks
            XCTAssertEqual(tracks.count, 2)
            XCTAssertEqual(tracks[0].languageCode, "fra")
            XCTAssertTrue(tracks[0].isEnabled)
            XCTAssertEqual(tracks[0].cues.map(\.text), ["Bonjour", "Au revoir"])
            XCTAssertEqual(tracks[0].cues[0].start, 1, accuracy: 0.001)
            XCTAssertEqual(tracks[0].cues[0].end, 2.5, accuracy: 0.001)
            XCTAssertEqual(tracks[1].languageCode, "por")
            XCTAssertEqual(tracks[1].extendedLanguage, "pt-BR")
            XCTAssertFalse(tracks[1].isEnabled)
            XCTAssertEqual(tracks[1].cues.map(\.text), ["Hello"], "cues after the video ends are left out")
            // Same alternate group, new track IDs, and the picture's chunk still points at its bytes.
            let video = try XCTUnwrap(out.traks.first { MP4File.handler($0) == "vide" })
            let stbl = try XCTUnwrap(video.find("mdia.minf.stbl"))
            let (offset, size) = try XCTUnwrap(MP4File.sampleOffsets(stbl).first)
            XCTAssertEqual(out.bytes(at: offset, count: size).map { Data($0) }, picture)
            XCTAssertEqual(Set(tracks.map(\.trackID)).count, 2)
            XCTAssertFalse(tracks.map(\.trackID).contains(1))
            // Every subtitle sample is readable the way Extract Subtitles reads them.
            for trak in out.traks where MP4File.handler(trak) == "sbtl" {
                let s = try XCTUnwrap(trak.find("mdia.minf.stbl"))
                for (o, n) in MP4File.sampleOffsets(s) {
                    XCTAssertNotNil(EmbeddedSubtitles.timedText(try XCTUnwrap(out.bytes(at: o, count: n))))
                }
                let stsd = [UInt8](try XCTUnwrap(s.child("stsd")).payload)
                XCTAssertEqual(MP4Bytes.typeString(stsd, 12), "tx3g")
            }
        }
    }

    func testExistingSubtitleTracksCanBeReplaced() throws {
        var file = try MP4File(data: try MP4Fixtures.movie(moovFirst: true).0)
        try file.addSubtitleTracks([SubtitleTrackSpec(cues: [SubtitleCue(start: 1, end: 2, text: "Old")], language: "en")])
        var again = try MP4File(data: try file.encoded())
        XCTAssertEqual(again.removeSubtitleTracks(), 1)
        try again.addSubtitleTracks([SubtitleTrackSpec(cues: [SubtitleCue(start: 1, end: 2, text: "New")], language: "de")])
        let out = try MP4File(data: try again.encoded())
        XCTAssertEqual(out.subtitleTracks.map(\.languageCode), ["deu"])
        XCTAssertEqual(out.subtitleTracks.first?.cues.map(\.text), ["New"])
        XCTAssertEqual(out.traks.filter { MP4File.handler($0) == "vide" }.count, 1)
    }

    func testSubtitlesOutsideTheVideoAreRefused() throws {
        var file = try MP4File(data: try MP4Fixtures.movie(moovFirst: true).0)
        XCTAssertThrowsError(try file.addSubtitleTracks([SubtitleTrackSpec(cues: [SubtitleCue(start: 30, end: 31, text: "x")], language: "")]))
    }

    // MARK: Side by Side Video

    func testSideBySideAndStackedLayouts() throws {
        let side = try VideoLayout.plan(.sideBySide, sizes: [(1920, 1080), (1280, 720)])
        XCTAssertEqual(side.width, 2560)
        XCTAssertEqual(side.height, 720)
        XCTAssertEqual(side.placements[0].scale, 720.0 / 1080, accuracy: 1e-9)
        XCTAssertEqual(side.placements[1].x, 1280)
        let portrait = try VideoLayout.plan(.sideBySide, sizes: [(1080, 1920), (1920, 1080)], gap: 10)
        XCTAssertEqual(portrait.height, 1080)
        XCTAssertEqual(portrait.width, 608 + 10 + 1920)
        let stacked = try VideoLayout.plan(.stacked, sizes: [(1280, 720), (1920, 1080)])
        XCTAssertEqual(stacked.width, 1280)
        XCTAssertEqual(stacked.height, 1440)
        XCTAssertEqual(stacked.placements[1].y, 720)
        // Never more than 4K: four 4K videos in a row get scaled down.
        let wide = try VideoLayout.plan(.sideBySide, sizes: Array(repeating: (3840, 2160), count: 4))
        XCTAssertLessThanOrEqual(wide.width, 3840)
        XCTAssertEqual(wide.width % 2, 0)
        XCTAssertEqual(wide.height % 2, 0)
    }

    func testGridAndPictureInPicture() throws {
        let grid = try VideoLayout.plan(.grid, sizes: [(1280, 720), (1280, 720), (640, 480)])
        XCTAssertEqual(grid.width, 1280)
        XCTAssertEqual(grid.height, 720)
        XCTAssertEqual(grid.cells[2], VideoLayout.Rect(x: 0, y: 360, width: 640, height: 360))
        // The 4:3 video sits in its 16:9 cell with bars at the sides.
        let r = grid.pictureRect(2, size: (640, 480))
        XCTAssertEqual(r.height, 360, accuracy: 0.01)
        XCTAssertEqual(r.x, 80, accuracy: 0.01)
        let pip = try VideoLayout.plan(.pictureInPicture, sizes: [(1920, 1080), (1080, 1920)], insetScale: 0.25, corner: .topLeft)
        XCTAssertEqual(pip.width, 1920)
        let inset = pip.pictureRect(1, size: (1080, 1920))
        XCTAssertLessThanOrEqual(inset.height, 1080 * 0.6 + 1)
        XCTAssertEqual(inset.x, pip.cells[1].x, accuracy: 1)
        XCTAssertLessThan(inset.x, 100)
        XCTAssertThrowsError(try VideoLayout.plan(.pictureInPicture, sizes: [(10, 10), (10, 10), (10, 10)]))
        XCTAssertThrowsError(try VideoLayout.plan(.grid, sizes: [(10, 10)]))
        XCTAssertEqual(VideoLayout.length([3, 5, 4], longest: true), 5)
        XCTAssertEqual(VideoLayout.length([3, 5, 4], longest: false), 3)
    }

    // MARK: Find Large Files

    func testTallyRanksFilesAndExplainsFolders() {
        var tally = SpaceTally(roots: ["/Users/me/"], keep: 3)
        tally.add(.init(path: "/Users/me/Movies/a.mov", size: 900))
        tally.add(.init(path: "/Users/me/Movies/b.mov", size: 100))
        tally.add(.init(path: "/Users/me/Library/Containers/app/Data/x.db", size: 500))
        tally.add(.init(path: "/Users/me/Library/Containers/app/Data/y.db", size: 400))
        tally.add(.init(path: "/Users/me/Library/Caches/c", size: 50))
        tally.add(.init(path: "/Users/me/notes.txt", size: 5))
        tally.add(.init(path: "/Users/me/Photos.photoslibrary", size: 700, files: 30, isPackage: true))
        XCTAssertEqual(tally.totalSize, 2655)
        XCTAssertEqual(tally.fileCount, 36)
        XCTAssertEqual(tally.biggestFiles(3).map(\.size), [900, 700, 500])
        let folders = tally.biggestFolders(10)
        // Library (950) is mostly Containers (900 = 95%) → Containers/app/Data stands for it.
        XCTAssertEqual(folders.map(\.path), ["/Users/me/Movies", "/Users/me/Library/Containers/app/Data", "/Users/me/Library/Caches"])
        XCTAssertEqual(folders[1].files, 2)
        XCTAssertNil(tally.folders["/Users"], "nothing above the root is counted")
    }

    func testScannerWalksARealFolderAndReports() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("space-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("big/inner"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("small"), withIntermediateDirectories: true)
        try Data((0..<300_000).map { UInt8($0 % 253) }).write(to: root.appendingPathComponent("big/inner/huge.bin"))
        try Data((0..<120_000).map { UInt8($0 % 241) }).write(to: root.appendingPathComponent("big/medium.bin"))
        try Data(count: 1_000).write(to: root.appendingPathComponent("small/tiny.txt"))
        try Data(count: 2_000).write(to: root.appendingPathComponent(".hidden"))
        var tally = SpaceTally(roots: [root.path])
        try SpaceScanner.scan(root, into: &tally)
        XCTAssertEqual(tally.fileCount, 4)
        XCTAssertTrue(tally.biggestFiles(1).first?.path.hasSuffix("big/inner/huge.bin") == true)
        XCTAssertTrue(tally.biggestFolders(5).contains { $0.path.hasSuffix("/big/inner") })
        XCTAssertGreaterThanOrEqual(tally.totalSize, 423_000)
        let text = SpaceReportText.make(roots: [root.path], tally: tally, top: 5, hogs: [], home: "/nowhere")
        XCTAssertTrue(text.contains("Largest files"))
        XCTAssertTrue(text.contains("huge.bin"))
        XCTAssertTrue(text.contains("nothing was moved or deleted"))
        XCTAssertFalse(text.contains("Full Disk Access"))
    }

    func testReportListsSkippedFoldersAndHogs() {
        var tally = SpaceTally(roots: ["/Users/me"])
        tally.add(.init(path: "/Users/me/a", size: 10))
        tally.addSkipped("/Users/me/Library/Mail")
        let spot = KnownSpaceHogs.spots[0]
        let hog = KnownSpaceHogs.Found(spot: spot, size: 5_000_000_000,
                                       items: [.init(path: "/Users/me/\(spot.path)/0000-ABCD", size: 5_000_000_000)], modified: nil)
        let text = SpaceReportText.make(roots: ["/Users/me"], tally: tally, top: 5, hogs: [hog], home: "/Users/me")
        XCTAssertTrue(text.contains("~/Library/Mail"))
        XCTAssertTrue(text.contains("Full Disk Access"))
        XCTAssertTrue(text.contains("iPhone and iPad backups"))
        XCTAssertTrue(text.contains("0000-ABCD"))
        XCTAssertTrue(text.hasPrefix("~:"))
    }

    // MARK: Live Photo to Video, Frame & Beautify

    func testLivePhotoPairing() {
        let u = { (n: String) in URL(fileURLWithPath: "/tmp/\(n)") }
        let result = LivePhotoPairs.pair(
            movies: [.init(url: u("IMG_1.MOV"), identifier: "AAA"), .init(url: u("IMG_2.MOV"), identifier: nil),
                     .init(url: u("clip.mov"), identifier: "ZZZ")],
            photos: [.init(url: u("renamed.heic"), identifier: "aaa"), .init(url: u("IMG_2.JPG"), identifier: nil),
                     .init(url: u("IMG_9.HEIC"), identifier: "QQQ")])
        XCTAssertEqual(result.pairs.map(\.photo), [u("renamed.heic"), u("IMG_2.JPG"), nil])
        XCTAssertEqual(result.pairs.map(\.matchedByIdentifier), [true, false, false])
        XCTAssertEqual(result.lonePhotos, [u("IMG_9.HEIC")])
        XCTAssertEqual(LivePhotoPairs.boomerangFrames(count: 4), [0, 1, 2, 3, 2, 1])
        XCTAssertEqual(LivePhotoPairs.boomerangFrames(count: 1), [0])
    }

    func testBeautifyLayout() {
        let plain = BeautifyLayout.layout(width: 1000, height: 500, padding: 0.1, border: 0)
        XCTAssertEqual(plain.canvasWidth, 1100)
        XCTAssertEqual(plain.canvasHeight, 600)
        XCTAssertEqual(plain.image, VideoLayout.Rect(x: 50, y: 50, width: 1000, height: 500))
        let polaroid = BeautifyLayout.layout(width: 400, height: 400, padding: 0, border: 0.05, bottomBorder: 0.25)
        XCTAssertEqual(polaroid.canvasWidth, 440)
        XCTAssertEqual(polaroid.canvasHeight, 400 + 20 + 100)
        XCTAssertEqual(polaroid.image.x, 20)
        XCTAssertEqual(polaroid.framed.height, 520)
    }
}
