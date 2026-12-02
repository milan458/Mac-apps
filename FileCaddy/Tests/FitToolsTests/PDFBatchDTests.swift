import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import PDFKit
import XCTest

/// Launch batch D: Redact, Fill & Flatten Forms, Add Page Numbers, Crop, Grayscale,
/// Web Page to PDF and Extract Images from PDF.
final class PDFBatchDTests: XCTestCase {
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
    private func textPDF(_ lines: [String], name: String = "text.pdf") -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for line in lines {
            ctx.beginPDFPage(nil)
            Fixtures.drawText(line, in: ctx, at: CGPoint(x: 72, y: 600), size: 18)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    /// Largest difference between red, green and blue over a small render of each page.
    private func maxColourDifference(_ pdf: PDFDocument) throws -> Int {
        var worst = 0
        for i in 0..<pdf.pageCount {
            let image = try PDFSupport.image(of: try XCTUnwrap(pdf.page(at: i)), dpi: 36)
            let w = image.width, h = image.height
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            let p = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
            for j in 0..<(w * h) {
                let r = Int(p[j * 4]), g = Int(p[j * 4 + 1]), b = Int(p[j * 4 + 2])
                worst = max(worst, abs(r - g), abs(g - b), abs(r - b))
            }
        }
        return worst
    }

    // MARK: Redact PDF

    func testRedactRemovesTextForGood() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "secret.pdf", pages: 3, textPrefix: "Section")
        XCTAssertFalse(try XCTUnwrap(PDFDocument(url: pdf)).findString("brown fox", withOptions: .caseInsensitive).isEmpty)
        let out = try await runTool("redact-pdf", [pdf], into: dir, set: ["terms=Brown Fox"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 3)
        XCTAssertTrue(result.findString("brown fox", withOptions: .caseInsensitive).isEmpty)
        XCTAssertTrue(result.findString("brown", withOptions: .caseInsensitive).isEmpty)
        for i in 0..<3 {
            let text = result.page(at: i)?.string ?? ""
            XCTAssertFalse(text.lowercased().contains("brown"), "page \(i + 1) still has: \(text)")
        }
        XCTAssertTrue(report.notes.contains { $0.contains("3 matches on 3 pages") }, "\(report.notes)")
    }

