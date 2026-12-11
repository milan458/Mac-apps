import Foundation
import XCTest
@testable import FitCore

// Next 50, week 4: the plain-Foundation parts of PDF to Excel (table finding), Passport Photo
// (country rules and placement), PDF to PowerPoint (PPTX writer), PDF to EPUB (EPUB writer),
// Split Image (tiles and poster pages) and JWT Decoder.

final class TableExtractionTests: XCTestCase {
    /// Words for a row of cells: each cell's text at its x, words split on spaces 3 pt apart.
    static func row(_ cells: [(String, Double)], top: Double, height: Double = 10) -> [PDFWord] {
        var out: [PDFWord] = []
        for (text, x0) in cells {
            var x = x0
            for word in text.split(separator: " ") {
                let w = Double(word.count) * 5
                out.append(PDFWord(String(word), x: x, top: top, width: w, height: height))
                x += w + 2.5
            }
        }
        return out
    }

    static func statement(top: Double = 100) -> [PDFWord] {
        var words = row([("Monthly statement for June", 50)], top: top - 40, height: 14)
        words += row([("Date", 50), ("Description", 120), ("Amount", 330), ("Balance", 420)], top: top)
        words += row([("01/06", 50), ("Coffee shop", 120), ("-3.50", 340), ("1,196.50", 420)], top: top + 14)
        words += row([("02/06", 50), ("Salary June", 120), ("2,500.00", 330), ("3,696.50", 420)], top: top + 28)
        words += row([("03/06", 50), ("Rent", 120), ("(1,200.00)", 325), ("2,496.50", 420)], top: top + 42)
        words += row([("Thank you for banking with us. Call us any time.", 50)], top: top + 90)
        return words
    }

    func testLinesAndCellsFromWords() {
        let lines = TableExtraction.lines(Self.statement())
        XCTAssertEqual(lines.count, 6)
        XCTAssertEqual(lines[0].segments.map(\.text), ["Monthly statement for June"])
        XCTAssertEqual(lines[1].segments.map(\.text), ["Date", "Description", "Amount", "Balance"])
        XCTAssertEqual(lines[2].segments.map(\.text), ["01/06", "Coffee shop", "-3.50", "1,196.50"])
    }

    func testFindsTheTableAndLeavesTheTextOut() throws {
        let tables = TableExtraction.tables(Self.statement().shuffled(), page: 2)
        XCTAssertEqual(tables.count, 1)
        let t = try XCTUnwrap(tables.first)
        XCTAssertEqual(t.page, 2)
        XCTAssertEqual(t.rows, [
            ["Date", "Description", "Amount", "Balance"],
            ["01/06", "Coffee shop", "-3.50", "1,196.50"],
            ["02/06", "Salary June", "2,500.00", "3,696.50"],
            ["03/06", "Rent", "(1,200.00)", "2,496.50"],
        ])
    }

    func testParagraphsAreNotTables() {
        var words: [PDFWord] = []
        for i in 0..<6 {
            words += Self.row([("This is a line of ordinary body text that runs across", 50 + Double(i % 2) * 3)], top: 100 + Double(i) * 13)
        }
        XCTAssertTrue(TableExtraction.tables(words).isEmpty)
    }

    func testEmptyCellsAndWrappedCells() throws {
        var words = Self.row([("Item", 50), ("Notes", 150), ("Qty", 320)], top: 100)
        words += Self.row([("Bolts", 50), ("Zinc plated", 150), ("40", 322)], top: 114)
        words += Self.row([("and washers", 150)], top: 125)          // wraps under "Zinc plated"
        words += Self.row([("Nuts", 50), ("12", 322)], top: 140)     // no notes
        let t = try XCTUnwrap(TableExtraction.tables(words).first)
        XCTAssertEqual(t.rows, [["Item", "Notes", "Qty"], ["Bolts", "Zinc plated and washers", "40"], ["Nuts", "", "12"]])
    }

