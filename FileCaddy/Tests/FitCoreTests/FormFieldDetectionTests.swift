import Foundation
import XCTest
@testable import FitCore

/// Make PDF Fillable's geometry on a page drawn here: lines, boxes, checkboxes and "____" in the
/// text become fields named after their labels; underlined headings and table outlines don't.
final class FormFieldDetectionTests: XCTestCase {
    typealias Box = FormFieldDetection.Box

    /// A Letter page at 2 pixels per point.
    struct Page {
        var pixels = [UInt8](repeating: 255, count: 1224 * 1584)
        var words: [FormFieldDetection.Word] = []

        mutating func fill(_ b: Box) {
            let x0 = Int(b.minX * 2), x1 = Int(b.maxX * 2)
            let top = Int((792 - b.maxY) * 2), bottom = Int((792 - b.minY) * 2)
            for row in max(0, top)..<min(1584, bottom) {
                for x in max(0, x0)..<min(1224, x1) { pixels[row * 1224 + x] = 0 }
            }
        }

        mutating func line(x: Double, y: Double, length: Double) { fill(Box(x: x, y: y, width: length, height: 1)) }

        mutating func frame(_ b: Box) {
            fill(Box(x: b.minX, y: b.maxY - 1, width: b.width, height: 1))
            fill(Box(x: b.minX, y: b.minY, width: b.width, height: 1))
            fill(Box(x: b.minX, y: b.minY, width: 1, height: b.height))
            fill(Box(x: b.maxX - 1, y: b.minY, width: 1, height: b.height))
        }

        /// Words laid out from `x` on a 12-point line whose bottom is `y`, about 6 points a letter.
        mutating func text(_ s: String, x: Double, y: Double) {
            var cx = x
            for word in s.split(separator: " ") {
                let w = Double(word.count) * 6
                words.append(.init(String(word), Box(x: cx, y: y, width: w, height: 12)))
                cx += w + 4
            }
        }

        func detect(_ options: FormFieldDetection.Options = .init()) -> [FormFieldDetection.Field] {
            FormFieldDetection.fields(bitmap: .init(width: 1224, height: 1584, pixels: pixels),
                                      mapping: .init(scale: 2, pageBox: Box(x: 0, y: 0, width: 612, height: 792)),
                                      words: words, options: options)
        }
    }

    static func sampleForm() -> Page {
        var p = Page()
        // An underlined heading: not a field.
        p.text("Application", x: 72, y: 760)
        p.line(x: 72, y: 758, length: 66)
        // Name: ______ (a drawn line).
        p.text("Full name:", x: 72, y: 700)
        p.line(x: 140, y: 699, length: 250)
        // A box with a caption above it.
        p.text("Home address", x: 150, y: 628)
        p.frame(Box(x: 150, y: 600, width: 300, height: 24))
        // A checkbox with its label to the right.
        p.frame(Box(x: 72, y: 500, width: 12, height: 12))
        p.text("I agree", x: 90, y: 500)
        // Underscores in the text, also drawn as a line.
        p.text("Date", x: 260, y: 540)
        p.words.append(.init("____________", Box(x: 300, y: 538, width: 120, height: 14)))
        p.line(x: 300, y: 539, length: 120)
        // A signature line with its caption underneath.
        p.line(x: 72, y: 300, length: 180)
        p.text("Signature", x: 72, y: 285)
        // A table outline with two cells holding text: not fields.
        p.frame(Box(x: 300, y: 150, width: 240, height: 60))
        p.frame(Box(x: 300, y: 150, width: 120, height: 60))
        p.text("Total 42", x: 310, y: 170)
        p.text("Paid in full", x: 430, y: 170)
        return p
    }

    func testFindsAndNamesTheBlanks() {
        let fields = Self.sampleForm().detect()
        let summary = fields.map { "\($0.kind.rawValue):\($0.label ?? "-")" }
        XCTAssertEqual(summary, ["text:Full name", "text:Home address", "text:Date", "checkbox:I agree", "text:Signature"], "\(fields)")
        let name = fields[0].box
        XCTAssertEqual(name.minX, 140, accuracy: 1)
        XCTAssertEqual(name.width, 250, accuracy: 1)
        XCTAssertGreaterThanOrEqual(name.minY, 699)
        XCTAssertLessThan(name.minY, 702)
        let box = fields[1].box
        XCTAssertTrue(Box(x: 150, y: 600, width: 300, height: 24).contains(box), "\(box)")
        let check = fields[3].box
        XCTAssertEqual(check.midX, 78, accuracy: 1.5)
        XCTAssertEqual(check.midY, 506, accuracy: 1.5)
    }

    func testOptionsLeaveKindsOut() {
        var options = FormFieldDetection.Options()
        options.checkboxes = false
        let fields = Self.sampleForm().detect(options)
        XCTAssertFalse(fields.contains { $0.kind == .checkbox })
        XCTAssertEqual(fields.count, 4)
        options = .init()
        options.boxes = false
        XCTAssertFalse(Self.sampleForm().detect(options).contains { $0.label == "Home address" })
    }

    func testEmptyPageHasNoFields() {
        var p = Page()
        p.text("Just a letter with no blanks at all.", x: 72, y: 700)
        // Round letters in big type close into little boxes; they're type, not tick boxes.
        p.text("Bold title", x: 72, y: 740)
        p.frame(Box(x: 80, y: 742, width: 9, height: 9))
        p.frame(Box(x: 125, y: 741, width: 14, height: 11))
        XCTAssertTrue(p.detect().isEmpty)
    }

    func testBracketsAndBoxGlyphsInTheText() {
        var p = Page()
        p.text("Yes", x: 100, y: 400)
        p.words.append(.init("☐", Box(x: 84, y: 400, width: 10, height: 12)))
        p.words.append(.init("[", Box(x: 84, y: 380, width: 4, height: 12)))
        p.words.append(.init("]", Box(x: 92, y: 380, width: 4, height: 12)))
        p.text("No", x: 100, y: 380)
        let fields = p.detect()
        XCTAssertEqual(fields.map(\.kind), [.checkbox, .checkbox])
        XCTAssertEqual(fields.map(\.label), ["Yes", "No"])
    }

    func testWordsFromGlyphs() {
        func g(_ s: String, x: Double, y: Double = 100) -> [(character: Character, box: Box)] {
            s.enumerated().map { i, c in (c, Box(x: x + Double(i) * 6, y: y, width: c == " " ? 0 : 6, height: 12)) }
        }
        let words = FormFieldDetection.words(from: g("Name:____ Date", x: 10) + g("Next", x: 10, y: 80))
        XCTAssertEqual(words.map(\.text), ["Name:", "____", "Date", "Next"])
        XCTAssertEqual(words[1].box.minX, 40, accuracy: 0.01)
    }

    func testLabelsAndNames() {
        XCTAssertEqual(FormFieldDetection.clean("Date of birth:"), "Date of birth")
        XCTAssertEqual(FormFieldDetection.clean("e.g. ___"), "e g")
        XCTAssertNil(FormFieldDetection.clean("____ :"))
        let f = { (label: String?, kind: FormFieldDetection.Kind) in
            FormFieldDetection.Field(kind: kind, box: Box(x: 0, y: 0, width: 10, height: 10), label: label, source: "line")
        }
        XCTAssertEqual(FormFieldDetection.names(for: [f("Name", .text), f(nil, .text), f("name", .text), f(nil, .checkbox), f(nil, .text)]),
                       ["Name", "Text field 1", "name 2", "Checkbox 1", "Text field 2"])
    }
}
