import CoreGraphics
import CoreText
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import XCTest

/// Next 50, week 4: PDF to Excel, Passport Photo, Enhance Photos, PDF to PowerPoint, PDF to EPUB,
/// Split Image and JWT Decoder, run through the real job pipeline on files drawn in code. Real
/// faces can't be drawn, so Passport Photo is checked through its "no face" path and its drawing.
final class Next50Week4Tests: XCTestCase {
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

    private typealias C = ImageBatchCTests

    private func onlyReport(_ outcomes: [ItemOutcome], file: StaticString = #filePath, line: UInt = #line) throws -> ItemReport {
        XCTAssertEqual(outcomes.count, 1, file: file, line: line)
        let first = try XCTUnwrap(outcomes.first, file: file, line: line)
        return try XCTUnwrap(first.report, "\(first)", file: file, line: line)
    }

    private func save(_ image: CGImage, _ name: String, orientation: Int = 1) throws -> URL {
        let url = inDir.appendingPathComponent(name)
        let type = url.pathExtension.lowercased() == "png" ? "public.png" : "public.jpeg"
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2024:07:14 10:30:00"],
        ]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func assertColor(_ c: ImageBatchCTests.RGBA, _ expected: (Int, Int, Int), file: StaticString = #filePath, line: UInt = #line) {
        let ok = abs(c.r - expected.0) <= 6 && abs(c.g - expected.1) <= 6 && abs(c.b - expected.2) <= 6
        XCTAssertTrue(ok, "got \(c), expected \(expected)", file: file, line: line)
    }

    private static func mean(_ image: CGImage) -> (r: Double, g: Double, b: Double) {
        let p = C.pixels(image)
        var r = 0.0, g = 0.0, b = 0.0
        let n = Double(p.width * p.height)
        for i in stride(from: 0, to: p.data.count, by: 4) {
            r += Double(p.data[i]); g += Double(p.data[i + 1]); b += Double(p.data[i + 2])
        }
        return (r / n, g / n, b / n)
    }

    // MARK: PDF fixtures

