import AppKit
import Carbon.HIToolbox
import FitCore
import FitTools
import XCTest
@testable import FitApp

/// Snip Screen's pure parts: drawing marks, pixelating, cropping, OCR, file names, shortcuts and
/// where it shows up. Nothing here runs `screencapture`.
@MainActor
final class SnipTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        let name = "snip-\(UUID().uuidString)"
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: name)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Pictures

    /// RGBA bytes, row 0 at the top, so pixel (x, y) uses the same coordinates as annotations.
    struct Pixels {
        let width: Int, height: Int
        let bytes: [UInt8]

        init(_ image: CGImage) {
            width = image.width
            height = image.height
            var data = [UInt8](repeating: 0, count: width * height * 4)
            let ctx = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            bytes = data
        }

        func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let i = (y * width + x) * 4
            return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
        }

        func isWhite(_ x: Int, _ y: Int) -> Bool { let p = at(x, y); return p.r > 245 && p.g > 245 && p.b > 245 }
        func isRed(_ x: Int, _ y: Int) -> Bool { let p = at(x, y); return p.r > 200 && p.g < 110 && p.b < 110 }
        func isDark(_ x: Int, _ y: Int) -> Bool { let p = at(x, y); return p.r < 90 && p.g < 90 && p.b < 90 }

        func uniqueColours(in rect: CGRect) -> Int {
            var seen = Set<Int>()
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in Int(rect.minX)..<Int(rect.maxX) {
                    let p = at(x, y)
                    seen.insert(p.r << 16 | p.g << 8 | p.b)
                }
            }
            return seen.count
        }
    }

    /// A picture filled by `colour(x, y)`, with (0, 0) at the top left.
    func image(_ width: Int, _ height: Int, _ colour: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
        var data = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = colour(x, y)
                let i = (y * width + x) * 4
                data[i] = c.0; data[i + 1] = c.1; data[i + 2] = c.2; data[i + 3] = 255
            }
        }
        let ctx = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }

    func white(_ width: Int = 400, _ height: Int = 300) -> CGImage {
        image(width, height) { _, _ in (255, 255, 255) }
    }

    func render(_ base: CGImage, _ annotations: [SnipAnnotation], crop: CGRect? = nil) throws -> CGImage {
        try XCTUnwrap(SnipRenderer.render(base, SnipDocument(annotations: annotations, crop: crop)))
    }

    // MARK: Rendering

    func testNoMarksGivesThePictureBack() throws {
        let base = image(40, 30) { x, y in (UInt8(x * 6), UInt8(y * 8), 90) }
        let out = Pixels(try render(base, []))
        let original = Pixels(base)
        XCTAssertEqual(out.bytes, original.bytes)
    }

    func testRectangleIsOutlinedWhereItWasDrawn() throws {
        let out = Pixels(try render(white(), [SnipAnnotation(.rectangle(CGRect(x: 50, y: 40, width: 120, height: 80)), color: .red)]))
        XCTAssertTrue(out.isRed(51, 41), "top left corner, measured from the top")
        XCTAssertTrue(out.isRed(110, 41), "top edge")
        XCTAssertTrue(out.isRed(110, 118), "bottom edge")
        XCTAssertTrue(out.isRed(168, 80), "right edge")
        XCTAssertTrue(out.isWhite(110, 80), "the inside stays clear")
        XCTAssertTrue(out.isWhite(110, 30), "nothing above it")
        XCTAssertTrue(out.isWhite(110, 260), "nothing at the mirrored spot lower down")
    }

    func testRectangleDrawnBackwardsIsTheSame() throws {
        let forwards = Pixels(try render(white(), [SnipAnnotation(.rectangle(CGRect(x: 50, y: 40, width: 120, height: 80)))]))
        let backwards = Pixels(try render(white(), [SnipAnnotation(.rectangle(CGRect(x: 170, y: 120, width: -120, height: -80)))]))
        XCTAssertEqual(forwards.bytes, backwards.bytes)
    }

    func testArrowRunsFromStartToTip() throws {
        let out = Pixels(try render(white(), [SnipAnnotation(.arrow(from: CGPoint(x: 30, y: 200), to: CGPoint(x: 370, y: 200)), color: .red)]))
        XCTAssertTrue(out.isRed(40, 200), "shaft near the start")
        XCTAssertTrue(out.isRed(200, 200), "shaft in the middle")
        XCTAssertTrue(out.isRed(366, 200), "head near the tip")
        XCTAssertTrue(out.isRed(358, 205), "the head is wider than the shaft")
        XCTAssertFalse(out.isRed(40, 205), "the shaft is thin")
        XCTAssertTrue(out.isWhite(200, 100), "nothing at the mirrored spot")
        XCTAssertTrue(out.isWhite(385, 200), "nothing past the tip")
    }

    func testArrowHeadPointsAtTheTip() {
        let head = SnipRenderer.arrowHead(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 0), width: 4)
        XCTAssertEqual(head[0], CGPoint(x: 100, y: 0))
        XCTAssertLessThan(head[1].x, 100)
        XCTAssertEqual(head[1].x, head[2].x, accuracy: 0.001)
        XCTAssertEqual(head[1].y, -head[2].y, accuracy: 0.001)
        // A very short arrow still gets a head no longer than itself.
        let short = SnipRenderer.arrowHead(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 10, y: 0), width: 4)
        XCTAssertGreaterThanOrEqual(short[1].x, 0)
    }

    func testHighlightTintsLightAndLeavesDarkDark() throws {
        let base = image(200, 100) { x, _ in x < 100 ? (255, 255, 255) : (0, 0, 0) }
        let out = Pixels(try render(base, [SnipAnnotation(.highlight(CGRect(x: 20, y: 20, width: 160, height: 60)), color: .yellow)]))
        let lit = out.at(50, 50)
        XCTAssertGreaterThan(lit.r, 200)
        XCTAssertGreaterThan(lit.g, 180)
        XCTAssertLessThan(lit.b, 200, "white turns yellow")
        XCTAssertTrue(out.isDark(150, 50), "text under a highlighter stays readable")
        XCTAssertTrue(out.isWhite(50, 10), "outside the highlight")
    }

    func testTextIsDrawnBelowAndRightOfItsPoint() throws {
        let out = Pixels(try render(white(800, 600), [SnipAnnotation(.text("WWWW", at: CGPoint(x: 100, y: 100)), color: .black)]))
        var inside = 0, above = 0
        for y in 100..<140 { for x in 100..<220 where out.isDark(x, y) { inside += 1 } }
        for y in 40..<96 { for x in 100..<220 where out.isDark(x, y) { above += 1 } }
        XCTAssertGreaterThan(inside, 100, "the letters are under and to the right of the point")
        XCTAssertEqual(above, 0)
        // Blank text draws nothing.
        let blank = Pixels(try render(white(80, 60), [SnipAnnotation(.text("   ", at: CGPoint(x: 5, y: 5)))]))
        XCTAssertEqual(blank.bytes, Pixels(white(80, 60)).bytes)
    }

    func testMarksScaleWithTheCapture() {
        XCTAssertEqual(SnipStyle.lineWidth(for: CGSize(width: 400, height: 300)), 2)
        XCTAssertEqual(SnipStyle.lineWidth(for: CGSize(width: 3024, height: 1964)), 9)
        XCTAssertGreaterThan(SnipStyle.fontSize(for: CGSize(width: 3024, height: 1964)), SnipStyle.fontSize(for: CGSize(width: 800, height: 500)))
        XCTAssertGreaterThanOrEqual(SnipStyle.pixelBlock(for: CGSize(width: 50, height: 50)), 6)
    }

    // MARK: Crop

    func testCropKeepsTheChosenCorner() throws {
        let base = image(400, 300) { x, y in (x < 100 && y < 80) ? (0, 0, 0) : (255, 255, 255) }
        let cropped = try render(base, [], crop: CGRect(x: 0, y: 0, width: 100, height: 80))
        XCTAssertEqual(cropped.width, 100)
        XCTAssertEqual(cropped.height, 80)
        let out = Pixels(cropped)
        XCTAssertTrue(out.isDark(2, 2))
        XCTAssertTrue(out.isDark(97, 77))
    }

    func testCropKeepsMarksInPlaceAndStaysInsideThePicture() throws {
        let rect = SnipAnnotation(.rectangle(CGRect(x: 120, y: 100, width: 60, height: 40)), color: .red)
        let out = Pixels(try render(white(), [rect], crop: CGRect(x: 100, y: 90, width: 120.4, height: 70.6)))
        XCTAssertEqual(out.width, 121)
        XCTAssertEqual(out.height, 71)
        XCTAssertTrue(out.isRed(21, 11), "the rectangle's corner moved with the crop")
        let clipped = try render(white(), [], crop: CGRect(x: 350, y: 250, width: 200, height: 200))
        XCTAssertEqual(clipped.width, 50)
        XCTAssertEqual(clipped.height, 50)
        let outside = try render(white(), [], crop: CGRect(x: 500, y: 500, width: 20, height: 20))
        XCTAssertEqual(outside.width, 400, "a crop off the picture keeps it whole")
    }

    // MARK: Pixelate

    func testPixelateHidesDetailAndLeavesTheRestAlone() throws {
        let base = image(400, 300) { x, y in (UInt8((x * 37 + y * 91) % 256), UInt8((x * 13 + y * 7) % 256), UInt8((x * y) % 256)) }
        let area = CGRect(x: 100, y: 100, width: 160, height: 120)
        let out = Pixels(try render(base, [SnipAnnotation(.pixelate(area))]))
        let original = Pixels(base)
        let before = original.uniqueColours(in: area)
        let after = out.uniqueColours(in: area)
        XCTAssertLessThan(after * 10, before, "before \(before), after \(after)")
        // Neighbours inside one block now match (blocks are 6 pixels here).
        XCTAssertTrue(out.at(101, 101) == out.at(104, 104))
        XCTAssertTrue(out.at(101, 101) != original.at(101, 101) || out.at(104, 104) != original.at(104, 104))
        // Outside the area, nothing changed, right up to its edges.
        for (x, y) in [(10, 10), (99, 150), (260, 150), (180, 99), (180, 220), (399, 299), (0, 299)] {
            XCTAssertTrue(out.at(x, y) == original.at(x, y), "(\(x), \(y)) changed")
        }
    }

    func testPixelateKeepsColoursWhereTheyWere() throws {
        // Top half red, bottom half blue: after pixelating, the top is still red (not flipped).
        let base = image(200, 200) { _, y in y < 100 ? (255, 0, 0) : (0, 0, 255) }
        let out = Pixels(try render(base, [SnipAnnotation(.pixelate(CGRect(x: 0, y: 0, width: 200, height: 200)))]))
        XCTAssertTrue(out.isRed(100, 20))
        XCTAssertGreaterThan(out.at(100, 180).b, 200)
    }

    func testPixelateOffThePictureIsHarmless() throws {
        let base = white(100, 100)
        let out = try render(base, [SnipAnnotation(.pixelate(CGRect(x: 300, y: 300, width: 50, height: 50))),
                                    SnipAnnotation(.pixelate(CGRect(x: 10, y: 10, width: 1, height: 1)))])
        XCTAssertEqual(Pixels(out).bytes, Pixels(base).bytes)
    }

    // MARK: OCR

    func testCopyTextReadsTextDrawnOnASnip() async throws {
        let snip = try render(white(1200, 600), [SnipAnnotation(.text("HELLO SNIP 2026", at: CGPoint(x: 80, y: 200)), color: .black)])
        let text = try await SnipText.recognize(snip).get()
        XCTAssertTrue(text.uppercased().contains("HELLO"), text)
        XCTAssertTrue(text.contains("2026"), text)
    }

    func testCopyTextOnABlankSnipFindsNothing() async throws {
        let text = try await SnipText.recognize(white()).get()
        XCTAssertEqual(text, "")
    }

    // MARK: Saving

    func testFileNamesFollowMacScreenshots() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(SnipNaming.fileName(for: date, format: .png, timeZone: utc), "Snip 2027-01-15 at 08.00.00.png")
        XCTAssertEqual(SnipNaming.fileName(for: date, format: .jpg, timeZone: utc), "Snip 2027-01-15 at 08.00.00.jpg")
        XCTAssertEqual(SnipNaming.fileName(for: date, format: .png, timeZone: TimeZone(identifier: "America/New_York")!),
                       "Snip 2027-01-15 at 03.00.00.png")
    }

    func testNamesNeverOverwrite() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let utc = TimeZone(identifier: "UTC")!
        let first = SnipNaming.url(in: dir, for: date, format: .png, timeZone: utc)
        XCTAssertEqual(first.lastPathComponent, "Snip 2027-01-15 at 08.00.00.png")
        try Data("x".utf8).write(to: first)
        XCTAssertEqual(SnipNaming.url(in: dir, for: date, format: .png, timeZone: utc).lastPathComponent, "Snip 2027-01-15 at 08.00.00 2.png")
    }

    func testFormatsEncode() throws {
        let base = image(20, 20) { _, _ in (10, 200, 30) }
        let png = try XCTUnwrap(SnipFormat.png.data(for: base))
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let jpg = try XCTUnwrap(SnipFormat.jpg.data(for: base))
        XCTAssertEqual(Array(jpg.prefix(2)), [0xFF, 0xD8])
        // Transparent parts go white in a JPG, not black.
        let clearContext = try XCTUnwrap(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        clearContext.clear(CGRect(x: 0, y: 0, width: 10, height: 10))
        let clear = try XCTUnwrap(clearContext.makeImage())
        let flat = try XCTUnwrap(SnipFormat.jpg.data(for: clear))
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: flat)?.cgImage)
        XCTAssertTrue(Pixels(decoded).isWhite(5, 5))
    }

    func testEditorDrawsUndoesCropsAndSaves() throws {
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.snipSaveFolder.standardizedFileURL,
                       FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0].standardizedFileURL,
                       "the Desktop unless changed")
        prefs.snipFolder = dir
        prefs.snipFormat = .jpg
        let editor = SnipEditor(image: white(), scale: 2, date: Date(timeIntervalSince1970: 1_800_000_000), preferences: prefs)
        XCTAssertFalse(editor.canUndo)
        editor.add(.rectangle(CGRect(x: 10, y: 10, width: 50, height: 50)))
        XCTAssertTrue(editor.canUndo)
        XCTAssertTrue(Pixels(editor.preview).isRed(11, 11))
        editor.crop(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        XCTAssertNil(editor.document.crop, "a slip of the mouse isn't a crop")
        editor.crop(to: CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(editor.preview.width, 200)
        XCTAssertEqual(editor.visibleRect, CGRect(x: 0, y: 0, width: 200, height: 100))
        editor.undo()
        XCTAssertEqual(editor.preview.width, 400)
        // Text being typed is kept when saving.
        editor.beginText(at: CGPoint(x: 100, y: 100))
        editor.textDraftValue = "Note"
        editor.save()
        XCTAssertNil(editor.textDraft)
        XCTAssertEqual(editor.document.annotations.count, 2)
        let saved = try XCTUnwrap(editor.message?.reveal)
        XCTAssertEqual(saved.deletingLastPathComponent().standardizedFileURL, dir.standardizedFileURL)
        XCTAssertEqual(saved.pathExtension, "jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))
        editor.save()
        let second = try XCTUnwrap(editor.message?.reveal)
        XCTAssertNotEqual(saved, second, "a second save doesn't replace the first")
        // Undo goes back through every step.
        editor.undo(); editor.undo()
        XCTAssertFalse(editor.canUndo)
        XCTAssertTrue(editor.document.annotations.isEmpty)
    }

    func testEditorLayoutMapsViewToPixels() {
        // A Retina capture of 400×300 pixels is 200×150 points: shown at real size when there's room.
        let roomy = SnipLayout(visible: CGRect(x: 0, y: 0, width: 400, height: 300), scale: 2, in: CGSize(width: 600, height: 400))
        XCTAssertEqual(roomy.rect.size, CGSize(width: 200, height: 150))
        XCTAssertEqual(roomy.pixelsPerPoint, 2)
        let p = roomy.imagePoint(CGPoint(x: roomy.rect.minX + 50, y: roomy.rect.minY + 25))
        XCTAssertEqual(p, CGPoint(x: 100, y: 50))
        XCTAssertEqual(roomy.viewPoint(p), CGPoint(x: roomy.rect.minX + 50, y: roomy.rect.minY + 25))
        XCTAssertEqual(roomy.imagePoint(CGPoint(x: -100, y: 9999)), CGPoint(x: 0, y: 300), "clamped to the picture")
        // Shrunk to fit a small window, still mapping to the cropped part.
        let tight = SnipLayout(visible: CGRect(x: 100, y: 50, width: 400, height: 300), scale: 1, in: CGSize(width: 232, height: 182))
        XCTAssertEqual(tight.rect.size, CGSize(width: 200, height: 150))
        XCTAssertEqual(tight.imagePoint(CGPoint(x: tight.rect.minX, y: tight.rect.minY)), CGPoint(x: 100, y: 50))
        // The window fits the snip, within limits.
        XCTAssertEqual(SnipLayout.windowSize(imagePoints: CGSize(width: 100, height: 50), screen: CGSize(width: 1440, height: 900)),
                       CGSize(width: 620, height: 360))
        XCTAssertEqual(SnipLayout.windowSize(imagePoints: CGSize(width: 5000, height: 5000), screen: CGSize(width: 1440, height: 900)),
                       CGSize(width: 1080, height: 675))
    }

    // MARK: Shortcut

    func shortcut(_ key: Int, _ mods: Int, _ char: String) -> SnipShortcut {
        SnipShortcut(keyCode: UInt32(key), modifiers: UInt32(mods), key: char)
    }

    func testShortcutDisplay() {
        XCTAssertEqual(shortcut(kVK_ANSI_S, controlKey | shiftKey, "s").display, "⌃⇧S")
        XCTAssertEqual(shortcut(kVK_ANSI_2, cmdKey | shiftKey | optionKey | controlKey, "2").display, "⌃⌥⇧⌘2")
        XCTAssertEqual(shortcut(kVK_F6, 0, "").display, "F6")
        XCTAssertEqual(shortcut(kVK_Space, controlKey | shiftKey, " ").display, "⌃⇧Space")
    }

    func testShortcutsThatAreAllowed() {
        XCTAssertNil(shortcut(kVK_ANSI_S, controlKey | shiftKey, "s").problem)
        XCTAssertNil(shortcut(kVK_ANSI_4, controlKey | optionKey, "4").problem)
        XCTAssertNil(shortcut(kVK_ANSI_4, cmdKey | shiftKey | optionKey, "4").problem, "⌥⇧⌘4 isn't a macOS shortcut")
        XCTAssertNil(shortcut(kVK_F13, 0, "").problem, "a spare function key needs no modifiers")
    }

    func testShortcutsThatAreRefused() {
        for key in [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6] {
            XCTAssertNotNil(shortcut(key, cmdKey | shiftKey, "x").problem, "macOS's own screenshot keys")
            XCTAssertNotNil(shortcut(key, cmdKey | shiftKey | controlKey, "x").problem, "the copy-to-clipboard versions")
        }
        XCTAssertNotNil(shortcut(kVK_Space, controlKey | optionKey, " ").problem, "the tool search")
        XCTAssertNotNil(shortcut(kVK_ANSI_S, cmdKey | shiftKey, "s").problem, "too easy to clash with app menus")
        XCTAssertNotNil(shortcut(kVK_ANSI_S, 0, "s").problem)
        XCTAssertNotNil(shortcut(kVK_Escape, controlKey, "").problem)
        XCTAssertNotNil(shortcut(kVK_Return, controlKey | optionKey, "").problem)
    }

    func testShortcutIsOffUntilSetAndRemembered() throws {
        let prefs = Preferences(defaults: defaults)
        XCTAssertNil(prefs.snipShortcut, "off until the user picks one")
        XCTAssertEqual(prefs.snipFormat, .png)
        let chosen = shortcut(kVK_ANSI_S, controlKey | shiftKey, "s")
        prefs.snipShortcut = chosen
        prefs.snipFormat = .jpg
        prefs.snipFolder = dir
        let reloaded = Preferences(defaults: defaults)
        XCTAssertEqual(reloaded.snipShortcut, chosen)
        XCTAssertEqual(reloaded.snipFormat, .jpg)
        XCTAssertEqual(reloaded.snipSaveFolder.standardizedFileURL, dir.standardizedFileURL)
        reloaded.snipShortcut = nil
        XCTAssertNil(Preferences(defaults: defaults).snipShortcut)
    }

    // MARK: Where it shows up

    func testSnipIsOnTheToolsScreenAndInSearch() throws {
        let model = AppModel(preferences: Preferences(defaults: defaults),
                             license: LicenseManager(service: FakeLicenseService(), store: MemoryStore()),
                             history: FileHistory(defaults: defaults, directory: dir))
        let cards = ToolCardItem.all
        let index = try XCTUnwrap(cards.firstIndex { $0.id == SnipCenter.id })
        XCTAssertEqual(cards.filter { $0.id == SnipCenter.id }.count, 1)
        if let ocr = cards.firstIndex(where: { $0.id == "extract-text" }) {
            XCTAssertEqual(index, ocr + 1, "beside Extract Text")
        }
        XCTAssertEqual(cards[index].category, .images)
        XCTAssertFalse(cards[index].takes([dir.appendingPathComponent("a.png")]), "dropping files on it does nothing")
        XCTAssertNil(ToolRegistry.tool(id: SnipCenter.id), "not a file tool, so not in the CLI or MCP")
        XCTAssertEqual(ToolNames.name(for: SnipCenter.id), "Snip Screen")
        XCTAssertEqual(ToolIcon.symbol(for: SnipCenter.id), "scissors")
        for query in ["snip", "snipping tool", "print screen"] {
            XCTAssertEqual(model.search(query).first?.id, SnipCenter.id, query)
        }
        for query in ["screenshot", "screen capture", "annotate"] {
            XCTAssertTrue(model.search(query).prefix(5).contains { $0.id == SnipCenter.id }, query)
        }
        XCTAssertTrue(model.allHits.contains { $0.id == SnipCenter.id })
    }

    func testDelayChoicesAndMenuTitles() {
        XCTAssertEqual(SnipCenter.delays, [3, 5, 10])
        XCTAssertEqual(SnipMode.allCases.map(\.title), ["Snip Screen", "Snip Window", "Snip Full Screen"])
    }
}
