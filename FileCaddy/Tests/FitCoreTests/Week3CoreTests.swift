import Foundation
import XCTest
@testable import FitCore

// Next 50, week 3: the plain-Swift parts of Clean Up Text, Compare Documents, Icon & Favicon
// Maker, Image to SVG and Edit GIF, tested on Linux too.

final class TextCleanupTests: XCTestCase {
    private func clean(_ text: String, _ change: (inout TextCleanup.Settings) -> Void) -> String {
        var s = TextCleanup.Settings()
        s.spaces = false
        s.blankLines = .keep
        change(&s)
        return TextCleanup.clean(text, s).text
    }

    func testCaseChanges() {
        XCTAssertEqual(clean("Hello World", { $0.textCase = .upper }), "HELLO WORLD")
        XCTAssertEqual(clean("Hello World", { $0.textCase = .lower }), "hello world")
        XCTAssertEqual(clean("the lord of the rings: the return of the king", { $0.textCase = .title }),
                       "The Lord of the Rings: The Return of the King")
        // Words with their own capitals keep them; text written in caps lock doesn't.
        XCTAssertEqual(clean("my new iPhone from NASA", { $0.textCase = .title }), "My New iPhone From NASA")
        XCTAssertEqual(clean("A TALE OF TWO CITIES", { $0.textCase = .title }), "A Tale of Two Cities")
        XCTAssertEqual(clean("THIS IS LOUD. I THINK SO! REALLY", { $0.textCase = .sentence }), "This is loud. I think so! Really")
        XCTAssertEqual(clean("we met at NASA. i think so! really", { $0.textCase = .sentence }), "We met at NASA. I think so! Really")
        XCTAssertEqual(clean("hello. world\n\nnew paragraph here", { $0.textCase = .sentence }), "Hello. World\n\nNew paragraph here")
        XCTAssertEqual(clean("Hello big World", { $0.textCase = .camel }), "helloBigWorld")
        XCTAssertEqual(clean("Hello big World", { $0.textCase = .snake }), "hello_big_world")
        XCTAssertEqual(clean("parseHTMLText now", { $0.textCase = .kebab }), "parse-html-text-now")
        XCTAssertEqual(clean("first_name\nlast-name", { $0.textCase = .camel }), "firstName\nlastName")
    }

    func testJoinBrokenLinesKeepsParagraphsAndLists() {
        let text = "This sentence was bro-\nken across lines and\nshould be one.\n\nA new paragraph\nhere.\n- item one\n- item two\n# Heading\nMore text"
        let out = clean(text) { $0.joinLines = true }
        XCTAssertEqual(out, "This sentence was broken across lines and should be one.\n\nA new paragraph here.\n- item one\n- item two\n# Heading\nMore text")
        let report = TextCleanup.clean(text, { var s = TextCleanup.Settings(); s.joinLines = true; return s }()).report
        XCTAssertGreaterThan(report.joinedLines, 0)
    }

    func testSpacesBlankLinesAndLineEndings() {
        var s = TextCleanup.Settings()
        let (out, report) = TextCleanup.clean("\r\n  indented   text  \r\nword\t\tword \r\n\r\n\r\n\r\nend   \r\n", s)
        XCTAssertEqual(out, "  indented text\r\nword word\r\n\r\nend\r\n", "CRLF and indentation kept, final newline kept")
        XCTAssertTrue(report.changed)
        s.blankLines = .remove
        XCTAssertEqual(TextCleanup.clean("a\n\n\nb\n", s).text, "a\nb\n")
        XCTAssertFalse(TextCleanup.clean("already clean\n", TextCleanup.Settings()).report.changed)
    }

    func testSortAndDuplicates() {
        let text = "pear\nApple\nfile 10\nfile 2\npear\n\nbanana"
        XCTAssertEqual(clean(text, { $0.sort = .az; $0.removeDuplicates = true }), "Apple\nbanana\nfile 2\nfile 10\npear")
        XCTAssertEqual(clean(text, { $0.sort = .za; $0.removeDuplicates = true }), "pear\nfile 10\nfile 2\nbanana\nApple")
        let r = TextCleanup.clean(text, { var s = TextCleanup.Settings(); s.removeDuplicates = true; return s }()).report
        XCTAssertEqual(r.duplicatesRemoved, 1)
    }

    func testQuotes() {
        XCTAssertEqual(clean("“Hi,” she said. It’s ‘fine’.", { $0.quotes = .straight }), "\"Hi,\" she said. It's 'fine'.")
        XCTAssertEqual(clean("\"Hi,\" she said. It's 'fine' (\"ok\").", { $0.quotes = .smart }), "“Hi,” she said. It’s ‘fine’ (“ok”).")
    }
}

