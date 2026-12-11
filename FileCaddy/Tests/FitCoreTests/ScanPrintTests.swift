import Foundation
import XCTest
@testable import FitCore

// The plain-Swift parts of the scan and print tools: paper sizes, page order for odd & even
// pages, booklets and n-up, and the pixel work behind Scan Document and Clean Up Scans.

final class PaperSizeTests: XCTestCase {
    func testNamesAndTypedSizes() throws {
        let a4 = try PaperSize.parse("A4")
        XCTAssertEqual(a4.width, 595.28, accuracy: 0.01)
        let mm = try PaperSize.parse("210 x 297 mm")
        XCTAssertEqual(mm.width, 595.28, accuracy: 0.1)
        XCTAssertEqual(mm.height, 841.89, accuracy: 0.1)
        let inches = try PaperSize.parse("8.5x11in")
        XCTAssertEqual(inches.width, 612, accuracy: 0.01)
        XCTAssertEqual(inches.height, 792, accuracy: 0.01)
        let cm = try PaperSize.parse("29,7 × 21 cm")
        XCTAssertEqual(cm.width, 841.89, accuracy: 0.1)
        let points = try PaperSize.parse("400 x 600")
        XCTAssertEqual(points.height, 600)
        XCTAssertThrowsError(try PaperSize.parse("big"))
        XCTAssertThrowsError(try PaperSize.parse("10 x 10 mm"))
    }

    func testRecognisesPaperEitherWayRound() {
        XCTAssertEqual(PaperSize.name(width: 842, height: 595), "A4")
        XCTAssertEqual(PaperSize.name(width: 612, height: 792), "Letter")
        XCTAssertNil(PaperSize.name(width: 500, height: 500))
        XCTAssertEqual(PaperSize.describe(width: 283.46, height: 283.46), "100 × 100 mm")
    }

    func testDefaultPaperFollowsTheRegion() {
        XCTAssertEqual(PaperSize.defaultID(localeIdentifier: "en_US"), "letter")
        XCTAssertEqual(PaperSize.defaultID(localeIdentifier: "es_MX"), "letter")
        XCTAssertEqual(PaperSize.defaultID(localeIdentifier: "en_GB"), "a4")
        XCTAssertEqual(PaperSize.defaultID(localeIdentifier: "zh-Hans_CN"), "a4")
        XCTAssertEqual(PaperSize.defaultID(localeIdentifier: "fr"), "a4")
    }

    func testOrientationAndPlacement() {
        let landscape = PaperSize.oriented((595, 842), like: 800, 600)
        XCTAssertEqual(landscape.width, 842)
        let box = PageRect(x: 0, y: 0, width: 600, height: 800)
        let fit = PaperSize.place(width: 300, height: 300, in: box, mode: "fit")
        XCTAssertEqual(fit, PageRect(x: 0, y: 100, width: 600, height: 600))
        let fill = PaperSize.place(width: 300, height: 300, in: box, mode: "fill")
        XCTAssertEqual(fill.width, 800)
        XCTAssertEqual(fill.x, -100)
        let actual = PaperSize.place(width: 300, height: 300, in: box, mode: "actual")
        XCTAssertEqual(actual, PageRect(x: 150, y: 250, width: 300, height: 300))
        let shrinkOnly = PaperSize.place(width: 300, height: 300, in: box, mode: "fit", shrinkOnly: true)
        XCTAssertEqual(shrinkOnly.width, 300)
    }
}

final class ImpositionTests: XCTestCase {
    private func refs(_ pairs: [(Int, Int)]) -> [Imposition.PageRef] { pairs.map { Imposition.PageRef(file: $0.0, index: $0.1) } }

    func testOddAndEvenWithBacksReversed() throws {
        XCTAssertEqual(try Imposition.interleave(fronts: 3, backs: 3, reverseBacks: true),
                       refs([(0, 0), (1, 2), (0, 1), (1, 1), (0, 2), (1, 0)]))
        XCTAssertEqual(try Imposition.interleave(fronts: 3, backs: 3, reverseBacks: false),
                       refs([(0, 0), (1, 0), (0, 1), (1, 1), (0, 2), (1, 2)]))
        // The last sheet has nothing on its back.
        XCTAssertEqual(try Imposition.interleave(fronts: 3, backs: 2, reverseBacks: false),
                       refs([(0, 0), (1, 0), (0, 1), (1, 1), (0, 2)]))
        XCTAssertThrowsError(try Imposition.interleave(fronts: 4, backs: 2, reverseBacks: true))
        XCTAssertThrowsError(try Imposition.interleave(fronts: 2, backs: 0, reverseBacks: true))
    }

    func testOneFileSplitsIntoHalves() throws {
        XCTAssertTrue(try Imposition.halves(pageCount: 6) == (3, 3))
        XCTAssertTrue(try Imposition.halves(pageCount: 5) == (3, 2))
        XCTAssertThrowsError(try Imposition.halves(pageCount: 1))
    }