    func testRulingLinesSetColumnsAndRows() throws {
        // A gridded table whose cells are only a word apart: the drawn lines split them.
        var words = Self.row([("A", 52), ("B", 62)], top: 100)
        words += Self.row([("1", 52), ("2", 62)], top: 120)
        words += Self.row([("first", 52)], top: 131)                // second line of cell A, row 2
        let rulings = [
            PDFRuling(vertical: true, position: 50, start: 98, end: 145),
            PDFRuling(vertical: true, position: 60, start: 98, end: 145),
            PDFRuling(vertical: true, position: 90, start: 98, end: 145),
            PDFRuling(vertical: false, position: 98, start: 50, end: 90),
            PDFRuling(vertical: false, position: 116, start: 50, end: 90),
            PDFRuling(vertical: false, position: 145, start: 50, end: 90),
        ]
        let t = try XCTUnwrap(TableExtraction.tables(words, rulings: rulings).first)
        XCTAssertEqual(t.rows, [["A", "B"], ["1 first", "2"]])
    }

    func testTwoTablesOnAPage() {
        var words = Self.statement(top: 100)
        words += Self.row([("Code", 50), ("Name", 200)], top: 300)
        words += Self.row([("X1", 50), ("Widget", 200)], top: 314)
        words += Self.row([("X2", 50), ("Gadget", 200)], top: 328)
        let tables = TableExtraction.tables(words)
        XCTAssertEqual(tables.count, 2)
        XCTAssertEqual(tables.last?.rows.first, ["Code", "Name"])
    }

    func testPageGridKeepsEveryLine() {
        let grid = TableExtraction.pageGrid(Self.statement())
        XCTAssertEqual(grid.count, 6)
        XCTAssertEqual(grid[0].first, "Monthly statement for June")
        XCTAssertEqual(grid[1], ["Date", "Description", "Amount", "Balance"])
        XCTAssertEqual(grid.map(\.count), [4, 4, 4, 4, 4, 4])
    }

    func testCombinedPagesDropRepeatedHeaders() {
        let a = TableExtraction.Table(rows: [["Date", "Amount"], ["1", "10"]], page: 0)
        let b = TableExtraction.Table(rows: [["Date ", "Amount"], ["2", "20"], ["3", "30", "x"]], page: 1)
        XCTAssertEqual(TableExtraction.combine([a, b]), [["Date", "Amount", ""], ["1", "10", ""], ["2", "20", ""], ["3", "30", "x"]])
    }

    func testCleanNumbers() {
        XCTAssertEqual(TableExtraction.cleanNumber("1,234.56"), "1234.56")
        XCTAssertEqual(TableExtraction.cleanNumber("(1,200.00)"), "-1200.00")
        XCTAssertEqual(TableExtraction.cleanNumber("1.234,56"), "1234.56")
        XCTAssertEqual(TableExtraction.cleanNumber("$ 99"), "99")
        XCTAssertEqual(TableExtraction.cleanNumber("-3.50"), "-3.50")
        XCTAssertEqual(TableExtraction.cleanNumber("12.50-"), "-12.50")
        XCTAssertEqual(TableExtraction.cleanNumber("007"), "007")
        XCTAssertEqual(TableExtraction.cleanNumber("01/06"), "01/06")
        XCTAssertEqual(TableExtraction.cleanNumber("Coffee"), "Coffee")
        XCTAssertTrue(XLSXWorkbook.looksLikeNumber(TableExtraction.cleanNumber("2,500.00")))
    }
}

final class PassportPhotoTests: XCTestCase {
    func testSpecsAreSane() throws {
        XCTAssertEqual(PassportPhoto.specs.map(\.id), ["us", "uk", "eu", "india", "india-visa", "canada"])
        for s in PassportPhoto.specs {
            XCTAssertLessThan(s.headMinMM, s.headMaxMM, s.id)
            XCTAssertLessThan(s.headMaxMM + s.topMarginMM, s.heightMM, s.id)
            XCTAssertTrue(["white", "lightgrey"].contains(s.background), s.id)
        }
        let us = try XCTUnwrap(PassportPhoto.spec("US"))
        XCTAssertEqual(us.pixels(dpi: 300).width, 600)
        XCTAssertEqual(us.pixels(dpi: 300).height, 600)
        XCTAssertEqual(us.sizeText, "2 × 2 in (51 × 51 mm)")
        let uk = try XCTUnwrap(PassportPhoto.spec("uk"))
        XCTAssertEqual(uk.pixels(dpi: 300).width, 413)
        XCTAssertEqual(uk.pixels(dpi: 300).height, 531)
        XCTAssertEqual(uk.sizeText, "35 × 45 mm")
        XCTAssertNil(PassportPhoto.spec("mars"))
    }