final class TextDiffTests: XCTestCase {
    func testStepsRebuildBothSides() {
        let a = Array("the quick brown fox"), b = Array("the quack brown dog!")
        let steps = TextDiff.steps(a, b)
        var old: [Character] = [], new: [Character] = []
        for s in steps {
            switch s {
            case .keep(let i, let j): old.append(a[i]); new.append(b[j]); XCTAssertEqual(a[i], b[j])
            case .delete(let i): old.append(a[i])
            case .insert(let j): new.append(b[j])
            }
        }
        XCTAssertEqual(old, a)
        XCTAssertEqual(new, b)
    }

    func testWordDifferences() {
        let segments = TextDiff.words("The red cat sat on the mat.", "The blue dog sat on the mat!")
        XCTAssertEqual(segments, [
            .init(.equal, "The "), .init(.deleted, "red cat"), .init(.inserted, "blue dog"),
            .init(.equal, " sat on the mat"), .init(.deleted, "."), .init(.inserted, "!"),
        ])
        // The new text is exactly the equal and inserted parts.
        XCTAssertEqual(segments.filter { $0.kind != .deleted }.map(\.text).joined(), "The blue dog sat on the mat!")
        let summary = TextDiff.summary(segments)
        XCTAssertEqual(summary.wordsAdded, 2)
        XCTAssertEqual(summary.wordsRemoved, 2)
    }

    func testWhitespaceAndReflowAreNotChanges() {
        let old = "One two three\nfour five six."
        let new = "One two\nthree four   five six."
        XCTAssertTrue(TextDiff.summary(TextDiff.document(old, new)).isIdentical)
        let strict = TextDiff.document(old, new, options: .init(ignoreWhitespace: false))
        XCTAssertFalse(TextDiff.summary(strict).isIdentical || strict.allSatisfy { $0.kind == .equal })
        XCTAssertTrue(TextDiff.summary(TextDiff.document("Hello", "hello", options: .init(ignoreCase: true))).isIdentical)
    }

    func testLineDifferences() {
        let old = "alpha\nbravo\ncharlie\ndelta\necho"
        let new = "alpha\nbravo changed here\ncharlie\necho\nfoxtrot"
        let changes = TextDiff.lines(old, new)
        XCTAssertEqual(changes.first, .same(old: 1, new: 1, text: "alpha"))
        XCTAssertTrue(changes.contains(.removed(old: 4, text: "delta")))
        XCTAssertTrue(changes.contains(.added(new: 5, text: "foxtrot")))
        XCTAssertTrue(changes.contains { if case .changed(2, 2, _) = $0 { return true } else { return false } })
        let s = TextDiff.summary(changes)
        XCTAssertEqual(s.linesChanged, 1)
        XCTAssertEqual(s.linesAdded, 1)
        XCTAssertEqual(s.linesRemoved, 1)
    }

    func testReportHighlightsAndEscapes() {
        let (html, summary) = TextDiff.report(old: "Price: <b>10</b> EUR\nSame line", new: "Price: <b>12</b> EUR\nSame line",
                                              oldName: "v1 & old.txt", newName: "v2.txt", style: .words)
        XCTAssertTrue(html.contains("<del>10</del><ins>12</ins>"), html)
        XCTAssertTrue(html.contains("&lt;b&gt;"))
        XCTAssertTrue(html.contains("v1 &amp; old.txt"))
        XCTAssertFalse(html.contains("<b>10"))
        XCTAssertEqual(summary.wordsAdded, 1)

        let lines = (1...30).map { "line \($0)" }
        var changed = lines
        changed[15] = "line sixteen"
        let (table, _) = TextDiff.report(old: lines.joined(separator: "\n"), new: changed.joined(separator: "\n"),
                                         oldName: "a", newName: "b", style: .lines)
        XCTAssertTrue(table.contains("unchanged lines"), "far-away lines are folded")
        XCTAssertTrue(table.contains("<ins>sixteen</ins>"))
    }

    func testChangedAreasGroupNearbyPixels() {
        // Two blobs far apart and one pair close together.
        let w = 200, h = 100
        func changed(_ x: Int, _ y: Int) -> Bool {
            (10..<20).contains(x) && (10..<20).contains(y)
                || (150..<160).contains(x) && (60..<70).contains(y)
                || (152..<155).contains(x) && (75..<80).contains(y)
        }
        let boxes = ChangedAreas.boxes(width: w, height: h, changed: changed)
        XCTAssertEqual(boxes.count, 2, "\(boxes)")
        XCTAssertTrue(boxes[0].x <= 10 && boxes[0].x + boxes[0].width >= 20)
        XCTAssertTrue(boxes[1].y <= 60 && boxes[1].y + boxes[1].height >= 80)
        XCTAssertTrue(ChangedAreas.boxes(width: w, height: h) { _, _ in false }.isEmpty)
        // A single stray pixel isn't a change.
        XCTAssertTrue(ChangedAreas.boxes(width: w, height: h) { x, y in x == 50 && y == 50 }.isEmpty)
    }
}

