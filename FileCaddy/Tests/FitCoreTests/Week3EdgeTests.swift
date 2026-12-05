import Foundation
import XCTest
@testable import FitCore

/// Next 50, week 3: Image to SVG's anti-aliasing merge and Remove Video Background's mask steadying.
final class Week3EdgeTests: XCTestCase {
    func testAntiAliasedEdgesDontBecomeAColourOfTheirOwn() {
        // White with a red block whose edge fades through pinks, as an anti-aliased logo does.
        let w = 60, h = 40
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let o = (y * w + x) * 4
                let t: Double = x < 20 ? 0 : (x > 26 ? 1 : Double(x - 20) / 6) // 0 = white … 1 = red
                px[o] = 255 - UInt8(t * 35)
                px[o + 1] = 255 - UInt8(t * 225)
                px[o + 2] = 255 - UInt8(t * 225)
            }
        }
        let q = Vectorize.quantise(rgba: px, width: w, height: h, colours: 4)
        XCTAssertEqual(q.palette.count, 2, "\(q.palette)")
    }

    func testMaskSmoothingSteadiesButFollowsMovement() {
        var s = MaskSmoothing(weight: 0.5, movement: 90)
        XCTAssertEqual(s.next([0, 100, 200]), [0, 100, 200], "the first mask is taken as it is")
        let second = s.next([40, 100, 0])
        XCTAssertEqual(second[0], 20, "small changes are halved")
        XCTAssertEqual(second[1], 100)
        XCTAssertLessThan(second[2], 30, "a big change (movement) is followed almost at once")
        XCTAssertEqual(s.next([1, 2]), [1, 2], "a new size starts afresh")
        XCTAssertEqual(MaskSmoothing.coverage([0, 10, 127, 128, 255]), 0.4, accuracy: 0.0001)
        XCTAssertEqual(MaskSmoothing.coverage([]), 0)
    }
}
