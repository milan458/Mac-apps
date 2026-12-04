import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import XCTest

final class ImageToolsTests: XCTestCase {
    var inDir: URL!
    var outDir: URL!

    override func setUpWithError() throws {
        inDir = try Fixtures.folder()
        outDir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: inDir)
        try? FileManager.default.removeItem(at: outDir)
    }

    // MARK: Compress

    func testCompressShrinksHighQualityJPEGAndStripsGPS() async throws {
        let src = try Fixtures.image(in: inDir, gps: true, quality: 0.95)
        let outcomes = try await runTool("compress-images", [src], into: outDir)
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThan(r.outputBytes, r.inputBytes)
        XCTAssertEqual(r.saved.count, 1)
        XCTAssertEqual(r.saved[0].lastPathComponent, "photo-compressed.jpg")
        XCTAssertNil(ImageIOSupport.properties(r.saved[0])[kCGImagePropertyGPSDictionary], "GPS should be stripped by default")
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path), "original must be untouched")
    }

    func testCompressAlreadySmallFileIsSkippedNotEnlarged() async throws {
        let src = try Fixtures.image(in: inDir, name: "tiny.jpg", width: 200, height: 150, quality: 0.3)
        let outcomes = try await runTool("compress-images", [src], into: outDir, preset: "Light")
        let reason = try XCTUnwrap(outcomes.first?.skipReason, "\(outcomes)")
        XCTAssertTrue(reason.contains("Already optimised"), reason)
        let leftover = try FileManager.default.contentsOfDirectory(atPath: outDir.path)
        XCTAssertTrue(leftover.isEmpty, "nothing should be saved: \(leftover)")
    }

    func testCompressFitUnderLandsUnderLimit() async throws {
        let src = try Fixtures.image(in: inDir, name: "big.jpg", width: 2400, height: 1800, quality: 0.95)
        XCTAssertGreaterThan(ByteSize.of(src), 300_000, "fixture should start above the limit")
        let outcomes = try await runTool("compress-images", [src], into: outDir, set: ["fitUnder=\"300KB\""])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThanOrEqual(r.outputBytes, 300_000)
    }

    func testCompressFitUnderPNGResizes() async throws {
        let src = try Fixtures.image(in: inDir, name: "shot.png", width: 1600, height: 1200)
        let limit = ByteSize.of(src) / 3
        let outcomes = try await runTool("compress-images", [src], into: outDir, set: ["fitUnder=\"\(limit)B\""])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThanOrEqual(r.outputBytes, limit)
        XCTAssertEqual(r.saved[0].pathExtension, "png")
    }

    func testBrokenFileFailsWithMessage() async throws {
        let bad = try Fixtures.broken(in: inDir, name: "bad.jpg")
        let good = try Fixtures.image(in: inDir, name: "good.jpg")
        let outcomes = try await runTool("compress-images", [bad, good], into: outDir)
        XCTAssertEqual(outcomes.count, 2)
        let failure = try XCTUnwrap(outcomes[0].failure, "\(outcomes)")
        XCTAssertFalse(failure.message.isEmpty)
        XCTAssertNotNil(outcomes[1].report, "a broken file must not stop the batch")
    }

    // MARK: Convert

    func testConvertTransparentPNGToJPG() async throws {
        let src = try Fixtures.image(in: inDir, name: "logo.png", width: 800, height: 600, alpha: true)
        let outcomes = try await runTool("convert-images", [src], into: outDir, preset: "JPG")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "logo.jpg")
        let loaded = try ImageIOSupport.load(r.saved[0])
        XCTAssertEqual(loaded.width, 800)
        XCTAssertFalse(r.notes.isEmpty, "should mention the transparency fill")
    }

    func testConvertSameFormatIsSkipped() async throws {
        let src = try Fixtures.image(in: inDir, name: "a.jpg")
        let outcomes = try await runTool("convert-images", [src], into: outDir, preset: "JPG")
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    func testHEICToJPGShortcutResolves() throws {
        let tool = try XCTUnwrap(ToolRegistry.tool(id: "heic-to-jpg"))
        XCTAssertEqual(tool.id, "convert-images")
        let preset = try XCTUnwrap(try tool.presetJSON(named: "JPG"))
        let json = try XCTUnwrap(String(data: preset, encoding: .utf8))
        XCTAssertTrue(json.contains("\"jpeg\""), json)
    }

    // MARK: Resize

    func testResizeLongEdge() async throws {
        let src = try Fixtures.image(in: inDir, width: 1600, height: 1200)
        let outcomes = try await runTool("resize-images", [src], into: outDir, set: ["mode=longEdge", "longEdge=800"])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(r.saved[0]))
        XCTAssertEqual(size.width, 800)
        XCTAssertEqual(size.height, 600)
    }

    func testResizeRespectsOrientation() async throws {
        // Orientation 6 = rotated 90°: displayed as portrait 1200×1600.
        let src = try Fixtures.image(in: inDir, name: "rotated.jpg", width: 1600, height: 1200, orientation: 6)
        let outcomes = try await runTool("resize-images", [src], into: outDir, set: ["mode=longEdge", "longEdge=800"])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(r.saved[0]))
        XCTAssertEqual(size.width, 600)
        XCTAssertEqual(size.height, 800)
    }

    func testResizeDoesNotUpscale() async throws {
        let src = try Fixtures.image(in: inDir, name: "small.jpg", width: 400, height: 300)
        let outcomes = try await runTool("resize-images", [src], into: outDir, preset: "Web 1600")
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    func testResizeFillCropsToExactSize() async throws {
        let src = try Fixtures.image(in: inDir, width: 1600, height: 1200)
        let outcomes = try await runTool("resize-images", [src], into: outDir, preset: "Square 1080")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(r.saved[0]))
        XCTAssertEqual(size.width, 1080)
        XCTAssertEqual(size.height, 1080)
    }

    // MARK: Metadata

    func testRemoveMetadataLocationOnlyKeepsDate() async throws {
        let src = try Fixtures.image(in: inDir, gps: true)
        let outcomes = try await runTool("remove-metadata", [src], into: outDir, preset: "Location only")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let props = ImageIOSupport.properties(r.saved[0])
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNotNil(exif?[kCGImagePropertyExifDateTimeOriginal], "date should be kept")
    }

    func testRemoveMetadataEverything() async throws {
        let src = try Fixtures.image(in: inDir, gps: true)
        let outcomes = try await runTool("remove-metadata", [src], into: outDir)
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let props = ImageIOSupport.properties(r.saved[0])
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal])
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        XCTAssertNil(tiff?[kCGImagePropertyTIFFMake])
    }

    func testRemoveMetadataSkipsCleanFile() async throws {
        let src = try Fixtures.image(in: inDir, gps: false)
        let outcomes = try await runTool("remove-metadata", [src], into: outDir, preset: "Location only")
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    func testRemoveMetadataPDF() async throws {
        let src = try Fixtures.pdf(in: inDir, pages: 2)
        let outcomes = try await runTool("remove-metadata", [src], into: outDir, set: ["pdfAuthor=\"Someone\""])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].pathExtension, "pdf")
    }

    // MARK: OCR

    func testExtractTextFromImage() async throws {
        let src = try Fixtures.textImage(in: inDir)
        let outcomes = try await runTool("extract-text", [src], into: outDir)
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let text = try XCTUnwrap(r.text)
        XCTAssertTrue(text.uppercased().contains("HELLO"), text)
        XCTAssertEqual(r.saved[0].pathExtension, "txt")
    }

    /// Dark text on a transparent background (a PNG export) used to come back as "No text was found".
    func testExtractTextFromTransparentImage() async throws {
        let src = try Fixtures.textImage(in: inDir, name: "clear.png", transparent: true)
        let outcomes = try await runTool("extract-text", [src], into: outDir)
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(r.text?.uppercased().contains("HELLO") == true, r.text ?? "")
    }

    func testExtractTextUsesEmbeddedPDFText() async throws {
        let src = try Fixtures.pdf(in: inDir, pages: 2, textPrefix: "Chapter")
        let outcomes = try await runTool("extract-text", [src], into: outDir)
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(r.text?.contains("Chapter 2") == true, r.text ?? "")
    }

    // MARK: Background

    func testRemoveBackgroundSucceedsOrExplains() async throws {
        let src = try Fixtures.image(in: inDir, name: "subject.jpg", width: 800, height: 600)
        let outcomes = try await runTool("remove-background", [src], into: outDir)
        switch outcomes.first {
        case .done(let r)?:
            XCTAssertEqual(r.saved[0].pathExtension, "png")
        case .failed(let f)?:
            XCTAssertFalse(f.message.isEmpty) // CI machines may lack the on-device model
        case .skipped(let reason)?:
            XCTAssertFalse(reason.isEmpty) // a synthetic gradient may have no subject
        default:
            XCTFail("unexpected outcome \(outcomes)")
        }
    }
}
