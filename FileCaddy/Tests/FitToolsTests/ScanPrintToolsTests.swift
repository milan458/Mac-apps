import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import PDFKit
import XCTest

/// Scans and printing: Scan Document, Clean Up Scans, Combine Odd & Even Pages, Change PDF Page
/// Size, PDF Booklet & N-up and Batch Print (everything up to handing the file to a printer).
final class ScanPrintToolsTests: XCTestCase {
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

    /// A PDF with one line of text per page.
    private func textPDF(_ lines: [String], name: String, size: CGSize = CGSize(width: 612, height: 792)) -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: size)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for line in lines {
            ctx.beginPDFPage(nil)
            Fixtures.drawText(line, in: ctx, at: CGPoint(x: 60, y: size.height / 2), size: 18)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    private func pageText(_ pdf: PDFDocument, _ index: Int) -> String {
        pdf.page(at: index)?.string ?? ""
    }

    /// A white page image at 150 DPI with lines of text, turned by `degrees`.
    private func scanImage(degrees: CGFloat, blank: Bool = false, width: Int = 1275, height: Int = 1650) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.86, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // A shadow down the left edge, like a book spine or a phone's shadow.
        ctx.setFillColor(CGColor(gray: 0.7, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width / 6, height: height))
        if !blank {
            ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
            ctx.rotate(by: degrees * .pi / 180)
            ctx.translateBy(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2)
            for i in 0..<22 {
                Fixtures.drawText("The quick brown fox jumps over the lazy dog \(i)", in: ctx,
                                  at: CGPoint(x: 140, y: CGFloat(height - 200 - i * 60)), size: 30)
            }
        }
        return ctx.makeImage()!
    }

    private func scannedPDF(_ images: [CGImage], name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for image in images {
            ctx.beginPDFPage(nil)
            ctx.draw(image, in: box)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    private func gray(of image: CGImage) -> GrayPlane {
        let w = image.width, h = image.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        rgba.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return ScanCleanup.luma(rgba: rgba, width: w, height: h)
    }

    private func savePNG(_ image: CGImage, name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return url
    }

    // MARK: Change PDF Page Size

    func testLetterBecomesA4AndKeepsText() async throws {
        let input = try Fixtures.pdf(in: dir, name: "letter.pdf", pages: 2)
        let outcomes = try await runTool("change-page-size", [input], into: dir, set: ["size=a4"])
        let pdf = try doc(outcomes[0])
        XCTAssertEqual(pdf.pageCount, 2)
        let box = try XCTUnwrap(pdf.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(box.width, 595.28, accuracy: 1)
        XCTAssertEqual(box.height, 841.89, accuracy: 1)
        XCTAssertTrue(pageText(pdf, 0).contains("Page 1 of 2"), pageText(pdf, 0))
        XCTAssertTrue(outcomes[0].report?.saved[0].lastPathComponent.hasSuffix("-a4.pdf") == true)
    }

    func testLandscapePagesStayLandscapeAndCustomSizesParse() async throws {
        let input = textPDF(["Wide page"], name: "wide.pdf", size: CGSize(width: 792, height: 612))
        let outcomes = try await runTool("change-page-size", [input], into: dir, set: ["size=custom", "customSize=100 x 150 mm"])
        let box = try XCTUnwrap(try doc(outcomes[0]).page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(box.width, 150 / 25.4 * 72, accuracy: 1)
        XCTAssertEqual(box.height, 100 / 25.4 * 72, accuracy: 1)
    }

    func testAlreadyTheRightSizeIsSkipped() async throws {
        let input = textPDF(["A4 already"], name: "a4.pdf", size: CGSize(width: 595.28, height: 841.89))
        let outcomes = try await runTool("change-page-size", [input], into: dir, set: ["size=a4"])
        XCTAssertTrue(outcomes[0].isSkipped, "\(outcomes[0])")
    }

    // MARK: PDF Booklet & N-up

    func testBookletOrderAndPadding() async throws {
        let input = textPDF((1...5).map { "Booklet page \($0)" }, name: "story.pdf")
        let outcomes = try await runTool("pdf-booklet", [input], into: dir)
        let pdf = try doc(outcomes[0])
        // 5 pages pad to 8: two sheets, both sides.
        XCTAssertEqual(pdf.pageCount, 4)
        let box = try XCTUnwrap(pdf.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(box.width, 1224, accuracy: 1)
        XCTAssertEqual(box.height, 792, accuracy: 1)
        // Sheet 1 front: blank (8) | 1. Back: 2 | blank (7). Sheet 2 front: blank (6) | 3. Back: 4 | 5.
        XCTAssertTrue(pageText(pdf, 0).contains("Booklet page 1"))
        XCTAssertFalse(pageText(pdf, 0).contains("Booklet page 2"))
        XCTAssertTrue(pageText(pdf, 1).contains("Booklet page 2"))
        XCTAssertTrue(pageText(pdf, 2).contains("Booklet page 3"))
        XCTAssertTrue(pageText(pdf, 3).contains("Booklet page 4"))
        XCTAssertTrue(pageText(pdf, 3).contains("Booklet page 5"))
        XCTAssertTrue(outcomes[0].report?.notes.contains { $0.contains("short edge") } == true)
    }

    func testFourUpOnA4() async throws {
        let input = textPDF((1...9).map { "Handout \($0)" }, name: "slides.pdf")
        let outcomes = try await runTool("pdf-booklet", [input], into: dir, set: ["layout=4", "sheet=a4"])
        let pdf = try doc(outcomes[0])
        XCTAssertEqual(pdf.pageCount, 3)
        let box = try XCTUnwrap(pdf.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertEqual(min(box.width, box.height), 595.28, accuracy: 1)
        let first = pageText(pdf, 0)
        for n in 1...4 { XCTAssertTrue(first.contains("Handout \(n)"), first) }
        XCTAssertFalse(first.contains("Handout 5"))
        XCTAssertTrue(pageText(pdf, 2).contains("Handout 9"))
        XCTAssertTrue(outcomes[0].report?.saved[0].lastPathComponent.hasSuffix("-4-up.pdf") == true)
    }

    // MARK: Combine Odd & Even Pages

    func testFrontsAndReversedBacksInterleave() async throws {
        let fronts = textPDF(["Front of sheet 1", "Front of sheet 2", "Front of sheet 3"], name: "fronts.pdf")
        let backs = textPDF(["Back of sheet 3", "Back of sheet 2", "Back of sheet 1"], name: "backs.pdf")
        let outcomes = try await runTool("combine-odd-even", [fronts, backs], into: dir)
        let pdf = try doc(outcomes[0])
        XCTAssertEqual(pdf.pageCount, 6)
        let expected = ["Front of sheet 1", "Back of sheet 1", "Front of sheet 2", "Back of sheet 2", "Front of sheet 3", "Back of sheet 3"]
        for (i, text) in expected.enumerated() { XCTAssertTrue(pageText(pdf, i).contains(text), "page \(i + 1): \(pageText(pdf, i))") }
    }

    func testOneFileHoldingFrontsThenBacks() async throws {
        let input = textPDF(["F1", "F2", "B2", "B1"], name: "both.pdf")
        let outcomes = try await runTool("combine-odd-even", [input], into: dir)
        let pdf = try doc(outcomes[0])
        XCTAssertEqual((0..<4).map { pageText(pdf, $0).trimmingCharacters(in: .whitespacesAndNewlines) }, ["F1", "B1", "F2", "B2"])
    }

    func testMismatchedCountsFailClearly() async throws {
        let fronts = textPDF(["F1", "F2", "F3", "F4"], name: "f.pdf")
        let backs = textPDF(["B1"], name: "b.pdf")
        let outcomes = try await runTool("combine-odd-even", [fronts, backs], into: dir)
        XCTAssertNotNil(outcomes[0].failure, "\(outcomes[0])")
    }

    // MARK: Clean Up Scans

    func testTiltedScanIsStraightenedAndBlankPageDropped() async throws {
        let input = scannedPDF([scanImage(degrees: 3), scanImage(degrees: 0, blank: true)], name: "tilted.pdf")
        let before = try XCTUnwrap(PDFDocument(url: input)?.page(at: 0))
        let tiltBefore = try ScanCleanup.skewAngle(gray(of: try PDFSupport.image(of: before, dpi: 100)))
        XCTAssertGreaterThan(abs(tiltBefore), 2)

        let outcomes = try await runTool("clean-up-scans", [input], into: dir)
        let pdf = try doc(outcomes[0])
        XCTAssertEqual(pdf.pageCount, 1, "the blank page should be gone")
        let after = try XCTUnwrap(pdf.page(at: 0))
        let plane = gray(of: try PDFSupport.image(of: after, dpi: 100))
        XCTAssertLessThan(abs(try ScanCleanup.skewAngle(plane)), 0.7)
        // The grey paper and the shadow are now white.
        let paper = ScanCleanup.percentile(plane.pixels, 0.5)
        XCTAssertGreaterThan(paper, 240)
        XCTAssertGreaterThan(plane[plane.width / 20, plane.height / 2], 235, "shadow still there")
        let notes = outcomes[0].report?.notes.joined(separator: " ") ?? ""
        XCTAssertTrue(notes.contains("Straightened"), notes)
        XCTAssertTrue(notes.contains("blank"), notes)
    }

    func testDigitalPDFIsLeftAlone() async throws {
        let input = try Fixtures.pdf(in: dir, name: "typed.pdf", pages: 2)
        let outcomes = try await runTool("clean-up-scans", [input], into: dir)
        XCTAssertTrue(outcomes[0].isSkipped, "\(outcomes[0])")
    }

    func testScannedImageComesOutStraightAsPNG() async throws {
        let input = savePNG(scanImage(degrees: -2.5), name: "page.png")
        let outcomes = try await runTool("clean-up-scans", [input], into: dir, set: ["look=bw"])
        let report = try XCTUnwrap(outcomes[0].report, "\(outcomes[0])")
        XCTAssertEqual(report.saved[0].pathExtension, "png")
        let image = try ImageIOSupport.load(report.saved[0]).image
        XCTAssertLessThan(abs(try ScanCleanup.skewAngle(gray(of: image))), 0.7)
    }

    // MARK: Scan Document

    /// A photo of a white sheet with text, lying slightly crooked on a dark desk.
    private func deskPhoto() -> URL {
        let width = 1600, height = 1200
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.28, green: 0.22, blue: 0.17, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Corners in y-up pixels: a sheet about 700 × 960, a little out of square.
        let sheet = [CGPoint(x: 470, y: 1110), CGPoint(x: 1150, y: 1080), CGPoint(x: 1190, y: 110), CGPoint(x: 430, y: 140)]
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.beginPath()
        ctx.addLines(between: sheet)
        ctx.closePath()
        ctx.fillPath()
        for i in 0..<12 {
            Fixtures.drawText("Receipt line \(i) total 12.50", in: ctx, at: CGPoint(x: 540, y: CGFloat(980 - i * 62)), size: 30)
        }
        let url = dir.appendingPathComponent("desk.jpg")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return url
    }

    func testPhotoOfPaperBecomesACleanPage() async throws {
        let input = deskPhoto()
        let outcomes = try await runTool("scan-document", [input], into: dir, set: ["searchable=false"])
        let pdf = try doc(outcomes[0])
        XCTAssertEqual(pdf.pageCount, 1)
        let notes = outcomes[0].report?.notes.joined(separator: " ") ?? ""
        XCTAssertTrue(notes.contains("Squared up 1 of 1"), notes)
        // The dark desk is gone: every corner of the page is paper.
        let plane = gray(of: try PDFSupport.image(of: try XCTUnwrap(pdf.page(at: 0)), dpi: 50))
        let inset = max(plane.width, plane.height) / 25
        for (x, y) in [(inset, inset), (plane.width - inset, inset), (inset, plane.height - inset), (plane.width - inset, plane.height - inset)] {
            XCTAssertGreaterThan(plane[x, y], 200, "corner \(x),\(y) is dark")
        }
        // The sheet is taller than wide, so the page is portrait.
        let box = try XCTUnwrap(pdf.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertGreaterThan(box.height, box.width)
    }

    func testSeveralPhotosMakeOnePDF() async throws {
        let first = deskPhoto()
        let second = dir.appendingPathComponent("desk2.jpg")
        try FileManager.default.copyItem(at: first, to: second)
        let outcomes = try await runTool("scan-document", [first, second], into: dir, set: ["searchable=false", "look=bw"])
        XCTAssertEqual(try doc(outcomes[0]).pageCount, 2)
    }

    // MARK: Batch Print

    func testDocumentsBecomePrintablePDFs() async throws {
        let a4 = CGSize(width: 595.28, height: 841.89)
        let text = dir.appendingPathComponent("notes.txt")
        try String(repeating: "Batch print line of text.\n", count: 150).write(to: text, atomically: true, encoding: .utf8)
        let fromText = try await BatchPrintTool.printablePDF(for: text, paper: a4, scratch: dir.appendingPathComponent("t.pdf"))
        let textDoc = try XCTUnwrap(PDFDocument(url: fromText))
        XCTAssertGreaterThan(textDoc.pageCount, 1, "150 lines should run over a page")
        XCTAssertTrue(pageText(textDoc, 0).contains("Batch print line"))
        XCTAssertEqual(try XCTUnwrap(textDoc.page(at: 0)?.bounds(for: .mediaBox)).width, a4.width, accuracy: 1)

        let rtf = dir.appendingPathComponent("letter.rtf")
        try Data(#"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\fs24 Dear Sam, {\b thank you} for the parcel.}"#.utf8).write(to: rtf)
        let fromRTF = try await BatchPrintTool.printablePDF(for: rtf, paper: a4, scratch: dir.appendingPathComponent("r.pdf"))
        XCTAssertTrue(pageText(try XCTUnwrap(PDFDocument(url: fromRTF)), 0).contains("thank you"))

        let letter = try Fixtures.pdf(in: dir, name: "us.pdf", pages: 2)
        let fitted = try await BatchPrintTool.printablePDF(for: letter, paper: a4, scratch: dir.appendingPathComponent("f.pdf"))
        let fittedDoc = try XCTUnwrap(PDFDocument(url: fitted))
        XCTAssertEqual(fittedDoc.pageCount, 2)
        XCTAssertEqual(try XCTUnwrap(fittedDoc.page(at: 0)?.bounds(for: .mediaBox)).height, a4.height, accuracy: 1)
        XCTAssertTrue(pageText(fittedDoc, 1).contains("Page 2 of 2"))

        let asIs = try await BatchPrintTool.printablePDF(for: letter, paper: nil, scratch: dir.appendingPathComponent("n.pdf"))
        XCTAssertEqual(asIs, letter)

        let photo = try Fixtures.image(in: dir, name: "photo.jpg", width: 1200, height: 800)
        let fromPhoto = try await BatchPrintTool.printablePDF(for: photo, paper: a4, scratch: dir.appendingPathComponent("p.pdf"))
        let photoBox = try XCTUnwrap(PDFDocument(url: fromPhoto)?.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertGreaterThan(photoBox.width, photoBox.height, "a landscape photo goes on a landscape sheet")
    }

    func testUnknownPrinterFailsClearlyAndOtherFilesAreSkipped() async throws {
        let input = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let outcomes = try await runTool("batch-print", [input], into: dir, set: ["printer=No Such Printer 8271"])
        let failure = try XCTUnwrap(outcomes[0].failure, "\(outcomes[0])")
        XCTAssertTrue(failure.message.contains("printer"), failure.message)

        let archive = dir.appendingPathComponent("files.zip")
        try Data("PK".utf8).write(to: archive)
        let skipped = try await runTool("batch-print", [archive], into: dir)
        XCTAssertTrue(skipped[0].isSkipped, "\(skipped[0])")
        XCTAssertTrue(BatchPrintTool.canPrint(dir.appendingPathComponent("report.docx")))
        XCTAssertFalse(BatchPrintTool.canPrint(dir.appendingPathComponent("page.html")))
    }
}