    func testHeadTopUsesHairWithinReason() {
        var face = PassportPhoto.Face(eyeY: 500, chinY: 700, crownY: nil, centerX: 400)
        XCTAssertEqual(face.headTopY, 290, accuracy: 0.001)        // usual proportions
        face.crownY = 260
        XCTAssertEqual(face.headTopY, 260, accuracy: 0.001)        // measured hair top
        face.crownY = 100
        XCTAssertEqual(face.headTopY, 230, accuracy: 0.001)        // big hair capped
        face.crownY = 450
        XCTAssertEqual(face.headTopY, 330, accuracy: 0.001)        // too low: at least 0.85×
    }

    func testPlacementMeetsEachCountrysRules() throws {
        let face = PassportPhoto.Face(eyeY: 900, chinY: 1300, crownY: 480, centerX: 1000)
        for spec in PassportPhoto.specs {
            let p = PassportPhoto.place(face, imageWidth: 2000, imageHeight: 3000, spec: spec, dpi: 300)
            XCTAssertEqual(p.width, spec.pixels(dpi: 300).width, spec.id)
            XCTAssertGreaterThanOrEqual(p.headMM, spec.headMinMM - 0.01, spec.id)
            XCTAssertLessThanOrEqual(p.headMM, spec.headMaxMM + 0.01, spec.id)
            if let lo = spec.eyeMinMM, let hi = spec.eyeMaxMM {
                XCTAssertGreaterThanOrEqual(p.eyeFromBottomMM, lo - 0.01, spec.id)
                XCTAssertLessThanOrEqual(p.eyeFromBottomMM, hi + 0.01, spec.id)
            }
            // Face centred, head below the top edge.
            XCTAssertEqual(face.centerX * p.scale + p.offsetX, Double(p.width) / 2, accuracy: 0.01, spec.id)
            XCTAssertGreaterThan(face.headTopY * p.scale + p.offsetY, 0, spec.id)
            XCTAssertTrue(p.uncoveredEdges.isEmpty, "\(spec.id): \(p.uncoveredEdges)")
        }
    }

    func testTightPhotoReportsUncoveredEdges() {
        // A selfie cropped right at the chin: nothing below it to fill the bottom of the photo.
        let face = PassportPhoto.Face(eyeY: 300, chinY: 480, crownY: 120, centerX: 250)
        let p = PassportPhoto.place(face, imageWidth: 500, imageHeight: 490, spec: PassportPhoto.spec("eu")!, dpi: 300)
        XCTAssertTrue(p.uncoveredEdges.contains("bottom"))
    }

    func testPrintSheets() {
        // 4×6 in prints are borderless and cut along lines; A4 at home needs margins.
        let us = PassportPhoto.sheet(photoWidthMM: 50.8, photoHeightMM: 50.8, sheetWidthMM: 101.6, sheetHeightMM: 152.4, gapMM: 0, marginMM: 0)
        XCTAssertEqual(us.photos.count, 6)
        let eu = PassportPhoto.sheet(photoWidthMM: 35, photoHeightMM: 45, sheetWidthMM: 101.6, sheetHeightMM: 152.4, gapMM: 0, marginMM: 0)
        XCTAssertEqual(eu.photos.count, 8)
        XCTAssertGreaterThan(eu.widthMM, eu.heightMM)
        let a4 = PassportPhoto.sheet(photoWidthMM: 35, photoHeightMM: 45, sheetWidthMM: 210, sheetHeightMM: 297, gapMM: 2, marginMM: 5)
        XCTAssertEqual(a4.photos.count, 30)
        // Every photo inside the sheet and none overlapping.
        for sheet in [us, eu, a4] {
            for (i, p) in sheet.photos.enumerated() {
                XCTAssertGreaterThanOrEqual(p.x, 0)
                XCTAssertLessThanOrEqual(p.x + sheet.photoWidthMM, sheet.widthMM + 0.001)
                XCTAssertLessThanOrEqual(p.y + sheet.photoHeightMM, sheet.heightMM + 0.001)
                for q in sheet.photos[(i + 1)...] {
                    let apart = q.x >= p.x + sheet.photoWidthMM || p.x >= q.x + sheet.photoWidthMM
                        || q.y >= p.y + sheet.photoHeightMM || p.y >= q.y + sheet.photoHeightMM
                    XCTAssertTrue(apart)
                }
            }
        }
    }
}

