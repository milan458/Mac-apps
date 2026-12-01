import CoreGraphics
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import XCTest

/// Launch batch C: Watermark, Crop Images, Rotate & Flip Images, Combine Images.
/// Fixtures are drawn in code with known colours so results can be checked pixel by pixel.
final class ImageBatchCTests: XCTestCase {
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

    // MARK: Helpers

    typealias RGBA = (r: Int, g: Int, b: Int, a: Int)

    // In sRGB: CGColor(red:green:blue:alpha:) is Generic RGB on macOS and would shift the values.
    static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, 1])!
    }
    static let red = srgb(1, 0, 0)
    static let green = srgb(0, 1, 0)
    static let blue = srgb(0, 0, 1)
    static let white = srgb(1, 1, 1)
    static let black = srgb(0, 0, 0)

    /// A canvas filled with `background`, then `fills` drawn as rectangles given from the TOP-left.
    static func canvas(width: Int, height: Int, background: CGColor, fills: [(CGRect, CGColor)] = []) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (rect, color) in fills {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY, width: rect.width, height: rect.height))
        }
        return ctx.makeImage()!
    }

    /// Four quadrants as stored: top-left red, top-right green, bottom-left blue, bottom-right white.
    static func quadrants(width: Int = 400, height: Int = 300) -> CGImage {
        let w = CGFloat(width) / 2, h = CGFloat(height) / 2
        return canvas(width: width, height: height, background: white, fills: [
            (CGRect(x: 0, y: 0, width: w, height: h), red),
            (CGRect(x: w, y: 0, width: w, height: h), green),
            (CGRect(x: 0, y: h, width: w, height: h), blue),
        ])
    }

    /// Writes `image` with an orientation tag and a capture date (so metadata can be checked).
    @discardableResult
    func write(_ image: CGImage, name: String, orientation: Int = 1) throws -> URL {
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

    /// The RGBA bytes of an image in sRGB, rows from the top.
    static func pixels(_ image: CGImage) -> (data: [UInt8], width: Int, height: Int) {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        data.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (data, w, h)
    }

    static func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> RGBA {
        let p = pixels(image)
        let o = (y * p.width + x) * 4
        return (Int(p.data[o]), Int(p.data[o + 1]), Int(p.data[o + 2]), Int(p.data[o + 3]))
    }

    /// Upright decode of a result.
    static func upright(_ url: URL) throws -> CGImage { try ImageIOSupport.load(url).image }

    func assertColor(_ c: RGBA, _ expected: (Int, Int, Int), tolerance: Int = 40, _ message: String = "",
                     file: StaticString = #filePath, line: UInt = #line) {
        let ok = abs(c.r - expected.0) <= tolerance && abs(c.g - expected.1) <= tolerance && abs(c.b - expected.2) <= tolerance
        XCTAssertTrue(ok, "\(message) got \(c), expected \(expected)", file: file, line: line)
    }

    static func orientation(_ url: URL) -> Int {
        (ImageIOSupport.properties(url)[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    }

    /// Colours of the centres of the four quadrants of an upright image: TL, TR, BL, BR.
    func quadrantColors(_ image: CGImage) -> [RGBA] {
        let w = image.width, h = image.height
        return [Self.pixel(image, w / 4, h / 4), Self.pixel(image, w * 3 / 4, h / 4),
                Self.pixel(image, w / 4, h * 3 / 4), Self.pixel(image, w * 3 / 4, h * 3 / 4)]
    }

    let R = (255, 0, 0), G = (0, 255, 0), B = (0, 0, 255), W = (255, 255, 255), K = (0, 0, 0)

    func assertQuadrants(_ image: CGImage, _ expected: [(Int, Int, Int)], file: StaticString = #filePath, line: UInt = #line) {
        let got = quadrantColors(image)
        for (i, name) in ["top-left", "top-right", "bottom-left", "bottom-right"].enumerated() {
            assertColor(got[i], expected[i], name, file: file, line: line)
        }
    }

    // MARK: Rotate & Flip

    func testOrientationMaths() {
        typealias T = RotateFlipImagesTool
        XCTAssertEqual(T.orientation(applying: .rotateRight, to: 1), 6)
        XCTAssertEqual(T.orientation(applying: .rotateLeft, to: 1), 8)
        XCTAssertEqual(T.orientation(applying: .rotate180, to: 1), 3)
        XCTAssertEqual(T.orientation(applying: .flipHorizontal, to: 1), 2)
        XCTAssertEqual(T.orientation(applying: .flipVertical, to: 1), 4)
        XCTAssertEqual(T.orientation(applying: .rotateLeft, to: 6), 1)
        XCTAssertEqual(T.orientation(applying: .rotateRight, to: 6), 3)
        var o = 1
        for _ in 0..<4 { o = T.orientation(applying: .rotateRight, to: o) }
        XCTAssertEqual(o, 1, "four quarter turns come back to upright")
        for start in 1...8 {
            let twice = T.orientation(applying: .flipHorizontal, to: T.orientation(applying: .flipHorizontal, to: start))
            XCTAssertEqual(twice, start, "flipping twice from \(start)")
        }
    }

    func testRotateRightJPEGOnlyChangesTheTag() async throws {
        let src = try write(Self.quadrants(), name: "photo.jpg")
        let outcomes = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=rotateRight"])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "photo-rotated.jpg")
        XCTAssertEqual(Self.orientation(r.saved[0]), 6)
        // Lossless: the stored pixels decode exactly as before.
        let before = try XCTUnwrap(CGImageSourceCreateWithURL(src as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let after = try XCTUnwrap(CGImageSourceCreateWithURL(r.saved[0] as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        XCTAssertEqual(before.dataProvider?.data as Data?, after.dataProvider?.data as Data?, "image data should be untouched")
        // Displayed turned clockwise: blue top-left, red top-right, white bottom-left, green bottom-right.
        let shown = try Self.upright(r.saved[0])
        XCTAssertEqual(shown.width, 300)
        XCTAssertEqual(shown.height, 400)
        assertQuadrants(shown, [B, R, W, G])
        let exif = ImageIOSupport.properties(r.saved[0])[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNotNil(exif?[kCGImagePropertyExifDateTimeOriginal], "metadata kept")
    }

    func testRotateRightPNGRotatesPixels() async throws {
        let src = try write(Self.quadrants(), name: "shot.png")
        let outcomes = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=rotateRight"])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].pathExtension, "png")
        XCTAssertEqual(Self.orientation(r.saved[0]), 1)
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(r.saved[0]))
        XCTAssertEqual(size.width, 300)
        XCTAssertEqual(size.height, 400)
        assertQuadrants(try Self.upright(r.saved[0]), [B, R, W, G])
    }

    func testRotateLeftAnd180Pixels() async throws {
        let src = try write(Self.quadrants(), name: "shot.png")
        let left = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=rotateLeft"])
        assertQuadrants(try Self.upright(try XCTUnwrap(left.first?.report, "\(left)").saved[0]), [G, W, R, B])
        let half = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=rotate180"])
        assertQuadrants(try Self.upright(try XCTUnwrap(half.first?.report, "\(half)").saved[0]), [W, B, G, R])
        let flipV = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=flipVertical"])
        assertQuadrants(try Self.upright(try XCTUnwrap(flipV.first?.report, "\(flipV)").saved[0]), [B, W, R, G])
    }

    func testFlipTagOnlyMatchesFlippedPixels() async throws {
        // Stored quadrants with tag 6: shown turned clockwise (blue, red / white, green).
        let src = try write(Self.quadrants(), name: "side.jpg", orientation: 6)
        assertQuadrants(try Self.upright(src), [B, R, W, G])
        let tag = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=flipHorizontal", "method=tagOnly"])
        let tagged = try XCTUnwrap(tag.first?.report, "\(tag)").saved[0]
        XCTAssertEqual(Self.orientation(tagged), 5)
        assertQuadrants(try Self.upright(tagged), [R, B, G, W])

        let px = try await runTool("rotate-flip-images", [src], into: outDir, set: ["action=flipHorizontal", "method=pixels"])
        let rotated = try XCTUnwrap(px.first?.report, "\(px)").saved[0]
        XCTAssertEqual(Self.orientation(rotated), 1)
        assertQuadrants(try Self.upright(rotated), [R, B, G, W])
    }

    func testFixOrientationBakesTheTagIntoThePixels() async throws {
        let src = try write(Self.quadrants(), name: "sideways.jpg", orientation: 6)
        let outcomes = try await runTool("rotate-flip-images", [src], into: outDir, preset: "Fix sideways photos")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "sideways-upright.jpg")
        XCTAssertEqual(Self.orientation(r.saved[0]), 1)
        // The stored pixels themselves are now portrait and upright.
        let raw = try XCTUnwrap(CGImageSourceCreateWithURL(r.saved[0] as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        XCTAssertEqual(raw.width, 300)
        XCTAssertEqual(raw.height, 400)
        assertQuadrants(raw, [B, R, W, G])

        let upright = try write(Self.quadrants(), name: "fine.jpg")
        let skipped = try await runTool("rotate-flip-images", [upright], into: outDir, preset: "Fix sideways photos")
        XCTAssertTrue(skipped.first?.isSkipped == true, "\(skipped)")
    }

    // MARK: Crop

    func testCropToSquareKeepsFormatAndMetadata() async throws {
        let src = try Fixtures.image(in: inDir, width: 1600, height: 1200)
        let outcomes = try await runTool("crop-images", [src], into: outDir, preset: "Square")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "photo-cropped.jpg")
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(r.saved[0]))
        XCTAssertEqual(size.width, 1200)
        XCTAssertEqual(size.height, 1200)
        let exif = ImageIOSupport.properties(r.saved[0])[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNotNil(exif?[kCGImagePropertyExifDateTimeOriginal], "capture date kept")
    }

    func testCropAnchorPicksTheSide() async throws {
        let src = try write(Self.quadrants(width: 400, height: 200), name: "wide.png")
        let left = try await runTool("crop-images", [src], into: outDir, set: ["aspect=\"1:1\"", "anchor=left"])
        let l = try Self.upright(try XCTUnwrap(left.first?.report, "\(left)").saved[0])
        XCTAssertEqual(l.width, 200)
        XCTAssertEqual(l.height, 200)
        assertColor(Self.pixel(l, 5, 5), R, tolerance: 0)
        assertColor(Self.pixel(l, 194, 5), R, tolerance: 0)
        assertColor(Self.pixel(l, 194, 194), B, tolerance: 0)

        let right = try await runTool("crop-images", [src], into: outDir, set: ["aspect=\"1:1\"", "anchor=right"])
        let rr = try Self.upright(try XCTUnwrap(right.first?.report, "\(right)").saved[0])
        assertColor(Self.pixel(rr, 5, 5), G, tolerance: 0)
        assertColor(Self.pixel(rr, 194, 194), W, tolerance: 0)
    }

    func testCropCustomRatioAndEdges() async throws {
        let src = try write(Self.quadrants(width: 400, height: 300), name: "q.png")
        let custom = try await runTool("crop-images", [src], into: outDir, set: ["mode=customAspect", "customRatio=\"2:1\""])
        let c = try XCTUnwrap(ImageIOSupport.pixelSize(try XCTUnwrap(custom.first?.report, "\(custom)").saved[0]))
        XCTAssertEqual(c.width, 400)
        XCTAssertEqual(c.height, 200)

        let edges = try await runTool("crop-images", [src], into: outDir,
                                      set: ["mode=edges", "unit=percent", "top=10", "bottom=10", "left=25", "right=25"])
        let e = try XCTUnwrap(ImageIOSupport.pixelSize(try XCTUnwrap(edges.first?.report, "\(edges)").saved[0]))
        XCTAssertEqual(e.width, 200)
        XCTAssertEqual(e.height, 240)

        let px = try await runTool("crop-images", [src], into: outDir, set: ["mode=edges", "top=50", "left=30"])
        let pImage = try Self.upright(try XCTUnwrap(px.first?.report, "\(px)").saved[0])
        XCTAssertEqual(pImage.width, 370)
        XCTAssertEqual(pImage.height, 250)

        let tooMuch = try await runTool("crop-images", [src], into: outDir, set: ["mode=edges", "left=300", "right=300"])
        XCTAssertTrue(tooMuch.first?.isFailed == true, "\(tooMuch)")
    }

    func testTrimBordersFindsTheContent() async throws {
        let image = Self.canvas(width: 500, height: 400, background: Self.white,
                                fills: [(CGRect(x: 100, y: 50, width: 200, height: 150), Self.red)])
        let src = try write(image, name: "scan.png")
        let outcomes = try await runTool("crop-images", [src], into: outDir, preset: "Trim borders")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let out = try Self.upright(r.saved[0])
        XCTAssertEqual(out.width, 200)
        XCTAssertEqual(out.height, 150)
        assertColor(Self.pixel(out, 0, 0), R, tolerance: 0)
        assertColor(Self.pixel(out, 199, 149), R, tolerance: 0)

        // A JPEG version, where the border isn't perfectly even, still trims to about the same box.
        let jpg = try write(image, name: "scan.jpg")
        let j = try await runTool("crop-images", [jpg], into: outDir, preset: "Trim borders")
        let js = try XCTUnwrap(ImageIOSupport.pixelSize(try XCTUnwrap(j.first?.report, "\(j)").saved[0]))
        XCTAssertEqual(Double(js.width), 200, accuracy: 4)
        XCTAssertEqual(Double(js.height), 150, accuracy: 4)

        let noBorder = try write(Self.quadrants(), name: "full.png")
        let skipped = try await runTool("crop-images", [noBorder], into: outDir, preset: "Trim borders")
        XCTAssertTrue(skipped.first?.isSkipped == true, "\(skipped)")
    }

    func testCropUsesTheUprightImage() async throws {
        // Stored 400×300 with tag 6 is shown as 300×400 portrait.
        let src = try write(Self.quadrants(), name: "turned.jpg", orientation: 6)
        let outcomes = try await runTool("crop-images", [src], into: outDir, set: ["aspect=\"1:1\"", "anchor=top"])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(Self.orientation(r.saved[0]), 1)
        let out = try Self.upright(r.saved[0])
        XCTAssertEqual(out.width, 300)
        XCTAssertEqual(out.height, 300)
        assertColor(Self.pixel(out, 10, 10), B)
        assertColor(Self.pixel(out, 290, 10), R)
    }

    func testCropAlreadyTheShapeIsSkipped() async throws {
        let src = try write(Self.quadrants(width: 300, height: 300), name: "square.png")
        let outcomes = try await runTool("crop-images", [src], into: outDir, preset: "Square")
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    // MARK: Watermark

    /// Pixels close to pure red.
    func redCount(_ image: CGImage, in rect: CGRect? = nil) -> Int {
        let p = Self.pixels(image)
        let area = rect ?? CGRect(x: 0, y: 0, width: p.width, height: p.height)
        var n = 0
        for y in Int(area.minY)..<Int(area.maxY) {
            for x in Int(area.minX)..<Int(area.maxX) {
                let o = (y * p.width + x) * 4
                if p.data[o] > 200 && p.data[o + 1] < 70 && p.data[o + 2] < 70 { n += 1 }
            }
        }
        return n
    }

    func testTextWatermarkInTheCentre() async throws {
        let src = try write(Self.canvas(width: 800, height: 600, background: Self.white), name: "plain.png")
        let outcomes = try await runTool("watermark", [src], into: outDir,
                                         set: ["text=\"WWW\"", "color=\"#FF0000\"", "opacity=1", "position=center", "textSize=15"])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "plain-watermarked.png")
        let out = try Self.upright(r.saved[0])
        XCTAssertEqual(out.width, 800)
        XCTAssertEqual(out.height, 600)
        XCTAssertGreaterThan(redCount(out, in: CGRect(x: 200, y: 200, width: 400, height: 200)), 2000, "text in the centre")
        XCTAssertEqual(redCount(out, in: CGRect(x: 0, y: 0, width: 150, height: 150)), 0, "corners untouched")
        assertColor(Self.pixel(out, 10, 590), W, tolerance: 0)
    }

    func testTiledWatermarkCoversTheWholeImage() async throws {
        let src = try write(Self.canvas(width: 800, height: 600, background: Self.white), name: "plain.png")
        let outcomes = try await runTool("watermark", [src], into: outDir,
                                         set: ["text=\"DRAFT\"", "color=\"#FF0000\"", "opacity=1", "position=tiled", "textSize=8"])
        let out = try Self.upright(try XCTUnwrap(outcomes.first?.report, "\(outcomes)").saved[0])
        for (x, y) in [(0, 0), (400, 0), (0, 300), (400, 300)] {
            XCTAssertGreaterThan(redCount(out, in: CGRect(x: x, y: y, width: 400, height: 300)), 200, "quadrant at \(x),\(y)")
        }
    }

    func testLogoWatermarkInTheCornerWithOpacity() async throws {
        let logo = try write(Self.canvas(width: 100, height: 100, background: Self.green), name: "logo.png")
        let src = try write(Self.canvas(width: 1000, height: 800, background: Self.white), name: "photo.png")
        // Logo's longer side = 20% of 800 = 160 px; margin = 3% of 800 = 24 px, so it covers x 816…976, y 616…776.
        let solid = try await runTool("watermark", [src], into: outDir,
                                      set: ["kind=logo", "logoPath=\"\(logo.path)\"", "logoSize=20", "opacity=1", "position=bottomRight"])
        let s = try Self.upright(try XCTUnwrap(solid.first?.report, "\(solid)").saved[0])
        assertColor(Self.pixel(s, 896, 696), G, tolerance: 2)
        assertColor(Self.pixel(s, 820, 620), G, tolerance: 2)
        assertColor(Self.pixel(s, 990, 790), W, tolerance: 0)
        assertColor(Self.pixel(s, 100, 100), W, tolerance: 0)

        let faint = try await runTool("watermark", [src], into: outDir,
                                      set: ["kind=logo", "logoPath=\"\(logo.path)\"", "opacity=0.5", "position=topLeft"])
        let f = try Self.upright(try XCTUnwrap(faint.first?.report, "\(faint)").saved[0])
        assertColor(Self.pixel(f, 100, 100), (128, 255, 128), tolerance: 12)
    }

    func testWatermarkJPEGKeepsFormatAndMetadata() async throws {
        let src = try Fixtures.image(in: inDir, width: 1200, height: 900)
        let outcomes = try await runTool("watermark", [src], into: outDir, set: ["text=\"© Test\""], preset: "Photo credit")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].pathExtension, "jpg")
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(r.saved[0]))
        XCTAssertEqual(size.width, 1200)
        let exif = ImageIOSupport.properties(r.saved[0])[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNotNil(exif?[kCGImagePropertyExifDateTimeOriginal])
    }

    func testWatermarkWithoutTextOrLogoFailsClearly() async throws {
        let src = try write(Self.canvas(width: 200, height: 200, background: Self.white), name: "a.png")
        let noText = try await runTool("watermark", [src], into: outDir)
        XCTAssertTrue(noText.first?.failure?.message.contains("text") == true, "\(noText)")
        let noLogo = try await runTool("watermark", [src], into: outDir, set: ["kind=logo"])
        XCTAssertTrue(noLogo.first?.failure?.message.contains("logo") == true, "\(noLogo)")
    }

    func testWatermarkPDFStampsEveryPageAndKeepsText() async throws {
        let src = try Fixtures.pdf(in: inDir, pages: 2)
        // Top left, well away from the page's own text, so the text check can't be confused by overlap.
        let outcomes = try await runTool("watermark", [src], into: outDir,
                                         set: ["opacity=1", "position=topLeft"], preset: "Draft, tiled")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].pathExtension, "pdf")
        let doc = try XCTUnwrap(PDFDocument(url: r.saved[0]))
        XCTAssertEqual(doc.pageCount, 2)
        for i in 0..<2 {
            let page: PDFPage = try XCTUnwrap(doc.page(at: i))
            XCTAssertTrue(page.string?.contains("Page \(i + 1) of 2") == true, page.string ?? "")
            let image = try PDFSupport.image(of: page, dpi: 72)
            XCTAssertGreaterThan(redCount(image), 300, "page \(i + 1) has the red watermark")
        }
    }

    // MARK: Combine

    func testCombineSideBySideMatchesHeights() async throws {
        let a = try write(Self.canvas(width: 400, height: 300, background: Self.red), name: "a-before.png")
        let b = try write(Self.canvas(width: 200, height: 150, background: Self.blue), name: "b-after.png")
        let outcomes = try await runTool("combine-images", [a, b], into: outDir, set: ["spacing=10"])
        XCTAssertEqual(outcomes.count, 1, "one combined result")
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "a-before-combined.png")
        let out = try Self.upright(r.saved[0])
        // 10 + 200 + 10 + 200 + 10 wide, 10 + 150 + 10 high.
        XCTAssertEqual(out.width, 430)
        XCTAssertEqual(out.height, 170)
        assertColor(Self.pixel(out, 110, 85), R, tolerance: 2)
        assertColor(Self.pixel(out, 320, 85), B, tolerance: 2)
        assertColor(Self.pixel(out, 215, 85), W, tolerance: 0)
        assertColor(Self.pixel(out, 3, 3), W, tolerance: 0)
    }

    func testCombineStackedWithoutMatching() async throws {
        let a = try write(Self.canvas(width: 400, height: 300, background: Self.red), name: "a.png")
        let b = try write(Self.canvas(width: 200, height: 100, background: Self.blue), name: "b.png")
        let outcomes = try await runTool("combine-images", [a, b], into: outDir,
                                         set: ["layout=stacked", "matchSize=false", "spacing=0", "background=\"#000000\""])
        let out = try Self.upright(try XCTUnwrap(outcomes.first?.report, "\(outcomes)").saved[0])
        XCTAssertEqual(out.width, 400)
        XCTAssertEqual(out.height, 400)
        assertColor(Self.pixel(out, 200, 150), R, tolerance: 2)
        assertColor(Self.pixel(out, 200, 350), B, tolerance: 2)
        assertColor(Self.pixel(out, 50, 350), K, tolerance: 0)
    }

    func testCombineGridAsJPG() async throws {
        let colors = [Self.red, Self.green, Self.blue]
        let urls = try colors.enumerated().map { i, c in
            try write(Self.canvas(width: 100, height: 100, background: c), name: "\(i).png")
        }
        let outcomes = try await runTool("combine-images", urls, into: outDir,
                                         set: ["layout=grid", "columns=2", "spacing=0", "format=jpeg", "background=\"#000000\"",
                                               "outputName=\"grid\""])
        let r = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(r.saved[0].lastPathComponent, "grid.jpg")
        let out = try Self.upright(r.saved[0])
        XCTAssertEqual(out.width, 200)
        XCTAssertEqual(out.height, 200)
        assertColor(Self.pixel(out, 50, 50), R)
        assertColor(Self.pixel(out, 150, 50), G)
        assertColor(Self.pixel(out, 50, 150), B)
        assertColor(Self.pixel(out, 150, 150), K)
    }

    func testCombineLongestSideLimitAndOneImage() async throws {
        let a = try write(Self.canvas(width: 1000, height: 500, background: Self.red), name: "a.png")
        let b = try write(Self.canvas(width: 1000, height: 500, background: Self.blue), name: "b.png")
        let outcomes = try await runTool("combine-images", [a, b], into: outDir, set: ["spacing=0", "maxLongEdge=1000"])
        let size = try XCTUnwrap(ImageIOSupport.pixelSize(try XCTUnwrap(outcomes.first?.report, "\(outcomes)").saved[0]))
        XCTAssertEqual(size.width, 1000)
        XCTAssertEqual(size.height, 250)

        let single = try await runTool("combine-images", [a], into: outDir)
        XCTAssertTrue(single.first?.isSkipped == true, "\(single)")
    }

    func testCombineArrangement() {
        var o = CombineImagesTool.Options()
        o.layout = .grid
        o.columns = 2
        o.spacing = 5
        o.matchSize = false
        let a = CombineImagesTool.arrange(sizes: [(100, 50), (60, 80), (100, 100)], options: o)
        XCTAssertEqual(a.width, 5 + 100 + 5 + 100 + 5)
        XCTAssertEqual(a.height, 5 + 80 + 5 + 100 + 5)
        XCTAssertEqual(a.frames.count, 3)
        XCTAssertEqual(a.frames[1], CGRect(x: 5 + 100 + 5 + 20, y: 5, width: 60, height: 80))
        XCTAssertEqual(a.frames[2].minY, 90)
    }
}