    func testBookletOrder() {
        let eight = Imposition.booklet(pageCount: 8)
        XCTAssertEqual(eight, [
            .init(left: 7, right: 0), .init(left: 1, right: 6),
            .init(left: 5, right: 2), .init(left: 3, right: 4),
        ])
        // 5 pages become 8 with 3 blanks at the back.
        let five = Imposition.booklet(pageCount: 5)
        XCTAssertEqual(five.count, 4)
        XCTAssertEqual(five[0], .init(left: nil, right: 0))
        XCTAssertEqual(five[1], .init(left: 1, right: nil))
        XCTAssertEqual(five[2], .init(left: nil, right: 2))
        XCTAssertEqual(five[3], .init(left: 3, right: 4))
        let every = five.flatMap { [$0.left, $0.right] }.compactMap { $0 }.sorted()
        XCTAssertEqual(every, [0, 1, 2, 3, 4])
        XCTAssertEqual(Imposition.booklet(pageCount: 4, rightToLeft: true)[0], .init(left: 0, right: 3))
        XCTAssertTrue(Imposition.booklet(pageCount: 0).isEmpty)
    }

    func testGridPicksTheLargestLayout() {
        let a4 = (width: 595.0, height: 842.0)
        XCTAssertEqual(Imposition.grid(perSheet: 2, page: a4, sheet: a4, margin: 18, gap: 9), .init(columns: 2, rows: 1, landscape: true))
        XCTAssertEqual(Imposition.grid(perSheet: 4, page: a4, sheet: a4, margin: 18, gap: 9), .init(columns: 2, rows: 2, landscape: false))
        XCTAssertEqual(Imposition.grid(perSheet: 6, page: a4, sheet: a4, margin: 18, gap: 9), .init(columns: 3, rows: 2, landscape: true))
        XCTAssertEqual(Imposition.grid(perSheet: 9, page: a4, sheet: a4, margin: 18, gap: 9), .init(columns: 3, rows: 3, landscape: false))
        // Landscape slides, two to a sheet, stack on a portrait page.
        XCTAssertEqual(Imposition.grid(perSheet: 2, page: (842, 595), sheet: a4, margin: 18, gap: 9), .init(columns: 1, rows: 2, landscape: false))
    }

    func testCellsInReadingOrder() {
        let grid = Imposition.Grid(columns: 2, rows: 2, landscape: false)
        let across = Imposition.cells(grid, width: 200, height: 200, margin: 0, gap: 0)
        XCTAssertEqual(across.map(\.x), [0, 100, 0, 100])
        XCTAssertEqual(across.map(\.y), [100, 100, 0, 0], "top row first")
        let down = Imposition.cells(grid, width: 200, height: 200, margin: 0, gap: 0, order: "down")
        XCTAssertEqual(down.map(\.x), [0, 0, 100, 100])
        XCTAssertEqual(down.map(\.y), [100, 0, 100, 0])
        let spaced = Imposition.cells(grid, width: 220, height: 220, margin: 10, gap: 10)
        XCTAssertEqual(spaced[3], PageRect(x: 115, y: 10, width: 95, height: 95))
    }
}

final class ScanCleanupTests: XCTestCase {
    /// A white page with lines of "words" (dark bars with gaps) leaning by `degrees` (rising to the right).
    private func textPage(width: Int = 1000, height: Int = 1300, degrees: Double = 0, ink: UInt8 = 20) -> GrayPlane {
        var page = GrayPlane(width: width, height: height)
        let slope = tan(degrees * .pi / 180)
        let cx = Double(width) / 2
        for line in stride(from: 150, to: height - 150, by: 42) {
            for x in 120..<(width - 120) where (x / 14) % 4 != 3 {
                let y0 = Int((Double(line) - (Double(x) - cx) * slope).rounded())
                for t in 0..<9 where y0 + t >= 0 && y0 + t < height { page[x, y0 + t] = ink }
            }
        }
        return page
    }

    func testFindsHowFarTextLeans() {
        XCTAssertEqual(ScanCleanup.skewAngle(textPage(degrees: 2)), 2, accuracy: 0.2)
        XCTAssertEqual(ScanCleanup.skewAngle(textPage(degrees: -3.5)), -3.5, accuracy: 0.2)
        XCTAssertEqual(ScanCleanup.skewAngle(textPage(degrees: 0)), 0)
        XCTAssertEqual(ScanCleanup.skewAngle(GrayPlane(width: 400, height: 500)), 0, "a blank page has nothing to straighten")
    }

