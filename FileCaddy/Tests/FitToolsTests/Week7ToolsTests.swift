import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import FitCore
@testable import FitTools

final class Week7ToolsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    private func pixels(_ url: URL) throws -> (w: Int, h: Int, data: [UInt8]) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let (data, w, h) = try RemoveObjectTool.rgba(image)
        return (w, h, data)
    }

    private func savePNG(_ image: CGImage, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func systemFont(_ ext: String) -> URL? {
        let roots = ["/System/Library/Fonts/Supplemental", "/System/Library/Fonts", "/Library/Fonts"]
        for root in roots {
            guard let walker = FileManager.default.enumerator(atPath: root) else { continue }
            for case let path as String in walker where path.lowercased().hasSuffix("." + ext) {
                let url = URL(fileURLWithPath: root).appendingPathComponent(path)
                guard let data = try? Data(contentsOf: url), FontFormat.detect([UInt8](data.prefix(4))) == .sfnt else { continue }
                return url
            }
        }
        return nil
    }

    // MARK: Convert Fonts

    func testOurBrotliStreamsDecodeWithApplesDecoder() throws {
        var rng: UInt32 = 7
        var samples: [[UInt8]] = [[], [1], Array("hello hello hello hello".utf8), [UInt8](repeating: 0, count: 70_000)]
        samples.append((0..<50_000).map { _ in rng = rng &* 1_103_515_245 &+ 12_345; return UInt8(truncatingIfNeeded: rng >> 16) })
        samples.append(Array(String(repeating: "FileCaddy converts fonts. ", count: 3_000).utf8))
        for s in samples where !s.isEmpty {
            let packed = BrotliEncoder.compress(s)
            XCTAssertEqual(try ConvertFontsTool.brotliDecode(packed, s.count), s)
        }
        let text = samples.last!
        XCTAssertEqual(try ConvertFontsTool.inflate(try XCTUnwrap(ConvertFontsTool.deflate(text)), text.count), text)
    }

    func testTTFToWOFF2AndBackKeepsEveryTable() async throws {
        let source = try XCTUnwrap(systemFont("ttf"), "no TrueType font on this Mac")
        let ttf = dir.appendingPathComponent("Sample.ttf")
        try FileManager.default.copyItem(at: source, to: ttf)
        let original = try FontFiles.readSFNT([UInt8](try Data(contentsOf: ttf)))

        let toWeb = try await runTool("convert-fonts", [ttf], into: dir, preset: "Website (WOFF2)")
        let woff2 = try XCTUnwrap(toWeb.first?.report?.saved.first, "\(toWeb)")
        XCTAssertEqual(woff2.pathExtension, "woff2")
        let woff2Bytes = [UInt8](try Data(contentsOf: woff2))
        XCTAssertEqual(FontFormat.detect(woff2Bytes), .woff2)
        XCTAssertLessThan(woff2Bytes.count, try Data(contentsOf: ttf).count, "WOFF2 should be smaller")

        let back = try await runTool("convert-fonts", [woff2], into: dir.appendingPathComponent("back"), set: ["format=\"desktop\""])
        let ttfBack = try XCTUnwrap(back.first?.report?.saved.first, "\(back)")
        XCTAssertEqual(ttfBack.pathExtension, "ttf")
        let decoded = try FontFiles.readSFNT([UInt8](try Data(contentsOf: ttfBack)))
        XCTAssertEqual(Set(decoded.tables.keys), Set(original.tables.keys))
        for (tag, data) in original.tables where tag != FontTag.value("head") {
            XCTAssertEqual(decoded.tables[tag], data, FontTag.string(tag))
        }

        // WOFF too, and asking for OTF outlines is refused with a reason.
        let woff = try await runTool("convert-fonts", [ttf], into: dir, set: ["format=\"woff\""])
        XCTAssertEqual(woff.first?.report?.saved.first?.pathExtension, "woff")
        let otf = try await runTool("convert-fonts", [woff2], into: dir, set: ["format=\"otf\""])
        XCTAssertTrue(otf.first?.failure?.message.contains("outlines") == true, "\(otf)")
        let same = try await runTool("convert-fonts", [ttf], into: dir)
        XCTAssertTrue(same.first?.isSkipped == true, "\(same)")
    }

    func testCFFFontRoundTripsIfOneIsInstalled() async throws {
        guard let source = systemFont("otf") else { throw XCTSkip("No .otf font on this Mac") }
        let otf = dir.appendingPathComponent("Sample.otf")
        try FileManager.default.copyItem(at: source, to: otf)
        let web = try await runTool("convert-fonts", [otf], into: dir, set: ["format=\"woff2\""])
        let woff2 = try XCTUnwrap(web.first?.report?.saved.first, "\(web)")
        let back = try await runTool("convert-fonts", [woff2], into: dir.appendingPathComponent("back"))
        XCTAssertEqual(back.first?.report?.saved.first?.pathExtension, "otf", "\(back)")
    }

    func testNotAFontIsSkipped() async throws {
        let junk = try Fixtures.broken(in: dir, name: "notes.txt")
        let outcomes = try await runTool("convert-fonts", [junk], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped == true)
        let fake = try Fixtures.broken(in: dir, name: "fake.woff2")
        let failed = try await runTool("convert-fonts", [fake], into: dir)
        XCTAssertTrue(failed.first?.isFailed == true)
    }

    // MARK: Frame & Beautify Images

    func testBeautifyAddsPaddingAndRoundsCorners() async throws {
        let input = try Fixtures.image(in: dir, name: "shot.png", width: 400, height: 300)
        let framed = try await runTool("beautify-images", [input], into: dir)
        let out = try XCTUnwrap(framed.first?.report?.saved.first, "\(framed)")
        let p = try pixels(out)
        XCTAssertEqual(p.w, 448)
        XCTAssertEqual(p.h, 348)
        XCTAssertEqual(p.data[3], 255, "the gradient backdrop is opaque")

        let rounded = try await runTool("beautify-images", [input], into: dir.appendingPathComponent("r"), preset: "Rounded corners")
        let r = try pixels(try XCTUnwrap(rounded.first?.report?.saved.first, "\(rounded)"))
        XCTAssertEqual(r.w, 400)
        XCTAssertEqual(r.data[3], 0, "the corner is transparent")
        XCTAssertEqual(r.data[(150 * 400 + 200) * 4 + 3], 255, "the middle is opaque")

        let polaroid = try await runTool("beautify-images", [input], into: dir.appendingPathComponent("p"), preset: "Polaroid")
        let pp = try pixels(try XCTUnwrap(polaroid.first?.report?.saved.first, "\(polaroid)"))
        XCTAssertGreaterThan(pp.h - 300, pp.w - 400, "deeper at the bottom")
    }

    // MARK: Remove Object

    func testRemoveObjectErasesAMarkedSquare() async throws {
        let w = 240, h = 160
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for y in 0..<h {
            ctx.setFillColor((y / 6) % 2 == 0 ? CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1) : CGColor(red: 0.9, green: 0.9, blue: 0.85, alpha: 1))
            ctx.fill(CGRect(x: 0, y: y, width: w, height: 1))
        }
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 100, y: 60, width: 30, height: 30)) // CG origin bottom-left: top = 160-90 = 70
        let input = try savePNG(try XCTUnwrap(ctx.makeImage()), "beach.png")
        let before = try pixels(input)

        let outcomes = try await runTool("remove-object", [input], into: dir.appendingPathComponent("out"),
                                         set: ["areaX=0.4", "areaY=0.4", "areaWidth=0.2", "areaHeight=0.25", "grow=0"])
        let out = try XCTUnwrap(outcomes.first?.report?.saved.first, "\(outcomes)")
        let after = try pixels(out)
        XCTAssertEqual(after.w, w)
        var red = 0
        for y in 64..<104 {
            for x in 96..<144 {
                let o = (y * w + x) * 4
                if after.data[o] > 200 && after.data[o + 1] < 80 { red += 1 }
            }
        }
        XCTAssertEqual(red, 0, "the red square should be gone")
        // Outside the marked area nothing changes.
        for (x, y) in [(5, 5), (230, 150), (50, 100), (200, 20)] {
            let o = (y * w + x) * 4
            XCTAssertEqual(Array(after.data[o..<(o + 3)]), Array(before.data[o..<(o + 3)]))
        }
    }

    func testRemoveObjectRefusesBadAreasAndFindsNoPeopleInAPattern() async throws {
        let input = try Fixtures.image(in: dir, name: "photo.png", width: 200, height: 150)
        let bad = try await runTool("remove-object", [input], into: dir, set: ["moreAreas=\"1, 2, three\""])
        XCTAssertTrue(bad.first?.isFailed == true)
        let huge = try await runTool("remove-object", [input], into: dir, set: ["areaX=0", "areaY=0", "areaWidth=1", "areaHeight=0.9"])
        XCTAssertTrue(huge.first?.isFailed == true)
        let people = try await runTool("remove-object", [input], into: dir, preset: "Remove people")
        // No people in a gradient: skipped (or, where Vision can't run, a plain failure).
        XCTAssertTrue(people.first?.isSkipped == true || people.first?.isFailed == true, "\(people)")
    }

    // MARK: Add Subtitle Track

    func testAddSubtitleTracksReadBackThroughExtractSubtitles() async throws {
        for name in ["film.mp4", "film.mov"] {
            let folder = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let video = try await AVFixtures.movie(in: folder, name: name, seconds: 3, width: 320, height: 240, audio: false)
            let fr = folder.appendingPathComponent("film.fr.srt")
            try "1\n00:00:00,500 --> 00:00:01,500\nBonjour\n\n2\n00:00:02,000 --> 00:00:02,800\nAu revoir\n".write(to: fr, atomically: true, encoding: .utf8)
            let en = folder.appendingPathComponent("film.en.vtt")
            try "WEBVTT\n\n00:00.200 --> 00:01.000\nHello\n".write(to: en, atomically: true, encoding: .utf8)
            let outcomes = try await runTool("add-subtitle-track", [video, fr, en], into: folder.appendingPathComponent("out"), preset: "On by default")
            let out = try XCTUnwrap(outcomes.first?.report?.saved.first, "\(outcomes)")
            XCTAssertEqual(out.pathExtension, (name as NSString).pathExtension)
            let asset = AVURLAsset(url: out)
            let pictures = try await asset.loadTracks(withMediaType: .video)
            XCTAssertEqual(pictures.count, 1)
            let duration = try await asset.load(.duration).seconds
            XCTAssertEqual(duration, 3, accuracy: 0.2)
            // The picture is copied, not re-encoded: the file only grows by the subtitles and index.
            let grew = ByteSize.of(out) - ByteSize.of(video)
            XCTAssertGreaterThan(grew, 0)
            XCTAssertLessThan(grew, 20_000)

            let extracted = try await runTool("extract-subtitles", [out], into: folder.appendingPathComponent("srt"))
            let report = try XCTUnwrap(extracted.first?.report, "\(extracted)")
            let names = report.saved.map(\.lastPathComponent).sorted()
            XCTAssertEqual(names.count, 2, "\(names)")
            XCTAssertTrue(names.contains { $0.contains(".fr.") }, "\(names)")
            XCTAssertTrue(names.contains { $0.contains(".en.") }, "\(names)")
            let french = try String(contentsOf: try XCTUnwrap(report.saved.first { $0.lastPathComponent.contains(".fr.") }), encoding: .utf8)
            XCTAssertTrue(french.contains("Bonjour"))
            XCTAssertTrue(french.contains("Au revoir"))
            XCTAssertTrue(french.contains("00:00:00,500"))
        }
    }

    func testAddSubtitleTrackNeedsSubtitlesAndRefusesMKV() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "clip.mp4", seconds: 1, width: 160, height: 120, audio: false)
        let none = try await runTool("add-subtitle-track", [video], into: dir)
        XCTAssertTrue(none.first?.isSkipped == true)
        let mkv = try Fixtures.broken(in: dir, name: "clip.mkv")
        let srt = dir.appendingPathComponent("clip.srt")
        try "1\n00:00:00,000 --> 00:00:01,000\nHi\n".write(to: srt, atomically: true, encoding: .utf8)
        let refused = try await runTool("add-subtitle-track", [mkv, srt], into: dir)
        XCTAssertTrue(refused.first?.failure?.message.contains("ffmpeg") == true, "\(refused)")
    }

    // MARK: Watermark Video, Side by Side Video

    func testWatermarkVideoKeepsSizeAndLength() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "talk.mov", seconds: 2, width: 640, height: 360, audio: false)
        let outcomes = try await runTool("watermark-video", [video], into: dir.appendingPathComponent("out"), set: ["text=\"© Test\""])
        let out = try XCTUnwrap(outcomes.first?.report?.saved.first, "\(outcomes)")
        let tracks = try await AVURLAsset(url: out).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, 640)
        XCTAssertEqual(size.height, 360)
        let length = try await AVFixtures.duration(out)
        XCTAssertEqual(length, 2, accuracy: 0.2)
        let empty = try await runTool("watermark-video", [video], into: dir)
        XCTAssertTrue(empty.first?.failure?.message.contains("No watermark text") == true, "\(empty)")
    }

    func testSideBySideAndPictureInPicture() async throws {
        let a = try await AVFixtures.movie(in: dir, name: "a.mp4", seconds: 2, width: 320, height: 240, audio: false)
        let b = try await AVFixtures.movie(in: dir, name: "b.mp4", seconds: 1, width: 320, height: 240, audio: false)
        let side = try await runTool("side-by-side-video", [a, b], into: dir.appendingPathComponent("side"))
        let out = try XCTUnwrap(side.first?.report?.saved.first, "\(side)")
        let tracks = try await AVURLAsset(url: out).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, 640)
        XCTAssertEqual(size.height, 240)
        let length = try await AVFixtures.duration(out)
        XCTAssertEqual(length, 2, accuracy: 0.2)

        let pip = try await runTool("side-by-side-video", [a, b], into: dir.appendingPathComponent("pip"), set: ["layout=\"pictureInPicture\"", "length=\"shortest\""])
        let pipOut = try XCTUnwrap(pip.first?.report?.saved.first, "\(pip)")
        let pipLength = try await AVFixtures.duration(pipOut)
        XCTAssertEqual(pipLength, 1, accuracy: 0.2)
        let one = try await runTool("side-by-side-video", [a], into: dir)
        XCTAssertTrue(one.first?.isSkipped == true)
    }

    // MARK: Live Photo to Video

    func testLivePhotoMovieToMP4GIFAndBoomerang() async throws {
        let movie = try await AVFixtures.movie(in: dir, name: "IMG_0001.MOV", seconds: 1, width: 320, height: 240, audio: false)
        let photo = try Fixtures.image(in: dir, name: "IMG_0001.JPG", width: 320, height: 240)
        let mp4 = try await runTool("live-photo-to-video", [photo, movie], into: dir.appendingPathComponent("mp4"))
        let report = try XCTUnwrap(mp4.first?.report, "\(mp4)")
        XCTAssertEqual(report.saved.first?.pathExtension, "mp4")
        XCTAssertTrue(report.notes.contains { $0.contains("matched") }, "\(report.notes)")

        let gif = try await runTool("live-photo-to-video", [movie], into: dir.appendingPathComponent("gif"), preset: "GIF")
        let gifURL = try XCTUnwrap(gif.first?.report?.saved.first, "\(gif)")
        let frames = CGImageSourceGetCount(try XCTUnwrap(CGImageSourceCreateWithURL(gifURL as CFURL, nil)))
        XCTAssertGreaterThan(frames, 5)

        let boomerang = try await runTool("live-photo-to-video", [movie], into: dir.appendingPathComponent("b"), preset: "Boomerang")
        let b = try XCTUnwrap(boomerang.first?.report?.saved.first, "\(boomerang)")
        // 30 frames forwards and 28 back, twice, at 30 fps.
        let boomerangLength = try await AVFixtures.duration(b)
        XCTAssertEqual(boomerangLength, 116.0 / 30, accuracy: 0.2)

        let loop = try await runTool("live-photo-to-video", [movie], into: dir.appendingPathComponent("loop"), preset: "Loop")
        let loopLength = try await AVFixtures.duration(try XCTUnwrap(loop.first?.report?.saved.first, "\(loop)"))
        XCTAssertEqual(loopLength, 3, accuracy: 0.2)

        let lonePhoto = try await runTool("live-photo-to-video", [photo], into: dir)
        XCTAssertTrue(lonePhoto.first?.isSkipped == true)
    }

    // MARK: Find Large Files

    func testFindLargeFilesReportsWithoutChangingAnything() async throws {
        let folder = dir.appendingPathComponent("Stuff", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Videos/Old"), withIntermediateDirectories: true)
        try Data((0..<600_000).map { UInt8($0 % 251) }).write(to: folder.appendingPathComponent("Videos/Old/holiday.mov"))
        try Data((0..<90_000).map { UInt8($0 % 13) }).write(to: folder.appendingPathComponent("notes.txt"))
        let before = try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
        let outcomes = try await runTool("find-large-files", [folder], into: dir, set: ["knownPlaces=false"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let text = try XCTUnwrap(report.text)
        XCTAssertTrue(text.contains("holiday.mov"), text)
        XCTAssertTrue(text.contains("Largest folders"), text)
        XCTAssertTrue(text.contains("nothing was moved or deleted"), text)
        XCTAssertTrue(report.saved.isEmpty)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted(), before)
        let firstLine = try XCTUnwrap(text.split(separator: "\n").first)
        XCTAssertTrue(firstLine.contains("2 files"), String(firstLine))
    }
}
