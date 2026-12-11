import CoreGraphics
import Foundation
import FitCore
@testable import FitTools
import PDFKit
import XCTest

final class PDFToolsTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    private func doc(_ outcome: ItemOutcome, file: Int = 0) throws -> PDFDocument {
        let report = try XCTUnwrap(outcome.report, "expected Done, got \(outcome)")
        return try XCTUnwrap(PDFDocument(url: report.saved[file]), "saved file isn't a PDF")
    }

    func testMergeTwoPDFsAndAnImage() async throws {
        let a = try Fixtures.pdf(in: dir, name: "a.pdf")
        let b = try Fixtures.pdf(in: dir, name: "b.pdf")
        let img = try Fixtures.image(in: dir, name: "pic.jpg", width: 800, height: 600)
        let out = try await runTool("merge-pdfs", [a, b, img], into: dir)
        XCTAssertEqual(out.count, 1)
        let merged = try doc(out[0])
        XCTAssertEqual(merged.pageCount, 7)
        XCTAssertEqual(merged.outlineRoot?.numberOfChildren, 3)
        XCTAssertEqual(merged.outlineRoot?.child(at: 1)?.label, "b")
    }

    func testSplitByRanges() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let out = try await runTool("split-pdf", [pdf], into: dir, set: ["mode=ranges", "ranges=1, 2-3"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(report.saved.count, 2)
        let counts = report.saved.compactMap { PDFDocument(url: $0)?.pageCount }
        XCTAssertEqual(counts, [1, 2])
        XCTAssertTrue(report.saved[1].lastPathComponent.hasPrefix("doc-pages-2-3"))
    }

    func testSplitEachPage() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let out = try await runTool("split-pdf", [pdf], into: dir)
        XCTAssertEqual(out[0].report?.saved.count, 3)
    }

    func testOrganizeReorderAndDelete() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let out = try await runTool("organize-pages", [pdf], into: dir, set: ["order=3,1,2", "delete=2-2", "rotate=3:90"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 2)
        XCTAssertTrue(result.page(at: 0)?.string?.contains("Page 3") ?? false)
        XCTAssertTrue(result.page(at: 1)?.string?.contains("Page 1") ?? false)
        XCTAssertEqual(result.page(at: 0)?.rotation, 90)
    }

    func testOrganizeNoChangeIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let out = try await runTool("organize-pages", [pdf], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    func testImagesToPDFOnA4() async throws {
        let a = try Fixtures.image(in: dir, name: "1.jpg", width: 1200, height: 1600)
        let b = try Fixtures.image(in: dir, name: "2.png", width: 1600, height: 1200, alpha: true)
        let out = try await runTool("images-to-pdf", [a, b], into: dir, set: ["pageSize=a4"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 2)
        let portrait = try XCTUnwrap(result.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(portrait.width, 595.28, accuracy: 1)
        let landscape = try XCTUnwrap(result.page(at: 1)).bounds(for: .mediaBox)
        XCTAssertEqual(landscape.width, 841.89, accuracy: 1)
    }

    func testPDFToImagesAt150DPI() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let out = try await runTool("pdf-to-images", [pdf], into: dir, set: ["dpi=150", "format=jpeg"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(report.saved.count, 3)
        XCTAssertEqual(report.saved[0].lastPathComponent, "doc-page-01.jpg")
        for url in report.saved {
            let size = try XCTUnwrap(ImageIOSupport.pixelSize(url))
            XCTAssertEqual(Double(size.width), 1275, accuracy: 1)
            XCTAssertEqual(Double(size.height), 1650, accuracy: 1)
        }
    }

    func testCompressPhotoPDFGetsSmaller() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "photos.pdf", pages: 2, withPhotos: true)
        let out = try await runTool("compress-pdf", [pdf], into: dir)
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertLessThan(report.outputBytes, report.inputBytes)
        XCTAssertEqual(PDFDocument(url: report.saved[0])?.pageCount, 2)
    }

    func testCompressTextPDFNeverFails() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "text.pdf", pages: 2)
        let out = try await runTool("compress-pdf", [pdf], into: dir)
        XCTAssertFalse(out[0].isFailed, "\(out[0])")
        if let r = out[0].report { XCTAssertLessThan(r.outputBytes, r.inputBytes) }
    }

    func testCompressFitUnderAlreadySmallIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "text.pdf", pages: 1)
        let out = try await runTool("compress-pdf", [pdf], into: dir, set: ["fitUnder=email"])
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    func testCompressFitUnderTarget() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "photos.pdf", pages: 2, withPhotos: true)
        let out = try await runTool("compress-pdf", [pdf], into: dir, set: ["fitUnder=300KB"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertLessThan(report.outputBytes, report.inputBytes)
    }

    func testCompressPreviewSizes() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "photos.pdf", pages: 1, withPhotos: true)
        let sizes = try await CompressPDFTool.previewSizes(for: pdf)
        XCTAssertEqual(sizes.map { $0.level }, [PDFCompressionLevel.light, .medium, .strong])
        XCTAssertTrue(sizes.allSatisfy { $0.bytes > 0 })
    }

    /// Compress PDF runs in the `filecaddy` helper inside the app. Exercise that path with the
    /// helper `swift test` just built, including an error coming back from it.
    func testCompressPDFThroughHelperProcess() async throws {
        let helper = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("filecaddy")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw XCTSkip("filecaddy isn't built next to the tests")
        }
        setenv(PDFEngineProcess.overrideVariable, helper.path, 1)
        defer { unsetenv(PDFEngineProcess.overrideVariable) }
        XCTAssertEqual(PDFEngineProcess.helperURL?.path, helper.path)

        let pdf = try Fixtures.pdf(in: dir, name: "photos.pdf", pages: 2, withPhotos: true)
        let progress = ProgressLog()
        let medium = dir.appendingPathComponent("medium.pdf")
        try await PDFCompressionEngine.compress(pdf, level: .medium, password: nil, to: medium, progress: { progress.add($0) })
        XCTAssertEqual(PDFDocument(url: medium)?.pageCount, 2)
        XCTAssertLessThan(ByteSize.of(medium), ByteSize.of(pdf))
        XCTAssertEqual(progress.last, 1)

        let pages = dir.appendingPathComponent("rasterized.pdf")
        try await PDFCompressionEngine.rasterizeAll(pdf, password: nil, dpi: 50, quality: 0.4, to: pages)
        XCTAssertEqual(PDFDocument(url: pages)?.pageCount, 2)

        let out = try await runTool("compress-pdf", [pdf], into: dir, set: ["level=strong"])
        XCTAssertNotNil(out[0].report, "\(out[0])")

        do {
            try await PDFCompressionEngine.compress(dir.appendingPathComponent("missing.pdf"), level: .light, password: nil,
                                                    to: dir.appendingPathComponent("x.pdf"))
            XCTFail("expected a failure")
        } catch let f as ToolFailure {
            XCTAssertTrue(f.message.contains("missing.pdf"), f.message)
        }
    }

    func testPasswordRoundTrip() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let added = try await runTool("pdf-password", [pdf], into: dir, set: ["action=add", "password=secret123"])
        let lockedURL = try XCTUnwrap(added[0].report?.saved.first, "\(added[0])")
        let locked = try XCTUnwrap(PDFDocument(url: lockedURL))
        XCTAssertTrue(locked.isEncrypted)
        XCTAssertTrue(locked.isLocked)

        let removed = try await runTool("pdf-password", [lockedURL], into: dir, set: ["action=remove", "password=secret123"])
        let open = try doc(removed[0])
        XCTAssertFalse(open.isEncrypted)
        XCTAssertEqual(open.pageCount, 3)
    }

    func testRemovePasswordWithWrongPasswordFails() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let added = try await runTool("pdf-password", [pdf], into: dir, set: ["action=add", "password=secret123"])
        let lockedURL = try XCTUnwrap(added[0].report?.saved.first)
        let removed = try await runTool("pdf-password", [lockedURL], into: dir, set: ["action=remove", "password=nope"])
        XCTAssertTrue(removed[0].isFailed, "\(removed[0])")
    }

    func testMakeSearchableRecognisesScan() async throws {
        let scan = try Fixtures.scannedPDF(in: dir)
        let scanPage = try XCTUnwrap(PDFDocument(url: scan)?.page(at: 0))
        XCTAssertFalse(PDFSupport.hasText(scanPage))
        let out = try await runTool("make-searchable", [scan], into: dir)
        let result = try doc(out[0])
        XCTAssertTrue(result.page(at: 0)?.string?.uppercased().contains("INVOICE") ?? false,
                      "text was: \(result.page(at: 0)?.string ?? "nil")")
    }

    func testMakeSearchableSkipsTextPDF() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 2)
        let out = try await runTool("make-searchable", [pdf], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    func testSignKeepsPageCount() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3)
        let sig = try Fixtures.image(in: dir, name: "sig.png", width: 600, height: 200, alpha: true)
        let out = try await runTool("sign-pdf", [pdf], into: dir, set: ["signatureImagePath=\(sig.path)"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 3)
        XCTAssertTrue(result.page(at: 2)?.string?.contains("Page 3") ?? false, "signed page should keep its text")
    }

    func testSignWithoutSignatureFails() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let out = try await runTool("sign-pdf", [pdf], into: dir)
        XCTAssertTrue(out[0].isFailed, "\(out[0])")
    }

    func testBrokenPDFFails() async throws {
        let bad = try Fixtures.broken(in: dir, name: "bad.pdf")
        for id in ["compress-pdf", "split-pdf", "pdf-to-images", "make-searchable"] {
            let out = try await runTool(id, [bad], into: dir)
            XCTAssertTrue(out[0].isFailed, "\(id): \(out[0])")
        }
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []
    func add(_ v: Double) { lock.lock(); values.append(v); lock.unlock() }
    var last: Double? { lock.lock(); defer { lock.unlock() }; return values.last }
}