final class ImageTilingTests: XCTestCase {
    func testGridCoversEveryPixelOnce() {
        let area = ImageTiling.PixelRect(x: 0, y: 0, width: 1001, height: 700)
        let tiles = ImageTiling.grid(area, rows: 3, columns: 3)
        XCTAssertEqual(tiles.count, 9)
        XCTAssertEqual(tiles.filter { $0.row == 1 }.map(\.rect.width).reduce(0, +), 1001)
        XCTAssertEqual(tiles.filter { $0.column == 1 }.map(\.rect.height).reduce(0, +), 700)
        XCTAssertEqual(tiles.map { $0.rect.width * $0.rect.height }.reduce(0, +), 1001 * 700)
        // Instagram order: the bottom-right tile is posted first, the top-left last.
        XCTAssertEqual(tiles.first?.postOrder, 9)
        XCTAssertEqual(tiles.last?.postOrder, 1)
        XCTAssertEqual(tiles[1].rect.x, tiles[0].rect.width)
    }

    func testSquareTilesCropAroundTheCentre() {
        let crop = ImageTiling.crop(width: 4000, height: 3000, rows: 3, columns: 3, aspect: ImageTiling.tileAspect("square"))
        XCTAssertEqual(crop, ImageTiling.PixelRect(x: 500, y: 0, width: 3000, height: 3000))
        let wide = ImageTiling.crop(width: 3000, height: 1000, rows: 1, columns: 3, aspect: 1)
        XCTAssertEqual(wide, ImageTiling.PixelRect(x: 0, y: 0, width: 3000, height: 1000))
        let portrait = ImageTiling.crop(width: 3000, height: 3000, rows: 1, columns: 3, aspect: ImageTiling.tileAspect("4:5"))
        XCTAssertEqual(portrait.width, 3000)
        XCTAssertEqual(portrait.height, 1250)
        XCTAssertEqual(portrait.y, 875)
        XCTAssertNil(ImageTiling.tileAspect("any"))
    }

    func testPosterPagesOverlapAndCoverThePicture() throws {
        let a4 = PaperSize.named("a4")!
        let poster = ImageTiling.poster(imageWidth: 3000, imageHeight: 2000, paperWidth: a4.width, paperHeight: a4.height,
                                        across: 3, marginMM: 10, overlapMM: 10)
        XCTAssertGreaterThan(poster.pageWidth, poster.pageHeight)      // landscape for a wide picture
        XCTAssertEqual(poster.across, 3)
        XCTAssertEqual(poster.pages.count, poster.across * poster.down)
        XCTAssertEqual(poster.pages.first?.label, "A1")
        XCTAssertEqual(poster.down, 3)
        XCTAssertEqual(poster.pages.last?.label, "C3")
        // Overlap: page 2 starts before page 1 ends.
        let p1 = poster.pages[0].source, p2 = poster.pages[1].source
        XCTAssertLessThan(p2.x, p1.x + p1.width)
        XCTAssertEqual(p1.x + p1.width - p2.x, 10 * 72 / 25.4 * 3000 / (poster.widthMM * 72 / 25.4), accuracy: 0.5)
        // The last column and row reach the picture's edges.
        let last = try XCTUnwrap(poster.pages.last).source
        XCTAssertEqual(last.x + last.width, 3000, accuracy: 0.5)
        XCTAssertEqual(last.y + last.height, 2000, accuracy: 0.5)
        XCTAssertEqual(poster.heightMM / poster.widthMM, 2.0 / 3.0, accuracy: 0.001)
    }
}