    func testRedactEmailsLeavesOtherPagesAsText() async throws {
        let pdf = textPDF(["Contact jane.doe@example.com today", "Nothing to see here"])
        let out = try await runTool("redact-pdf", [pdf], into: dir, set: ["emails=true"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 2)
        XCTAssertTrue(result.findString("jane.doe", withOptions: .caseInsensitive).isEmpty)
        XCTAssertFalse((result.page(at: 0)?.string ?? "").contains("example.com"))
        XCTAssertTrue((result.page(at: 1)?.string ?? "").contains("Nothing to see here"), "untouched page should stay text")
        XCTAssertTrue(report.notes.contains { $0.contains("1 match on 1 page") }, "\(report.notes)")
    }

    func testRedactCardAndPhoneNumbers() async throws {
        let pdf = textPDF(["Card 4111 1111 1111 1111 on file", "Call +1 415 555 0132 now", "Order 42 shipped today"])
        let out = try await runTool("redact-pdf", [pdf], into: dir, set: ["cardNumbers=true", "phoneNumbers=true"])
        let result = try doc(out[0])
        XCTAssertTrue(result.findString("4111", withOptions: []).isEmpty)
        XCTAssertTrue(result.findString("0132", withOptions: []).isEmpty)
        XCTAssertTrue((result.page(at: 2)?.string ?? "").contains("Order 42 shipped"), "other pages keep their text")
    }

    func testRedactWholePage() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3, textPrefix: "Section")
        let out = try await runTool("redact-pdf", [pdf], into: dir, set: ["mode=pages", "pages=2"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 3)
        XCTAssertTrue((result.page(at: 1)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertTrue(result.findString("Section 2", withOptions: []).isEmpty)
        XCTAssertTrue((result.page(at: 0)?.string ?? "").contains("Section 1"))
    }

    func testRedactArea() async throws {
        // The fixture's text sits 120 pt above the bottom of a 792 pt page: cover the bottom fifth.
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1, textPrefix: "Section")
        let out = try await runTool("redact-pdf", [pdf], into: dir, set: ["mode=area", "areaY=0.8", "areaHeight=0.2"])
        let result = try doc(out[0])
        XCTAssertTrue(result.findString("quick brown", withOptions: []).isEmpty)
    }

    func testRedactNothingFoundIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 2)
        let out = try await runTool("redact-pdf", [pdf], into: dir, set: ["terms=zebra"])
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    func testRedactWithNothingToLookForFails() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let out = try await runTool("redact-pdf", [pdf], into: dir)
        XCTAssertTrue(out[0].isFailed, "\(out[0])")
    }

    // MARK: Fill & Flatten Forms

    private func formPDF() throws -> URL {
        let base = try Fixtures.pdf(in: dir, name: "base.pdf", pages: 1, textPrefix: "Form")
        let form = try XCTUnwrap(PDFDocument(url: base))
        let page = try XCTUnwrap(form.page(at: 0))
        let name = PDFAnnotation(bounds: CGRect(x: 72, y: 600, width: 260, height: 26), forType: .widget, withProperties: nil)
        name.widgetFieldType = .text
        name.fieldName = "FullName"
        name.widgetStringValue = ""
        page.addAnnotation(name)
        let agree = PDFAnnotation(bounds: CGRect(x: 72, y: 550, width: 18, height: 18), forType: .widget, withProperties: nil)
        agree.widgetFieldType = .button
        agree.widgetControlType = .checkBoxControl
        agree.fieldName = "Agree"
        page.addAnnotation(agree)
        let url = dir.appendingPathComponent("form.pdf")
        XCTAssertTrue(form.write(to: url))
        return url
    }

    func testFillAndFlattenForm() async throws {
        let form = try formPDF()
        let out = try await runTool("fill-flatten-forms", [form], into: dir, set: ["values=FullName = Jane Doe; Agree = yes"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertTrue(report.text?.contains("FullName") ?? false, report.text ?? "no text")
        XCTAssertTrue(report.text?.contains("Agree") ?? false, report.text ?? "no text")
        let result = try doc(out[0])
        let page = try XCTUnwrap(result.page(at: 0))
        XCTAssertTrue(page.annotations.allSatisfy { ($0.type ?? "") != "Widget" && ($0.type ?? "") != "/Widget" },
                      "fields should be gone: \(page.annotations.map { $0.type ?? "?" })")
        XCTAssertTrue(page.string?.contains("Jane Doe") ?? false, "answer should be on the page: \(page.string ?? "nil")")
        XCTAssertTrue(page.string?.contains("Form 1") ?? false, "page text should be kept")
    }

    func testFormFieldsAreListedWithoutFlattening() async throws {
        let form = try formPDF()
        let out = try await runTool("fill-flatten-forms", [form], into: dir, set: ["flatten=false"])
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertTrue(report.saved.isEmpty)
        XCTAssertTrue(report.text?.contains("FullName (text)") ?? false, report.text ?? "no text")
        XCTAssertTrue(report.text?.contains("Agree (checkbox)") ?? false, report.text ?? "no text")
    }

    func testFillUnknownFieldFails() async throws {
        let form = try formPDF()
        let out = try await runTool("fill-flatten-forms", [form], into: dir, set: ["values=Nickname = Jay"])
        let failure = try XCTUnwrap(out[0].failure, "\(out[0])")
        XCTAssertTrue(failure.suggestion?.contains("FullName") ?? false, "\(failure)")
    }

    func testFlattenWithoutFormIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let out = try await runTool("fill-flatten-forms", [pdf], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    // MARK: Add Page Numbers

    func testAddPageNumbersOfTotalSkippingCover() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 3, textPrefix: "Section")
        let out = try await runTool("add-page-numbers", [pdf], into: dir, set: ["format=page-n-of-total", "skipFirstPage=true"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 3)
        XCTAssertFalse(result.page(at: 0)?.string?.contains("Page 1 of 3") ?? false)
        XCTAssertTrue(result.page(at: 1)?.string?.contains("Page 2 of 3") ?? false, result.page(at: 1)?.string ?? "nil")
        XCTAssertTrue(result.page(at: 2)?.string?.contains("Page 3 of 3") ?? false, result.page(at: 2)?.string ?? "nil")
        XCTAssertTrue(result.page(at: 1)?.string?.contains("Section 2") ?? false, "page text should be kept")
    }

    func testAddPageNumbersStartAtAndTopRight() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 2, textPrefix: "Section")
        let out = try await runTool("add-page-numbers", [pdf], into: dir, set: ["format=n-of-total", "startAt=5", "position=top-right"])
        let result = try doc(out[0])
        let page = try XCTUnwrap(result.page(at: 1))
        XCTAssertTrue(page.string?.contains("6 / 6") ?? false, page.string ?? "nil")
        // The number is in the top-right quarter of the page.
        let selection = try XCTUnwrap(result.findString("6 / 6", withOptions: []).first)
        let bounds = selection.bounds(for: page)
        XCTAssertGreaterThan(bounds.minX, 306)
        XCTAssertGreaterThan(bounds.minY, 600)
    }

    // MARK: Crop PDF

    func testCropByMargins() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 2)
        let out = try await runTool("crop-pdf", [pdf], into: dir, set: ["mode=margins", "top=72", "bottom=72", "left=72", "right=72"])
        let result = try doc(out[0])
        for i in 0..<2 {
            let crop = try XCTUnwrap(result.page(at: i)).bounds(for: .cropBox)
            XCTAssertEqual(crop.width, 468, accuracy: 0.5)
            XCTAssertEqual(crop.height, 648, accuracy: 0.5)
            XCTAssertEqual(crop.minX, 72, accuracy: 0.5)
        }
    }

    func testCropAutoTrimsWhiteMargins() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let out = try await runTool("crop-pdf", [pdf], into: dir, set: ["padding=10"])
        let result = try doc(out[0])
        let page = try XCTUnwrap(result.page(at: 0))
        let crop = page.bounds(for: .cropBox)
        // The only content is one line of 18 pt text starting at (72, 120).
        XCTAssertLessThan(crop.height, 60)
        XCTAssertLessThan(crop.width, 612)
        XCTAssertEqual(crop.minX, 62, accuracy: 4)
        XCTAssertTrue(page.string?.contains("quick brown fox") ?? false)
    }

    func testCropZeroMarginsIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let out = try await runTool("crop-pdf", [pdf], into: dir, set: ["mode=margins", "top=0", "bottom=0", "left=0", "right=0"])
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    // MARK: Grayscale PDF

    func testGrayscaleKeepsTextAndRemovesColour() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "colour.pdf", pages: 1, withPhotos: true)
        XCTAssertGreaterThan(try maxColourDifference(try XCTUnwrap(PDFDocument(url: pdf))), 40)
        let out = try await runTool("grayscale-pdf", [pdf], into: dir)
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 1)
        XCTAssertLessThanOrEqual(try maxColourDifference(result), 16)
        XCTAssertTrue(result.page(at: 0)?.string?.contains("quick brown fox") ?? false
                      || out[0].report?.notes.contains { $0.contains("rendered") } ?? false,
                      "vector conversion keeps the text; the fallback says it rendered the pages")
    }

    func testGrayscaleAsImages() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "colour.pdf", pages: 2, withPhotos: true)
        let out = try await runTool("grayscale-pdf", [pdf], into: dir, set: ["method=images", "dpi=100"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 2)
        XCTAssertLessThanOrEqual(try maxColourDifference(result), 16)
        let size = try XCTUnwrap(result.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, 612, accuracy: 1)
    }

    func testGrayscaleOfGrayPDFIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 1)
        let out = try await runTool("grayscale-pdf", [pdf], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    // MARK: Web Page to PDF

    private func htmlPage(paragraphs: Int) throws -> URL {
        var html = "<!doctype html><html><head><meta charset='utf-8'><title>Test</title></head><body style='font: 16px Helvetica'>"
        html += "<h1>Hello FileCaddy</h1>"
        for i in 1...paragraphs {
            html += "<p>Paragraph \(i). The quick brown fox jumps over the lazy dog, again and again, until the page is long.</p>"
        }
        html += "</body></html>"
        let url = dir.appendingPathComponent("page.html")
        try Data(html.utf8).write(to: url)
        return url
    }

    func testWebPageToA4Pages() async throws {
        let html = try htmlPage(paragraphs: 120)
        let out = try await runTool("web-to-pdf", [html], into: dir)
        let result = try doc(out[0])
        XCTAssertGreaterThanOrEqual(result.pageCount, 2)
        let size = try XCTUnwrap(result.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, 595.28, accuracy: 1)
        XCTAssertEqual(size.height, 841.89, accuracy: 1)
        XCTAssertTrue(result.page(at: 0)?.string?.contains("Hello FileCaddy") ?? false, result.page(at: 0)?.string ?? "nil")
        XCTAssertEqual(out[0].report?.saved.first?.lastPathComponent, "page.pdf")
    }

    func testWeblocToOneLongPage() async throws {
        let html = try htmlPage(paragraphs: 40)
        let webloc = dir.appendingPathComponent("Saved Link.webloc")
        let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": html.absoluteString], format: .xml, options: 0)
        try plist.write(to: webloc)
        let out = try await runTool("web-to-pdf", [webloc], into: dir, set: ["pageSize=single"])
        let result = try doc(out[0])
        XCTAssertEqual(result.pageCount, 1)
        let size = try XCTUnwrap(result.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertGreaterThan(size.height, size.width)
        XCTAssertTrue(result.findString("Paragraph 40", withOptions: []).count == 1)
    }

    func testTypedAddressesBecomeLinkFiles() throws {
        XCTAssertEqual(try WebLinks.address(from: "  example.com/blog/post  ").absoluteString, "https://example.com/blog/post")
        XCTAssertEqual(try WebLinks.address(from: "http://localhost:8080/x").absoluteString, "http://localhost:8080/x")
        for bad in ["", "hello", "two words.com", "ftp://example.com/file", "file:///etc/hosts", "https://"] {
            XCTAssertThrowsError(try WebLinks.address(from: bad), bad)
        }
        let file = try WebLinks.makeLinkFile(for: "https://www.example.com/blog/post-1?x=1")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        XCTAssertEqual(file.lastPathComponent, "example.com blog post-1.webloc")
        XCTAssertTrue(WebLinks.isTyped(file))
        XCTAssertFalse(WebLinks.isTyped(dir.appendingPathComponent("Saved Link.webloc")))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any]
        XCTAssertEqual(plist?["URL"] as? String, "https://www.example.com/blog/post-1?x=1")
    }

    func testWebToPDFSkipsOtherFiles() async throws {
        let txt = dir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: txt)
        let out = try await runTool("web-to-pdf", [txt], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    // MARK: Extract Images from PDF

    private func jpegData(width: Int, height: Int) -> Data {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, Fixtures.cgImage(width: width, height: height, seed: 7),
                                   [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testExtractEmbeddedImagesAtNativeSize() async throws {
        let jpeg = jpegData(width: 800, height: 600)
        let jpegImage = CGImage(jpegDataProviderSource: CGDataProvider(data: jpeg as CFData)!, decode: nil,
                                shouldInterpolate: true, intent: .defaultIntent)!
        let raw = Fixtures.cgImage(width: 300, height: 200, seed: 3)
        let tiny = Fixtures.cgImage(width: 10, height: 10, seed: 5)

        let url = dir.appendingPathComponent("photos.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        ctx.draw(jpegImage, in: CGRect(x: 36, y: 400, width: 400, height: 300))
        ctx.draw(raw, in: CGRect(x: 36, y: 100, width: 150, height: 100))
        ctx.draw(tiny, in: CGRect(x: 300, y: 100, width: 10, height: 10))
        ctx.endPDFPage()
        ctx.beginPDFPage(nil)
        ctx.draw(jpegImage, in: CGRect(x: 36, y: 400, width: 200, height: 150))
        ctx.endPDFPage()
        ctx.closePDF()

        let out = try await runTool("extract-pdf-images", [url], into: dir)
        let report = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(report.saved.count, 2, "\(report.saved.map(\.lastPathComponent)) \(report.notes)")
        let jpg = try XCTUnwrap(report.saved.first { $0.pathExtension == "jpg" }, "\(report.saved)")
        let png = try XCTUnwrap(report.saved.first { $0.pathExtension == "png" }, "\(report.saved)")
        let jpgSize = try XCTUnwrap(ImageIOSupport.pixelSize(jpg))
        XCTAssertEqual(jpgSize.width, 800)
        XCTAssertEqual(jpgSize.height, 600)
        XCTAssertEqual(try Data(contentsOf: jpg), jpeg, "the JPEG should be copied as stored, not re-encoded")
        let pngSize = try XCTUnwrap(ImageIOSupport.pixelSize(png))
        XCTAssertEqual(pngSize.width, 300)
        XCTAssertEqual(pngSize.height, 200)
        XCTAssertNoThrow(try ImageIOSupport.load(png))
        XCTAssertTrue(jpg.lastPathComponent.hasPrefix("photos-page-01-image-"), jpg.lastPathComponent)
        XCTAssertTrue(report.notes.contains { $0.contains("smaller than 50 px") }, "\(report.notes)")
    }

    func testExtractImagesFromTextPDFIsSkipped() async throws {
        let pdf = try Fixtures.pdf(in: dir, name: "doc.pdf", pages: 2)
        let out = try await runTool("extract-pdf-images", [pdf], into: dir)
        XCTAssertTrue(out[0].isSkipped, "\(out[0])")
    }

    func testBrokenPDFFailsInBatchDTools() async throws {
        let bad = try Fixtures.broken(in: dir, name: "bad.pdf")
        for id in ["redact-pdf", "fill-flatten-forms", "add-page-numbers", "crop-pdf", "grayscale-pdf", "extract-pdf-images"] {
            let out = try await runTool(id, [bad], into: dir, set: id == "redact-pdf" ? ["terms=x"] : [])
            XCTAssertTrue(out[0].isFailed, "\(id): \(out[0])")
        }
    }
}