final class IconFilesTests: XCTestCase {
    private func fakePNG(_ n: Int) -> Data { Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: UInt8(n % 251), count: n) }

    func testICORoundTripAndHeader() throws {
        let images = [48, 16, 256, 32].map { ICOFile.Image(width: $0, height: $0, data: fakePNG($0)) }
        let data = try ICOFile.make(images)
        let bytes = [UInt8](data)
        XCTAssertEqual(Array(bytes[0..<6]), [0, 0, 1, 0, 4, 0])
        let read = try ICOFile.read(data)
        XCTAssertEqual(read.map(\.width), [16, 32, 48, 256], "smallest first; 256 stored as 0")
        XCTAssertEqual(bytes[6 + 16 * 3], 0, "256 px is written as 0")
        XCTAssertTrue(read.allSatisfy(\.isPNG))
        XCTAssertEqual(read[2].data, fakePNG(48))
        XCTAssertThrowsError(try ICOFile.make([ICOFile.Image(width: 512, height: 512, data: fakePNG(1))]))
        XCTAssertThrowsError(try ICOFile.read(Data("not an icon".utf8)))
        XCTAssertThrowsError(try ICOFile.read(Data(bytes.prefix(30))))
    }

    func testICNSRoundTrip() throws {
        var pngs: [Int: Data] = [:]
        for size in ICNSFile.pixelSizes { pngs[size] = fakePNG(size) }
        XCTAssertEqual(ICNSFile.pixelSizes, [16, 32, 64, 128, 256, 512, 1024])
        let data = try ICNSFile.make(pngs: pngs)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "icns")
        let total = data.dropFirst(4).prefix(4).reduce(0) { $0 << 8 | Int($1) }
        XCTAssertEqual(total, data.count)
        let entries = try ICNSFile.read(data)
        XCTAssertEqual(entries.map(\.type), ICNSFile.slots.map(\.type))
        XCTAssertEqual(entries.first { $0.type == "ic10" }?.data, fakePNG(1024))
    }

    func testFaviconAndIOSLists() throws {
        let manifest = IconSets.webManifest(name: "My \"Site\"")
        let json = try JSONSerialization.jsonObject(with: Data(manifest.utf8)) as? [String: Any]
        XCTAssertEqual(json?["name"] as? String, "My \"Site\"")
        XCTAssertEqual((json?["icons"] as? [[String: Any]])?.count, 2)
        XCTAssertTrue(IconSets.headHTML.contains("apple-touch-icon.png"))

        let contents = try JSONSerialization.jsonObject(with: Data(IconSets.iosContentsJSON().utf8)) as? [String: Any]
        let images = try XCTUnwrap(contents?["images"] as? [[String: Any]])
        XCTAssertEqual(images.count, IconSets.iosIcons.count)
        XCTAssertTrue(IconSets.iosIcons.contains { $0.pixels == 1024 && $0.idiom == "ios-marketing" })
        XCTAssertTrue(IconSets.iosIcons.contains { $0.pixels == 167 && $0.size == "83.5x83.5" })
        XCTAssertEqual(Set(IconSets.iosIcons.map(\.fileName)).count, Set(IconSets.iosIcons.map { "\($0.size)@\($0.scale)" }).count)
    }

    func testSquarePlacement() {
        let fit = IconSets.square(width: 200, height: 100, crop: false, padding: 0)
        XCTAssertEqual(fit.side, 200)
        XCTAssertEqual(fit.y, 50)
        let crop = IconSets.square(width: 200, height: 100, crop: true, padding: 0)
        XCTAssertEqual(crop.side, 100)
        XCTAssertEqual(crop.x, -50)
        let padded = IconSets.square(width: 100, height: 100, crop: false, padding: 0.1)
        XCTAssertEqual(padded.x, 10, accuracy: 0.001)
        XCTAssertEqual(padded.w, 80, accuracy: 0.001)
    }
}