final class PPTXWriterTests: XCTestCase {
    func testTextLinesGroupIntoBoxes() {
        func line(_ t: String, _ x: Double, _ top: Double, size: Double = 12) -> PPTXWriter.Line {
            PPTXWriter.Line(runs: [PPTXWriter.Run(t, size: size)], x: x, top: top, width: Double(t.count) * 6, height: size * 1.2)
        }
        let boxes = PPTXWriter.textBoxes([
            line("Big title", 72, 60, size: 32),
            line("First line of a paragraph", 72, 140), line("second line", 72, 155), line("third", 72, 170),
            line("Footnote far below", 72, 600, size: 8),
        ])
        XCTAssertEqual(boxes.count, 3)
        XCTAssertEqual(boxes[1].lines.count, 3)
        XCTAssertEqual(boxes[1].lineSpacing ?? 0, 15, accuracy: 0.001)
        XCTAssertNil(boxes[0].lineSpacing)
        XCTAssertEqual(boxes[1].y, 140)
    }

    func testSlideSizeStaysInPowerPointsLimits() {
        let letter = PPTXWriter.slideSize(width: 612, height: 792)
        XCTAssertEqual(letter.scale, 1)
        let huge = PPTXWriter.slideSize(width: 7200, height: 3600)
        XCTAssertEqual(huge.width, 56 * 72, accuracy: 0.01)
        XCTAssertEqual(huge.height, 28 * 72, accuracy: 0.01)
        let strip = PPTXWriter.slideSize(width: 600, height: 36)
        XCTAssertEqual(strip.height, 72, accuracy: 0.01)
    }

    func testWritesAValidPackage() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
        let box = PPTXWriter.textBoxes([PPTXWriter.Line(runs: [PPTXWriter.Run("Q3 results & <plans>", size: 24, bold: true, color: "1f2937", font: "Helvetica")],
                                                        x: 50, top: 40, width: 300, height: 30)])
        let slides = [PPTXWriter.Slide(picture: png, textBoxes: box), PPTXWriter.Slide(picture: png, pictureType: "jpeg")]
        let data = try PPTXWriter.write(slides, width: 792, height: 612, title: "Deck")
        let zip = try PackageZipReader(data: data)
        let names = Set(zip.entries.map(\.name))
        for part in ["[Content_Types].xml", "_rels/.rels", "ppt/presentation.xml", "ppt/_rels/presentation.xml.rels",
                     "ppt/slideMasters/slideMaster1.xml", "ppt/slideLayouts/slideLayout1.xml", "ppt/theme/theme1.xml",
                     "ppt/slides/slide1.xml", "ppt/slides/slide2.xml", "ppt/media/image1.png", "ppt/media/image2.jpeg",
                     "docProps/core.xml", "docProps/app.xml"] {
            XCTAssertTrue(names.contains(part), part)
        }
        // Every XML part parses.
        for e in zip.entries where e.name.hasSuffix(".xml") || e.name.hasSuffix(".rels") {
            XCTAssertNotNil(PackageXML.parse(try XCTUnwrap(zip.data(for: e))), e.name)
        }
        // Content types: every part has a type, by override or default extension.
        let types = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "[Content_Types].xml"))))
        let defaults = Set(types.all("Default").compactMap { $0.attribute("Extension") })
        let overrides = Set(types.all("Override").compactMap { $0.attribute("PartName") })
        for e in zip.entries where !e.name.hasSuffix("/") {
            let ext = e.name.components(separatedBy: ".").last ?? ""
            XCTAssertTrue(overrides.contains("/" + e.name) || defaults.contains(ext), e.name)
        }
        for o in overrides { XCTAssertTrue(names.contains(String(o.dropFirst())), o) }
        // Every relationship points at a part that exists.
        for e in zip.entries where e.name.hasSuffix(".rels") {
            let rels = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(for: e))))
            for r in rels.all("Relationship") {
                let target = try XCTUnwrap(OfficePackage.resolve(target: r.attribute("Target") ?? "", relationshipsPath: e.name.hasPrefix("_rels") ? "_rels/.rels" : e.name))
                XCTAssertTrue(names.contains(target), "\(e.name) → \(target)")
            }
        }
        // Slide size and slide list.
        let pres = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "ppt/presentation.xml"))))
        XCTAssertEqual(pres.descendants("sldSz").first?.attribute("cx"), "10058400")
        XCTAssertEqual(pres.descendants("sldSz").first?.attribute("cy"), "7772400")
        XCTAssertEqual(pres.descendants("sldId").count, 2)
        // The text box and its text, escaped.
        let slide1 = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "ppt/slides/slide1.xml"))))
        XCTAssertEqual(slide1.descendants("t").map(\.text), ["Q3 results & <plans>"])
        XCTAssertEqual(slide1.descendants("rPr").first?.attribute("sz"), "2400")
        XCTAssertEqual(slide1.descendants("rPr").first?.attribute("b"), "1")
        XCTAssertEqual(slide1.descendants("srgbClr").first?.attribute("val"), "1F2937")
        XCTAssertEqual(slide1.descendants("blip").first?.attribute("r:embed"), "rId2")
        XCTAssertEqual(slide1.descendants("off").last?.attribute("x"), String(50 * 12_700))
        XCTAssertEqual(try zip.data(named: "ppt/media/image1.png"), png)
        XCTAssertThrowsError(try PPTXWriter.write([], width: 100, height: 100))
    }
}