    /// A one-page PDF with a title, a four-column table (optionally with drawn grid lines) and a
    /// sentence under it.
    private func tablePDF(_ name: String = "statement.pdf", grid: Bool = false, pages: Int = 1) throws -> URL {
        let url = inDir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        let columns: [CGFloat] = [72, 160, 360, 460]
        for page in 1...pages {
            ctx.beginPDFPage(nil)
            Fixtures.drawText("Account statement, page \(page)", in: ctx, at: CGPoint(x: 72, y: 720), size: 18)
            let rows = [["Date", "Description", "Amount", "Balance"],
                        ["0\(page)/06", "Coffee shop", "-3.50", "1,196.50"],
                        ["1\(page)/06", "Salary June", "2,500.00", "3,696.50"],
                        ["2\(page)/06", "Rent", "1,200.00", "2,496.50"]]
            for (r, row) in rows.enumerated() {
                let y = 660 - CGFloat(r) * 22
                for (c, cell) in row.enumerated() { Fixtures.drawText(cell, in: ctx, at: CGPoint(x: columns[c], y: y), size: 11) }
            }
            if grid {
                ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
                ctx.setLineWidth(0.5)
                for k in 0...4 { ctx.stroke(CGRect(x: 66, y: 676 - CGFloat(k) * 22 - 0.25, width: 474, height: 0.5)) }
                for x in [66, 154, 354, 454, 540] as [CGFloat] {
                    ctx.move(to: CGPoint(x: x, y: 676)); ctx.addLine(to: CGPoint(x: x, y: 588)); ctx.strokePath()
                }
            }
            Fixtures.drawText("Thank you for banking with us.", in: ctx, at: CGPoint(x: 72, y: 500), size: 11)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    // MARK: PDF to Excel

    func testPDFToExcelFindsTheTable() async throws {
        let pdf = try tablePDF()
        let report = try onlyReport(try await runTool("pdf-to-excel", [pdf], into: outDir))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.pathExtension, "xlsx")
        let sheets = try XLSXWorkbook.read(Data(contentsOf: out))
        XCTAssertEqual(sheets.count, 1)
        let rows = sheets[0].rows
        XCTAssertEqual(rows.first, ["Date", "Description", "Amount", "Balance"])
        XCTAssertEqual(rows.count, 4, "\(rows)")
        XCTAssertEqual(rows[1].first, "01/06")
        XCTAssertEqual(Double(rows[1][2]), -3.5)
        XCTAssertEqual(rows[1][1], "Coffee shop")
        XCTAssertEqual(Double(rows[2][2]), 2500)        // a real number, not "2,500.00"
        XCTAssertEqual(Double(rows[3][3]), 2496.5)
        XCTAssertFalse(rows.flatMap { $0 }.contains { $0.contains("Thank you") }, "text outside the table stays out")
    }

    func testPDFToExcelUsesDrawnLinesAndCombinesPages() async throws {
        let pdf = try tablePDF("ruled.pdf", grid: true, pages: 3)
        let report = try onlyReport(try await runTool("pdf-to-excel", [pdf], into: outDir, preset: "Bank statement"))
        let sheets = try XLSXWorkbook.read(Data(contentsOf: try XCTUnwrap(report.saved.first)))
        XCTAssertEqual(sheets.count, 1)
        let rows = sheets[0].rows
        // One header, then three rows from each page.
        XCTAssertEqual(rows.count, 10, "\(rows)")
        XCTAssertEqual(rows.filter { $0.first == "Date" }.count, 1)
        XCTAssertEqual(rows.last?.first, "23/06")
        XCTAssertTrue(rows.allSatisfy { $0.count == 4 })
    }

    func testPDFToExcelCSVAndPages() async throws {
        let pdf = try tablePDF()
        let csv = try onlyReport(try await runTool("pdf-to-excel", [pdf], into: outDir, preset: "CSV"))
        let text = try String(contentsOf: try XCTUnwrap(csv.saved.first), encoding: .utf8)
        XCTAssertTrue(text.contains("Coffee shop"), text)
        XCTAssertTrue(text.contains("2500.00"), text)
        let whole = try onlyReport(try await runTool("pdf-to-excel", [pdf], into: outDir, preset: "Whole pages"))
        let rows = try XLSXWorkbook.read(Data(contentsOf: try XCTUnwrap(whole.saved.first)))[0].rows
        XCTAssertTrue(rows.flatMap { $0 }.contains { $0.contains("Thank you") })
        XCTAssertTrue(rows.flatMap { $0 }.contains { $0.contains("Account statement") })
    }

    func testPDFToExcelReadsAScannedTable() async throws {
        // A picture of a table, no text layer.
        let width = 1700, height = 2200
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let bctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                           bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        bctx.setFillColor(CGColor(gray: 1, alpha: 1))
        bctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let rows = [["ITEM", "QTY", "PRICE"], ["APPLES", "12", "4.50"], ["PEARS", "30", "9.75"]]
        for (r, row) in rows.enumerated() {
            for (c, cell) in row.enumerated() {
                Fixtures.drawText(cell, in: bctx, at: CGPoint(x: 150 + c * 500, y: 1900 - r * 110), size: 64)
            }
        }
        let image = try XCTUnwrap(bctx.makeImage())
        let url = inDir.appendingPathComponent("scan.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        ctx.draw(image, in: box)
        ctx.endPDFPage()
        ctx.closePDF()

        let report = try onlyReport(try await runTool("pdf-to-excel", [url], into: outDir))
        XCTAssertTrue(report.notes.joined().contains("text recognition"), "\(report.notes)")
        let sheet = try XLSXWorkbook.read(Data(contentsOf: try XCTUnwrap(report.saved.first)))[0]
        let cells = sheet.rows.flatMap { $0 }
        XCTAssertTrue(cells.contains("APPLES"), "\(sheet.rows)")
        XCTAssertTrue(cells.contains("9.75"), "\(sheet.rows)")
        XCTAssertGreaterThanOrEqual(sheet.rows.map(\.count).max() ?? 0, 3)

        // With scans turned off there's nothing to read, and it says so.
        let off = try await runTool("pdf-to-excel", [url], into: outDir, set: ["readScans=false"])
        XCTAssertTrue(off.first?.failure?.message.contains("no text") == true, "\(off)")
    }

    func testPDFToExcelBrokenFile() async throws {
        let broken = try Fixtures.broken(in: inDir, name: "broken.pdf")
        let outcome = try await runTool("pdf-to-excel", [broken], into: outDir)
        XCTAssertTrue(outcome.first?.isFailed == true)
    }

    // MARK: PDF to PowerPoint

    func testPDFToPowerPointPicturesAndEditableText() async throws {
        let pdf = try Fixtures.pdf(in: inDir, name: "talk.pdf", pages: 3)
        let pictures = try onlyReport(try await runTool("pdf-to-powerpoint", [pdf], into: outDir))
        let pptx = try XCTUnwrap(pictures.saved.first)
        XCTAssertEqual(pptx.pathExtension, "pptx")
        let zip = try PackageZipReader(url: pptx)
        XCTAssertEqual(zip.entries.filter { $0.name.hasPrefix("ppt/slides/slide") }.count, 3)
        XCTAssertEqual(zip.entries.filter { $0.name.hasPrefix("ppt/media/") }.count, 3)
        let pres = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "ppt/presentation.xml"))))
        XCTAssertEqual(pres.descendants("sldSz").first?.attribute("cx"), String(612 * 12_700))
        XCTAssertEqual(pres.descendants("sldSz").first?.attribute("cy"), String(792 * 12_700))
        // The slide picture is a real JPEG of the page.
        let media = try XCTUnwrap(zip.data(named: "ppt/media/image1.jpeg"))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(media as CFData, nil))
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let slide1 = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "ppt/slides/slide1.xml"))))
        XCTAssertTrue(slide1.descendants("t").isEmpty)

        let editable = try onlyReport(try await runTool("pdf-to-powerpoint", [pdf], into: outDir, preset: "Editable text"))
        let zip2 = try PackageZipReader(url: try XCTUnwrap(editable.saved.first))
        let text = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip2.data(named: "ppt/slides/slide2.xml")))).descendants("t").map(\.text).joined()
        XCTAssertTrue(text.contains("Page 2 of 3"), text)
        XCTAssertTrue(text.contains("lazy dog"), text)
    }

    // MARK: PDF to EPUB

    func testPDFToEPUBMakesChaptersAndKeepsPictures() async throws {
        let url = inDir.appendingPathComponent("book.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        let photo = Fixtures.cgImage(width: 600, height: 400)
        for chapter in 1...3 {
            ctx.beginPDFPage(nil)
            Fixtures.drawText("Chapter \(chapter)", in: ctx, at: CGPoint(x: 72, y: 640), size: 28)
            for k in 0..<6 {
                Fixtures.drawText("This is line \(k + 1) of chapter \(chapter), with ordinary words that wrap", in: ctx,
                                  at: CGPoint(x: 72, y: 590 - CGFloat(k) * 15), size: 11)
            }
            if chapter == 2 { ctx.draw(photo, in: CGRect(x: 72, y: 200, width: 300, height: 200)) }
            ctx.endPDFPage()
        }
        ctx.closePDF()

        let report = try onlyReport(try await runTool("pdf-to-epub", [url], into: outDir))
        let epub = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(epub.pathExtension, "epub")
        let zip = try PackageZipReader(url: epub)
        XCTAssertEqual(zip.entries.first?.name, "mimetype")
        let book = try EPUBBook.read(zip)
        XCTAssertEqual(book.chapters.map(\.title), ["Chapter 1", "Chapter 2", "Chapter 3"])
        let chapter2 = String(decoding: try XCTUnwrap(zip.data(named: book.chapters[1].path)), as: UTF8.self)
        XCTAssertTrue(chapter2.contains("line 6 of chapter 2"))
        XCTAssertTrue(chapter2.contains("<img src=\"../images/page-2-1."), chapter2)
        XCTAssertEqual(zip.entries.filter { $0.name.hasPrefix("OEBPS/images/") }.count, 1)

        let textOnly = try onlyReport(try await runTool("pdf-to-epub", [url], into: outDir, preset: "Text only"))
        let zip2 = try PackageZipReader(url: try XCTUnwrap(textOnly.saved.first))
        XCTAssertTrue(zip2.entries.filter { $0.name.hasPrefix("OEBPS/images/") }.isEmpty)
    }

    func testPDFToEPUBRefusesScans() async throws {
        let scan = try Fixtures.scannedPDF(in: inDir)
        let outcome = try await runTool("pdf-to-epub", [scan], into: outDir)
        let failure = try XCTUnwrap(outcome.first?.failure)
        XCTAssertTrue(failure.suggestion?.contains("Make PDF Searchable") == true, failure.description)
    }

    // MARK: Enhance Photos

    func testEnhanceLooks() async throws {
        let photo = try save(Fixtures.cgImage(width: 400, height: 300), "photo.jpg")
        let source = try C.upright(photo)

        let bw = try onlyReport(try await runTool("enhance-photos", [photo], into: outDir, preset: "Black & white"))
        let grey = try C.upright(try XCTUnwrap(bw.saved.first))
        XCTAssertEqual(grey.width, 400)
        for (x, y) in [(10, 10), (200, 150), (390, 290)] {
            let p = C.pixel(grey, x, y)
            XCTAssertLessThanOrEqual(max(abs(p.r - p.g), abs(p.g - p.b)), 6, "\(p)")
        }
        // Metadata kept.
        let exif = ImageIOSupport.properties(try XCTUnwrap(bw.saved.first))[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, "2024:07:14 10:30:00")

        let inv = try onlyReport(try await runTool("enhance-photos", [photo], into: outDir, set: ["effect=\"invert\"", "format=\"png\""]))
        let inverted = try C.upright(try XCTUnwrap(inv.saved.first))
        let a = C.pixel(source, 50, 60), b = C.pixel(inverted, 50, 60)
        XCTAssertEqual(Double(a.r + b.r), 255, accuracy: 6)
        XCTAssertEqual(Double(a.g + b.g), 255, accuracy: 6)
        XCTAssertEqual(Double(a.b + b.b), 255, accuracy: 6)

        let warm = try onlyReport(try await runTool("enhance-photos", [photo], into: outDir, preset: "Warmer"))
        let before = Self.mean(source), after = Self.mean(try C.upright(try XCTUnwrap(warm.saved.first)))
        XCTAssertGreaterThan(after.r - after.b, before.r - before.b + 5)

        let sepia = try onlyReport(try await runTool("enhance-photos", [photo], into: outDir, preset: "Sepia"))
        let s = Self.mean(try C.upright(try XCTUnwrap(sepia.saved.first)))
        XCTAssertGreaterThan(s.r, s.b)
    }

    func testAutoEnhanceBrightensADullPhotoAndKeepsItUpright() async throws {
        // A dark, flat photo stored sideways (orientation 6), as phones do.
        let w = 300, h = 200
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for x in 0..<w {
            let v = 40 + CGFloat(x % 60) / 3
            ctx.setFillColor(CGColor(colorSpace: space, components: [v / 255, (v + 6) / 255, (v - 4) / 255, 1])!)
            ctx.fill(CGRect(x: x, y: 0, width: 1, height: h))
        }
        let url = try save(try XCTUnwrap(ctx.makeImage()), "dull.jpg", orientation: 6)
        let report = try onlyReport(try await runTool("enhance-photos", [url], into: outDir))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertTrue(out.lastPathComponent.contains("-enhanced"))
        let result = try C.upright(out)
        XCTAssertEqual(result.width, 200)        // turned upright
        XCTAssertEqual(result.height, 300)
        XCTAssertEqual(C.orientation(out), 1)
        XCTAssertGreaterThan(Self.mean(result).g, Self.mean(try C.upright(url)).g + 5)
    }

    // MARK: Split Image

    func testSplitImageInstagramGrid() async throws {
        let image = C.quadrants(width: 1600, height: 1200)
        let url = try save(image, "wide.png")
        let report = try onlyReport(try await runTool("split-image", [url], into: outDir))
        XCTAssertEqual(report.saved.count, 9)
        let names = report.saved.map(\.lastPathComponent).sorted()
        XCTAssertEqual(names.first, "wide-post-1.png")
        XCTAssertEqual(names.last, "wide-post-9.png")
        for file in report.saved {
            let tile = try C.upright(file)
            XCTAssertEqual(tile.width, 400)
            XCTAssertEqual(tile.height, 400)
        }
        // post-9 is the top-left tile: the square crop starts 200 px in, in the red quadrant.
        let topLeft = try C.upright(outDir.appendingPathComponent("wide-post-9.png"))
        assertColor(C.pixel(topLeft, 5, 5), (255, 0, 0))
        // post-1 is the bottom-right tile: white.
        let bottomRight = try C.upright(outDir.appendingPathComponent("wide-post-1.png"))
        assertColor(C.pixel(bottomRight, 395, 395), (255, 255, 255))
    }

    func testSplitImageCustomGridAndPoster() async throws {
        let url = try save(Fixtures.cgImage(width: 1000, height: 600), "photo.jpg")
        let grid = try onlyReport(try await runTool("split-image", [url], into: outDir,
                                                    set: ["rows=2", "columns=5", "tileShape=\"any\"", "numbering=\"reading\""]))
        XCTAssertEqual(grid.saved.count, 10)
        XCTAssertTrue(grid.saved.contains { $0.lastPathComponent == "photo-r2-c5.jpg" })
        let tile = try C.upright(try XCTUnwrap(grid.saved.first { $0.lastPathComponent == "photo-r1-c1.jpg" }))
        XCTAssertEqual(tile.width, 200)
        XCTAssertEqual(tile.height, 300)

        let poster = try onlyReport(try await runTool("split-image", [url], into: outDir, preset: "Poster on A4"))
        let pdf = try XCTUnwrap(PDFDocument(url: try XCTUnwrap(poster.saved.first)))
        let a4 = try XCTUnwrap(PaperSize.named("a4"))
        let plan = ImageTiling.poster(imageWidth: 1000, imageHeight: 600, paperWidth: a4.width, paperHeight: a4.height,
                                      across: 3, marginMM: 8, overlapMM: 10)
        XCTAssertEqual(pdf.pageCount, plan.pages.count)
        XCTAssertEqual(pdf.pageCount, 9)          // 3 across, 3 down for a 5:3 picture on landscape A4
        let size = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(size.width, 841.89, accuracy: 0.5)
        XCTAssertEqual(size.height, 595.28, accuracy: 0.5)
    }

    // MARK: Passport Photo

    func testPassportPhotoNeedsAFace() async throws {
        let url = try save(Fixtures.cgImage(width: 800, height: 1000), "landscape.jpg")
        let outcome = try await runTool("passport-photo", [url], into: outDir)
        let failure = try XCTUnwrap(outcome.first?.failure, "\(outcome)")
        XCTAssertTrue(failure.message.contains("No face"), failure.description)
    }

    func testPassportPhotoDrawsTheRightSizes() async throws {
        let spec = try XCTUnwrap(PassportPhoto.spec("uk"))
        let face = PassportPhoto.Face(eyeY: 500, chinY: 750, crownY: 230, centerX: 400)
        let place = PassportPhoto.place(face, imageWidth: 800, imageHeight: 1200, spec: spec, dpi: 300)
        let photo = try XCTUnwrap(PassportPhotoTool.render(Fixtures.cgImage(width: 800, height: 1200), placement: place,
                                                           background: ImageToolSupport.srgb(1, 1, 1)))
        XCTAssertEqual(photo.width, 413)
        XCTAssertEqual(photo.height, 531)
        let jpg = outDir.appendingPathComponent("photo.jpg")
        try PassportPhotoTool.writeJPEG(photo, to: jpg, dpi: 300)
        let props = ImageIOSupport.properties(jpg)
        XCTAssertEqual((props[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue, 300)
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])

        let lab = outDir.appendingPathComponent("sheet.jpg")
        XCTAssertEqual(try PassportPhotoTool.labSheet(photo, spec: spec, dpi: 300, cutLines: true, to: lab), 8)
        let sheet = try C.upright(lab)
        XCTAssertEqual(max(sheet.width, sheet.height), 1800)
        XCTAssertEqual(min(sheet.width, sheet.height), 1200)

        let home = outDir.appendingPathComponent("sheet.pdf")
        XCTAssertGreaterThanOrEqual(try PassportPhotoTool.homeSheet(photo, spec: spec, cutLines: true, to: home), 20)
        let a4 = try XCTUnwrap(PDFDocument(url: home)?.page(at: 0)).bounds(for: .mediaBox).size
        XCTAssertEqual(min(a4.width, a4.height), 595.28, accuracy: 0.5)
    }

    // MARK: JWT Decoder

    static let token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJodHRwczovL2F1dGguZXhhbXBsZS5jb20iLCJzdWIiOiJ1c2VyXzhmMmMiLCJleHAiOjE3MDAwMDM2MDAsImlhdCI6MTcwMDAwMDAwMCwibmJmIjoxNzAwMDAwMDAwLCJyb2xlcyI6WyJhZG1pbiIsImVkaXRvciJdfQ.N2LXu3H7rzKa4Gdb1ArTgjV8PttyjJr6UbxLWfc_SBc"

    func testJWTDecoderReportsClaimsAndChecksTheSignature() async throws {
        let url = inDir.appendingPathComponent("login.txt")
        try Data("Authorization: Bearer \(Self.token)\n".utf8).write(to: url)
        let good = try onlyReport(try await runTool("jwt-decoder", [url], into: outDir, set: ["secret=\"filecaddy-example-secret\""]))
        XCTAssertTrue(good.notes.contains { $0.hasPrefix("Expired") }, "\(good.notes)")
        XCTAssertTrue(good.notes.contains { $0.hasPrefix("Signature verified") }, "\(good.notes)")
        let text = try String(contentsOf: try XCTUnwrap(good.saved.first), encoding: .utf8)
        XCTAssertTrue(text.contains("user_8f2c"))
        XCTAssertTrue(text.contains("Issuer: who made the token"))
        XCTAssertFalse(text.contains("filecaddy-example-secret"), "the secret never goes in the result")

        let bad = try onlyReport(try await runTool("jwt-decoder", [url], into: outDir, set: ["secret=\"wrong\""]))
        XCTAssertTrue(bad.notes.contains { $0.hasPrefix("Invalid signature") }, "\(bad.notes)")

        let json = try onlyReport(try await runTool("jwt-decoder", [url], into: outDir, preset: "JSON"))
        let parsed = try JSONSerialization.jsonObject(with: Data(contentsOf: try XCTUnwrap(json.saved.first))) as? [String: Any]
        XCTAssertEqual((parsed?["payload"] as? [String: Any])?["sub"] as? String, "user_8f2c")
    }

    func testJWTDecoderTypedTokensAndFilesWithout() async throws {
        let typed = inDir.appendingPathComponent("Token user.jwt")
        try Data("not.a-token".utf8).write(to: typed)
        let failed = try await runTool("jwt-decoder", [typed], into: outDir)
        XCTAssertTrue(failed.first?.isFailed == true, "\(failed)")

        let notes = inDir.appendingPathComponent("notes.txt")
        try Data("Nothing secret here.\n".utf8).write(to: notes)
        let skipped = try await runTool("jwt-decoder", [notes], into: outDir)
        XCTAssertTrue(skipped.first?.isSkipped == true, "\(skipped)")
    }
}
