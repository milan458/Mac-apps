import Foundation
import XCTest
@testable import FitCore

final class RemoveObjectCoreTests: XCTestCase {
    /// Paints the hole magenta (so a missed pixel shows), fills it, and returns the result.
    private func fill(_ truth: RGBAImage, _ mask: InpaintMask, settings: ExemplarInpainting.Settings = .init()) throws -> RGBAImage {
        var damaged = truth
        for i in 0..<mask.bits.count where mask.bits[i] {
            damaged.pixels[i * 4] = 255; damaged.pixels[i * 4 + 1] = 0; damaged.pixels[i * 4 + 2] = 255
        }
        return try ExemplarInpainting.fill(damaged, mask: mask, settings: settings)
    }

    /// Mean absolute difference per channel over the hole.
    private func error(_ a: RGBAImage, _ b: RGBAImage, in mask: InpaintMask) -> Double {
        var sum = 0.0, n = 0.0
        for i in 0..<mask.bits.count where mask.bits[i] {
            for c in 0..<3 { sum += abs(Double(a.pixels[i * 4 + c]) - Double(b.pixels[i * 4 + c])); n += 1 }
        }
        return sum / max(n, 1)
    }

    private func assertNoHoles(_ image: RGBAImage, _ mask: InpaintMask, file: StaticString = #filePath, line: UInt = #line) {
        for i in 0..<mask.bits.count where mask.bits[i] {
            let p = (image.pixels[i * 4], image.pixels[i * 4 + 1], image.pixels[i * 4 + 2])
            if p == (255, 0, 255) { XCTFail("pixel \(i % image.width),\(i / image.width) wasn't filled", file: file, line: line); return }
        }
    }

    func testStripesContinueThroughTheHole() throws {
        let truth = RGBAImage(width: 64, height: 64) { _, y in (y / 4) % 2 == 0 ? (200, 40, 40) : (30, 60, 190) }
        var mask = InpaintMask(width: 64, height: 64)
        mask.add(fractionX: 0.4, y: 0.4, width: 0.2, height: 0.2)
        XCTAssertEqual(mask.bounds?.width, 14)
        let out = try fill(truth, mask)
        assertNoHoles(out, mask)
        XCTAssertLessThan(error(out, truth, in: mask), 12, "the stripes should run straight through")
        // Nothing outside the hole changes.
        for i in 0..<mask.bits.count where !mask.bits[i] {
            XCTAssertEqual(out.pixels[i * 4], truth.pixels[i * 4])
        }
    }

    func testFlatColourStaysFlat() throws {
        let truth = RGBAImage(width: 48, height: 40) { _, _ in (90, 140, 60) }
        var mask = InpaintMask(width: 48, height: 40)
        mask.add(fractionX: 0.1, y: 0.2, width: 0.3, height: 0.5)
        let out = try fill(truth, mask)
        assertNoHoles(out, mask)
        XCTAssertLessThan(error(out, truth, in: mask), 1)
    }

    func testCheckerboardOnALargerPictureUsesSeveralLevels() throws {
        let truth = RGBAImage(width: 400, height: 300) { x, y in ((x / 8) + (y / 8)) % 2 == 0 ? (230, 230, 230) : (20, 20, 20) }
        var mask = InpaintMask(width: 400, height: 300)
        mask.add(fractionX: 0.45, y: 0.4, width: 0.15, height: 0.18)
        var settings = ExemplarInpainting.Settings()
        settings.coarseLongSide = 100
        settings.minimumHoleSide = 8
        let out = try fill(truth, mask, settings: settings)
        assertNoHoles(out, mask)
        // The pattern is two colours; the fill should be made of them, mostly in the right places.
        XCTAssertLessThan(error(out, truth, in: mask), 60)
        var offPalette = 0
        for i in 0..<mask.bits.count where mask.bits[i] {
            let v = Int(out.pixels[i * 4])
            if v > 40 && v < 210 { offPalette += 1 }
        }
        XCTAssertLessThan(Double(offPalette) / Double(mask.count), 0.15, "fill should copy texture, not blur it")
    }

    func testHoleAtTheEdgeAndTwoHoles() throws {
        let truth = RGBAImage(width: 60, height: 50) { x, _ in (UInt8(x * 4), 100, 100) }
        var mask = InpaintMask(width: 60, height: 50)
        mask.add(fractionX: 0, y: 0, width: 0.15, height: 0.2)
        mask.add(fractionX: 0.7, y: 0.7, width: 0.3, height: 0.3)
        let out = try fill(truth, mask)
        assertNoHoles(out, mask)
        XCTAssertLessThan(error(out, truth, in: mask), 40)
    }

    func testWorkingCopyIsScaledDownForBigPictures() throws {
        let truth = RGBAImage(width: 300, height: 200) { _, y in (y / 10) % 2 == 0 ? (250, 250, 0) : (0, 0, 120) }
        var mask = InpaintMask(width: 300, height: 200)
        mask.add(fractionX: 0.3, y: 0.3, width: 0.3, height: 0.3)
        var settings = ExemplarInpainting.Settings()
        settings.maxWorkingSide = 120
        let out = try fill(truth, mask, settings: settings)
        assertNoHoles(out, mask)
        XCTAssertLessThan(error(out, truth, in: mask), 70)
    }

    func testWholePictureMaskIsRefusedAndEmptyMaskChangesNothing() throws {
        let image = RGBAImage(width: 10, height: 10) { _, _ in (1, 2, 3) }
        XCTAssertThrowsError(try ExemplarInpainting.fill(image, mask: InpaintMask(width: 10, height: 10, bits: Array(repeating: true, count: 100))))
        XCTAssertEqual(try ExemplarInpainting.fill(image, mask: InpaintMask(width: 10, height: 10)), image)
        XCTAssertThrowsError(try ExemplarInpainting.fill(image, mask: InpaintMask(width: 9, height: 10)))
    }

    func testMaskHelpers() {
        var mask = InpaintMask(width: 20, height: 10)
        mask.add(fractionX: 0.5, y: 0.5, width: 0.05, height: 0.1)
        XCTAssertEqual(mask.count, 1)
        let grown = mask.dilated(by: 2)
        XCTAssertEqual(grown.count, 25)
        XCTAssertTrue(grown.bits[7 * 20 + 12])
        XCTAssertFalse(grown.bits[7 * 20 + 13])
        let small = grown.resized(width: 10, height: 5)
        XCTAssertTrue(small.bits.contains(true))
        XCTAssertEqual(small.bits.count, 50)
        XCTAssertEqual(mask.cropped(x: 5, y: 2, width: 10, height: 5).count, 1)
        XCTAssertEqual(mask.fraction, 1.0 / 200, accuracy: 1e-9)
    }
}