final class EPUBWriterTests: XCTestCase {
    func blocks() -> [MarkdownBlock] {
        [
            .heading(1, [MarkdownRun("The Book")]),
            .paragraph([MarkdownRun("Opening words.")]),
            .heading(2, [MarkdownRun("Chapter One")]),
            .paragraph([MarkdownRun("It was "), MarkdownRun("dark", bold: true), MarkdownRun(" & stormy.")]),
            .listItem(ordered: false, depth: 0, number: nil, [MarkdownRun("one")]),
            .listItem(ordered: false, depth: 1, number: nil, [MarkdownRun("one point one")]),
            .listItem(ordered: true, depth: 0, number: nil, [MarkdownRun("first")]),
            .heading(2, [MarkdownRun("Chapter Two")]),
            .table([[[MarkdownRun("A")], [MarkdownRun("B")]], [[MarkdownRun("1")], [MarkdownRun("2")]]]),
            .image(alt: "", source: "page-1-1.png"),
            .image(alt: "", source: "missing.png"),
        ]
    }

    func testChaptersSplitAtRepeatedHeadings() {
        let chapters = EPUBWriter.chapters(from: blocks(), title: "The Book")
        XCTAssertEqual(chapters.map(\.title), ["The Book", "Chapter One", "Chapter Two"])
        // Chapter headings become level 1.
        XCTAssertEqual(chapters[1].blocks.first, .heading(1, [MarkdownRun("Chapter One")]))
        let parts = EPUBWriter.chapters(from: (0..<30).map { _ in .paragraph([MarkdownRun(String(repeating: "x", count: 100))]) },
                                        title: "Notes", maxCharacters: 1000)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.map(\.title), ["Notes", "Notes (2)", "Notes (3)"])
    }

    func testXHTMLIsWellFormed() throws {
        let html = EPUBWriter.xhtml(blocks(), pictures: ["page-1-1.png"])
        let root = try XCTUnwrap(PackageXML.parse("<body>" + html + "</body>"))
        XCTAssertEqual(root.descendants("h1").count, 1)
        XCTAssertEqual(root.descendants("strong").map(\.text), ["dark"])
        XCTAssertEqual(root.descendants("ul").count, 2)        // nested list
        XCTAssertEqual(root.descendants("ol").count, 1)
        XCTAssertEqual(root.descendants("th").count, 2)
        XCTAssertEqual(root.descendants("img").map { $0.attribute("src") }, ["../images/page-1-1.png"])
        XCTAssertTrue(html.contains("&amp; stormy"))
    }

    func testPicturesKeepTheirPlaceAmongTheText() {
        let lines = [
            PDFTextLine(runs: [MarkdownRun("A paragraph that runs on")], page: 0, x: 72, top: 100, bottom: 112, pageHeight: 792, fontSize: 12),
            PDFTextLine(runs: [MarkdownRun("to the end of page one")], page: 0, x: 72, top: 114, bottom: 126, pageHeight: 792, fontSize: 12),
            PDFTextLine(runs: [MarkdownRun("Second page text.")], page: 1, x: 72, top: 100, bottom: 112, pageHeight: 792, fontSize: 12),
        ]
        let withPictures = EPUBWriter.addingPictures(lines, pictures: [(page: 0, name: "p1.jpg"), (page: 2, name: "p3.png")])
        XCTAssertEqual(withPictures.count, 5)
        let blocks = EPUBWriter.placingPictures(PDFTextLayout.blocks(withPictures))
        XCTAssertEqual(blocks, [
            .paragraph([MarkdownRun("A paragraph that runs on"), MarkdownRun(" "), MarkdownRun("to the end of page one")]),
            .image(alt: "", source: "p1.jpg"),
            .paragraph([MarkdownRun("Second page text.")]),
            .image(alt: "", source: "p3.png"),
        ])
    }

    func testBookRoundTripsThroughTheReader() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4])
        let chapters = EPUBWriter.chapters(from: blocks(), title: "The Book")
        let book = EPUBWriter.Book(title: "The Book", author: "A. Writer", chapters: chapters,
                                   pictures: [EPUBWriter.Picture(name: "page-1-1.png", data: png, mediaType: "image/png")])
        let data = try EPUBWriter.write(book, date: Date(timeIntervalSince1970: 1_800_000_000))
        let zip = try PackageZipReader(data: data)
        // mimetype first, stored, with nothing extra.
        XCTAssertEqual(zip.entries.first?.name, "mimetype")
        XCTAssertEqual(zip.entries.first?.method, PackageZipEntry.stored)
        XCTAssertEqual(String(decoding: data[30..<38], as: UTF8.self), "mimetype")
        XCTAssertEqual(String(decoding: data[38..<58], as: UTF8.self), "application/epub+zip")
        for e in zip.entries where e.name.hasSuffix(".xhtml") || e.name.hasSuffix(".opf") || e.name.hasSuffix(".ncx") || e.name.hasSuffix(".xml") {
            XCTAssertNotNil(PackageXML.parse(try XCTUnwrap(zip.data(for: e))), e.name)
        }
        let opf = try XCTUnwrap(PackageXML.parse(try XCTUnwrap(zip.data(named: "OEBPS/content.opf"))))
        XCTAssertEqual(opf.descendants("meta").first?.text, "2027-01-15T08:00:00Z")
        XCTAssertNotNil(opf.descendants("identifier").first)

        let read = try EPUBBook.read(zip)
        XCTAssertEqual(read.title, "The Book")
        XCTAssertEqual(read.author, "A. Writer")
        XCTAssertFalse(read.isFixedLayout)
        XCTAssertEqual(read.chapters.map(\.title), ["The Book", "Chapter One", "Chapter Two"])
        XCTAssertEqual(read.chapters.map(\.path), ["OEBPS/text/chapter-001.xhtml", "OEBPS/text/chapter-002.xhtml", "OEBPS/text/chapter-003.xhtml"])
        for c in read.chapters { XCTAssertNotNil(try zip.data(named: c.path)) }
        XCTAssertEqual(try zip.data(named: "OEBPS/images/page-1-1.png"), png)
        XCTAssertThrowsError(try EPUBWriter.write(EPUBWriter.Book(title: "Empty", chapters: [])))
    }
}