final class VectorizeTests: XCTestCase {
    /// A white picture with a red square and a blue circle, anti-aliased a little at the edges.
    private func picture(width: Int = 120, height: Int = 80) -> [UInt8] {
        var px = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let o = (y * width + x) * 4
                if (10..<50).contains(x) && (20..<60).contains(y) {
                    px[o] = 220; px[o + 1] = 30; px[o + 2] = 30
                } else if (Double(x) - 85) * (Double(x) - 85) + (Double(y) - 40) * (Double(y) - 40) < 400 {
                    px[o] = 20; px[o + 1] = 40; px[o + 2] = 200
                } else if x == 50 || y == 60 {
                    px[o] = 240; px[o + 1] = 150; px[o + 2] = 150 // a fringe of in-between colour
                }
            }
        }
        return px
    }

    func testQuantiseFindsTheFlatColours() {
        let q = Vectorize.quantise(rgba: picture(), width: 120, height: 80, colours: 3)
        XCTAssertEqual(q.palette.count, 3)
        func near(_ c: Vectorize.RGB, _ r: Int, _ g: Int, _ b: Int) -> Bool {
            abs(Int(c.r) - r) < 30 && abs(Int(c.g) - g) < 30 && abs(Int(c.b) - b) < 30
        }
        XCTAssertTrue(q.palette.contains { near($0, 255, 255, 255) })
        XCTAssertTrue(q.palette.contains { near($0, 220, 30, 30) })
        XCTAssertTrue(q.palette.contains { near($0, 20, 40, 200) })
        let border = q.borderColour.map { q.palette[$0] }
        XCTAssertTrue(border.map { near($0, 255, 255, 255) } ?? false)
        // Same result every time.
        XCTAssertEqual(q, Vectorize.quantise(rgba: picture(), width: 120, height: 80, colours: 3))

        let layers = Vectorize.layers(q, skip: q.borderColour)
        XCTAssertEqual(layers.count, 2)
        // The larger shape is painted first and its mask also covers the smaller one.
        let first = layers[0].mask.filter { $0 }.count, second = layers[1].mask.filter { $0 }.count
        XCTAssertGreaterThan(first, second)
    }

    func testBlackAndWhiteAndTransparency() {
        var px = picture()
        for i in 0..<(10 * 4) { if i % 4 == 3 { px[i] = 0 } } // a few see-through pixels
        let q = Vectorize.blackAndWhite(rgba: px, width: 120, height: 80)
        XCTAssertEqual(q.palette, [Vectorize.RGB(0, 0, 0), Vectorize.RGB(255, 255, 255)])
        XCTAssertEqual(q.indices[(40 * 120) + 30], 0, "the red square is dark ink")
        XCTAssertEqual(q.indices[(5 * 120) + 100], 1, "the background is paper")
        XCTAssertEqual(Vectorize.otsu([0, 10, 0, 0, 0, 0, 10, 0]), 1)
    }

    func testSimplifyKeepsCornersAndDropsNoise() {
        var square: [Vectorize.Point] = []
        for i in 0..<20 { square.append(.init(Double(i), i % 2 == 0 ? 0 : 0.1)) }
        for i in 0..<20 { square.append(.init(20, Double(i))) }
        for i in 0..<20 { square.append(.init(20 - Double(i), 20)) }
        for i in 0..<20 { square.append(.init(0, 20 - Double(i))) }
        let corners = Vectorize.simplifyClosed(square, epsilon: 0.5)
        XCTAssertEqual(corners.count, 4, "\(corners)")
        XCTAssertEqual(abs(Vectorize.area(corners)), 400, accuracy: 4)
        let path = Vectorize.pathData(corners, smooth: true)
        XCTAssertFalse(path.contains("C"), "a square keeps straight sides: \(path)")
        XCTAssertTrue(path.hasPrefix("M") && path.hasSuffix("Z"))
    }

    func testCirclesBecomeCurves() {
        let circle = (0..<72).map { i -> Vectorize.Point in
            let a = Double(i) / 72 * 2 * .pi
            return .init(50 + 30 * cos(a), 50 + 30 * sin(a))
        }
        let simplified = Vectorize.simplifyClosed(circle, epsilon: 0.8)
        XCTAssertLessThan(simplified.count, 30)
        XCTAssertGreaterThan(simplified.count, 6)
        let path = Vectorize.pathData(simplified, smooth: true)
        XCTAssertTrue(path.contains("C"))
        XCTAssertFalse(Vectorize.pathData(simplified, smooth: false).contains("C"))
    }

    func testSVGDocument() {
        let svg = Vectorize.svg(width: 40, height: 30, layers: [.init(fill: .init(255, 0, 16), path: "M0 0L10 0L10 10Z"),
                                                                .init(fill: .init(0, 0, 0), path: "")],
                                background: .init(255, 255, 255), title: "Logo <1>")
        XCTAssertTrue(svg.contains("viewBox=\"0 0 40 30\""))
        XCTAssertTrue(svg.contains("fill=\"#ff0010\""))
        XCTAssertTrue(svg.contains("<rect width=\"40\" height=\"30\" fill=\"#ffffff\"/>"))
        XCTAssertTrue(svg.contains("Logo &lt;1&gt;"))
        XCTAssertEqual(svg.components(separatedBy: "<path").count, 2, "empty layers are left out")
        XCTAssertEqual(Vectorize.number(3.25, 1), "3.3")
        XCTAssertEqual(Vectorize.number(4.0, 1), "4")
        XCTAssertNotNil(Vectorize.tolerance(detail: "medium", longSide: 800))
        XCTAssertNil(Vectorize.tolerance(detail: "extreme", longSide: 800))
    }
}