    func testWhitenRemovesAShadowAndKeepsTheText() {
        let w = 600, h = 800
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        func set(_ x: Int, _ y: Int, _ v: UInt8) {
            let o = (y * w + x) * 4
            rgba[o] = v; rgba[o + 1] = v; rgba[o + 2] = v
        }
        // Paper that darkens from 235 on the left to 120 on the right, like a hand's shadow.
        for y in 0..<h {
            for x in 0..<w {
                let paper = 235 - Double(x) / Double(w) * 115
                let isText = (y % 40) < 6 && (x % 30) < 20 && y > 60 && y < h - 60
                set(x, y, UInt8(isText ? paper * 0.25 : paper))
            }
        }
        ScanCleanup.whiten(rgba: &rgba, width: w, height: h)
        let gray = ScanCleanup.luma(rgba: rgba, width: w, height: h)
        for x in stride(from: 30, to: w - 30, by: 60) {
            XCTAssertGreaterThanOrEqual(gray[x + 25, 25], 250, "paper at x \(x) should be white")
            XCTAssertLessThan(gray[x + 5, 82], 90, "text at x \(x) should stay dark")
        }
    }

    func testWhitenLeavesALargeDarkPictureAlone() {
        let w = 400, h = 400
        var rgba = [UInt8](repeating: 240, count: w * h * 4)
        for y in 100..<300 {
            for x in 100..<300 {
                let o = (y * w + x) * 4
                rgba[o] = 60; rgba[o + 1] = 60; rgba[o + 2] = 60
            }
        }
        ScanCleanup.whiten(rgba: &rgba, width: w, height: h)
        let gray = ScanCleanup.luma(rgba: rgba, width: w, height: h)
        XCTAssertLessThan(gray[200, 200], 90, "a dark photo isn't washed out")
        XCTAssertEqual(gray[20, 20], 255)
    }

    func testRemovesLoneSpecksButNotLettersOrDots() {
        var page = GrayPlane(width: 200, height: 200)
        // Lone specks.
        page[20, 20] = 0
        page[150, 40] = 0; page[151, 40] = 0
        // A "letter" (bigger than a speck) and a dot right next to it, like an i.
        for y in 100..<112 { for x in 100..<104 { page[x, y] = 0 } }
        page[101, 97] = 0
        // A larger blob that isn't a speck.
        for y in 160..<165 { for x in 160..<165 { page[x, y] = 0 } }
        let specks = Set(ScanCleanup.speckPixels(page, threshold: 128, maxArea: 8))
        XCTAssertEqual(specks, [20 * 200 + 20, 40 * 200 + 150, 40 * 200 + 151])
    }

    func testBlankPages() {
        var blank = GrayPlane(width: 850, height: 1100)
        for i in 0..<12 { blank[100 + i * 50, 300 + i * 30] = 0 }
        XCTAssertTrue(ScanCleanup.looksBlank(blank))
        XCTAssertFalse(ScanCleanup.looksBlank(textPage(width: 850, height: 1100)))
        // A single line of text is not blank.
        var oneLine = GrayPlane(width: 850, height: 1100)
        for x in 120..<700 where (x / 14) % 4 != 3 { for y in 500..<512 { oneLine[x, y] = 10 } }
        XCTAssertFalse(ScanCleanup.looksBlank(oneLine))
    }

    func testFindsTheSheetInAPhoto() throws {
        let w = 800, h = 600
        var photo = GrayPlane(width: w, height: h, fill: 70)
        // A sheet with corners (250, 80), (560, 110), (530, 520), (220, 490): tilted a little.
        let corners = [ScanPoint(x: 250, y: 80), ScanPoint(x: 560, y: 110), ScanPoint(x: 530, y: 520), ScanPoint(x: 220, y: 490)]
        func inside(_ x: Double, _ y: Double) -> Bool {
            for i in 0..<4 {
                let a = corners[i], b = corners[(i + 1) % 4]
                if (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x) < 0 { return false }
            }
            return true
        }
        for y in 0..<h { for x in 0..<w where inside(Double(x), Double(y)) { photo[x, y] = 228 } }
        let found = try XCTUnwrap(ScanCleanup.paperCorners(photo))
        XCTAssertEqual(found.count, 4)
        for (f, c) in zip(found, corners) {
            XCTAssertEqual(f.x, c.x, accuracy: 12)
            XCTAssertEqual(f.y, c.y, accuracy: 12)
        }
        XCTAssertNil(ScanCleanup.paperCorners(GrayPlane(width: 400, height: 300, fill: 230)), "no sheet in a plain picture")
    }

    func testOtsuSplitsInkFromPaper() {
        var plane = GrayPlane(width: 100, height: 100, fill: 230)
        for i in 0..<2000 { plane.pixels[i] = 30 }
        let t = ScanCleanup.otsuThreshold(plane)
        XCTAssertGreaterThan(t, 30)
        XCTAssertLessThan(t, 230)
        let bw = ScanCleanup.binarize(plane, threshold: t)
        XCTAssertEqual(bw.pixels.filter { $0 == 0 }.count, 2000)
    }
}