final class JWTDecoderTests: XCTestCase {
    static let sample = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJodHRwczovL2F1dGguZXhhbXBsZS5jb20iLCJzdWIiOiJ1c2VyXzhmMmMiLCJleHAiOjE3MDAwMDM2MDAsImlhdCI6MTcwMDAwMDAwMCwibmJmIjoxNzAwMDAwMDAwLCJyb2xlcyI6WyJhZG1pbiIsImVkaXRvciJdfQ.N2LXu3H7rzKa4Gdb1ArTgjV8PttyjJr6UbxLWfc_SBc"

    func testDecodesHeaderAndClaimsInOrder() throws {
        let t = try JWTToken.parse("Authorization: Bearer \(Self.sample)\n")
        XCTAssertEqual(t.algorithm, "HS256")
        XCTAssertEqual(t.hmacBits, 256)
        XCTAssertEqual(t.claims.map(\.key), ["iss", "sub", "exp", "iat", "nbf", "roles"])
        XCTAssertEqual(t.claims[0].value, "https://auth.example.com")
        XCTAssertEqual(t.claims[0].meaning, "Issuer: who made the token")
        XCTAssertEqual(t.claims[5].value, #"["admin","editor"]"#)
        XCTAssertEqual(t.date("exp"), Date(timeIntervalSince1970: 1_700_003_600))
        XCTAssertEqual(t.signature.count, 32)
        XCTAssertEqual(String(decoding: t.signingInput, as: UTF8.self), Self.sample.components(separatedBy: ".").prefix(2).joined(separator: "."))
        XCTAssertEqual(JWTToken.base64URLEncode(t.signature), "N2LXu3H7rzKa4Gdb1ArTgjV8PttyjJr6UbxLWfc_SBc")
    }

    func testStatusAtDifferentTimes() throws {
        let t = try JWTToken.parse(Self.sample)
        XCTAssertEqual(t.status(now: Date(timeIntervalSince1970: 1_700_000_100)), .valid(expires: Date(timeIntervalSince1970: 1_700_003_600)))
        XCTAssertEqual(t.summary(now: Date(timeIntervalSince1970: 1_700_000_000)), "Not expired: expires in 1 hour. Signed with HS256.")
        XCTAssertEqual(t.status(now: Date(timeIntervalSince1970: 1_699_990_000)), .notYetValid(Date(timeIntervalSince1970: 1_700_000_000)))
        XCTAssertEqual(t.summary(now: Date(timeIntervalSince1970: 1_700_003_600 + 3 * 86_400)), "Expired 3 days ago.")
    }

    func testReportHasReadableDates() throws {
        let t = try JWTToken.parse(Self.sample)
        let report = t.report(now: Date(timeIntervalSince1970: 1_700_000_000), timeZone: TimeZone(identifier: "UTC")!,
                              verification: "Signature verified.")
        XCTAssertTrue(report.contains("2023-11-14 22:13:20"), report)
        XCTAssertTrue(report.contains("Signature verified."))
        XCTAssertTrue(report.contains("Payload JSON"))
        XCTAssertTrue(report.contains("Signing algorithm"))
        let json = try JSONText.parse(Data(t.json(now: Date(timeIntervalSince1970: 1_700_000_000)).utf8))
        guard case .object(let members) = json else { return XCTFail("not an object") }
        XCTAssertEqual(members.map(\.key), ["header", "payload", "status", "signature"])
    }

    func testBadTokensSayWhatsWrong() {
        XCTAssertThrowsError(try JWTToken.parse("")) { XCTAssertTrue(($0 as? ToolFailure)?.message.contains("no token") == true) }
        XCTAssertThrowsError(try JWTToken.parse("abc.def")) { XCTAssertTrue(($0 as? ToolFailure)?.message.contains("three parts") == true) }
        XCTAssertThrowsError(try JWTToken.parse("bm90IGpzb24.e30.")) { XCTAssertTrue(($0 as? ToolFailure)?.message.contains("header") == true) }
        // Unsigned and non-JSON payloads still decode.
        let unsigned = try? JWTToken.parse("eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0.")
        XCTAssertEqual(unsigned?.isUnsigned, true)
        XCTAssertEqual(unsigned?.status(now: Date()), JWTToken.Status.unsigned)
        let text = try? JWTToken.parse("eyJhbGciOiJIUzI1NiJ9.aGVsbG8.c2ln")
        XCTAssertNil(text?.payload)
        XCTAssertEqual(text?.payloadText, "hello")
        let jwe = try? JWTToken.parse("eyJhbGciOiJSU0EtT0FFUCIsImVuYyI6IkEyNTZHQ00ifQ.a.b.c.d")
        XCTAssertEqual(jwe?.isEncrypted, true)
        XCTAssertTrue(jwe?.summary(now: Date()).contains("A256GCM") == true)
    }

    func testFindsTokensInText() {
        let text = """
            {"access_token": "\(Self.sample)", "token_type": "Bearer"}
            AUTH=\(Self.sample)
            id_token: eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0.
            """
        XCTAssertEqual(JWTToken.tokens(in: text), [Self.sample, "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0."])
    }

    func testRelativeTimes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(JWTToken.relative(now.addingTimeInterval(10), now: now), "just now")
        XCTAssertEqual(JWTToken.relative(now.addingTimeInterval(55 * 60), now: now), "in 55 minutes")
        XCTAssertEqual(JWTToken.relative(now.addingTimeInterval(-2 * 3600), now: now), "2 hours ago")
        XCTAssertEqual(JWTToken.relative(now.addingTimeInterval(400 * 86_400), now: now), "in 1 year")
    }
}