final class AnimationEditsTests: XCTestCase {
    func testSpeedReverseAndBoomerang() {
        let delays = [0.1, 0.1, 0.1, 0.1]
        let fast = AnimationEdits.schedule(delays: delays, speed: 2, direction: .forward)
        XCTAssertEqual(fast.map(\.index), [0, 1, 2, 3])
        XCTAssertEqual(fast.map(\.delay), [0.05, 0.05, 0.05, 0.05])
        let reverse = AnimationEdits.schedule(delays: [0.1, 0.2, 0.3], speed: 1, direction: .reverse)
        XCTAssertEqual(reverse.map(\.index), [2, 1, 0])
        XCTAssertEqual(reverse.map(\.delay), [0.3, 0.2, 0.1])
        let boomerang = AnimationEdits.schedule(delays: delays, speed: 1, direction: .boomerang)
        XCTAssertEqual(boomerang.map(\.index), [0, 1, 2, 3, 2, 1])
    }

    func testVeryFastPlaybackMergesFramesInsteadOfGoingBelowTheBrowserMinimum() {
        let delays = [Double](repeating: 0.03, count: 12) // 0.36 s
        let fast = AnimationEdits.schedule(delays: delays, speed: 4, direction: .forward)
        XCTAssertTrue(fast.allSatisfy { $0.delay >= AnimationEdits.shortestDelay })
        XCTAssertLessThan(fast.count, 12)
        XCTAssertEqual(AnimationEdits.duration(fast), 0.09, accuracy: 0.03, "about a quarter of the time")
        let slow = AnimationEdits.schedule(delays: delays, speed: 0.5, direction: .forward)
        XCTAssertEqual(AnimationEdits.duration(slow), 0.72, accuracy: 0.01)
    }

    func testCropsAndSizes() {
        XCTAssertEqual(AnimationEdits.centreCrop(width: 400, height: 300, aspect: "1:1"), .init(x: 50, y: 0, width: 300, height: 300))
        XCTAssertEqual(AnimationEdits.centreCrop(width: 400, height: 300, aspect: "16:9"), .init(x: 0, y: 37, width: 400, height: 225))
        XCTAssertNil(AnimationEdits.centreCrop(width: 400, height: 300, aspect: "wide"))
        XCTAssertEqual(AnimationEdits.scaled(width: 960, height: 540, maxWidth: 480).height, 270)
        XCTAssertEqual(AnimationEdits.scaled(width: 300, height: 200, maxWidth: 480).width, 300, "never larger")
        XCTAssertEqual(AnimationEdits.frameName(7, of: 12), "frame-007.png")
        XCTAssertEqual(AnimationEdits.frameName(7, of: 1200), "frame-0007.png")
    }

    func testContentBoundsIgnoresPlainBorders() {
        let w = 20, h = 10
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 3..<6 { for x in 5..<9 { let o = (y * w + x) * 4; px[o] = 0; px[o + 1] = 0; px[o + 2] = 0 } }
        let box = px.withUnsafeBufferPointer { AnimationEdits.contentBounds(rgba: $0, width: w, height: h, bytesPerRow: w * 4) }
        XCTAssertEqual(box, .init(x: 5, y: 3, width: 4, height: 3))
        let blank = [UInt8](repeating: 255, count: w * h * 4)
        XCTAssertNil(blank.withUnsafeBufferPointer { AnimationEdits.contentBounds(rgba: $0, width: w, height: h, bytesPerRow: w * 4) })
        XCTAssertEqual(AnimationEdits.union(.init(x: 0, y: 0, width: 2, height: 2), .init(x: 5, y: 5, width: 1, height: 1)),
                       .init(x: 0, y: 0, width: 6, height: 6))
    }
}
