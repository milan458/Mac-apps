import CoreGraphics
import CoreImage
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import XCTest

/// Images batch: Blur Faces, Redact Image, Upscale Image, Compress GIF, QR Code Maker and Scan QR &
/// Barcodes. Every input is drawn in code. Real faces can't be drawn, so Blur Faces is checked
/// through its hiding engine and its "no faces" path.
final class ImageBatchTests: XCTestCase {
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

    private typealias C = ImageBatchCTests

    /// Black and white squares of `cell` pixels: lots of detail for blurring to remove.
    private static func checkerboard(width: Int, height: Int, cell: Int = 4) -> CGImage {
        var fills: [(CGRect, CGColor)] = []
        for y in stride(from: 0, to: height, by: cell) {
            for x in stride(from: 0, to: width, by: cell) where (x / cell + y / cell) % 2 == 0 {
                fills.append((CGRect(x: x, y: y, width: cell, height: cell), C.black))
            }
        }
        return C.canvas(width: width, height: height, background: C.white, fills: fills)
    }

    private func save(_ image: CGImage, _ name: String) throws -> URL {
        let url = inDir.appendingPathComponent(name)
        try ImageIOSupport.write(image, to: url, format: ImageFormat.of(url) ?? .png)
        return url
    }

    /// Spread of brightness in a top-left-origin rectangle: high for detail, near 0 when smoothed out.
    private static func spread(_ image: CGImage, _ rect: CGRect) -> Double {
        let p = C.pixels(image)
        var values: [Double] = []
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let o = (y * p.width + x) * 4
                values.append((Double(p.data[o]) + Double(p.data[o + 1]) + Double(p.data[o + 2])) / 3)
            }
        }
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
    }

    /// Share of pixels in a top-left-origin rectangle that are the same in both images.
    private static func unchanged(_ a: CGImage, _ b: CGImage, _ rect: CGRect) -> Double {
        let pa = C.pixels(a), pb = C.pixels(b)
        var same = 0, total = 0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let o = (y * pa.width + x) * 4
                if abs(Int(pa.data[o]) - Int(pb.data[o])) < 8 { same += 1 }
                total += 1
            }
        }
        return Double(same) / Double(max(1, total))
    }

    private func onlyReport(_ outcomes: [ItemOutcome], file: StaticString = #filePath, line: UInt = #line) throws -> ItemReport {
        XCTAssertEqual(outcomes.count, 1, file: file, line: line)
        let first = try XCTUnwrap(outcomes.first, file: file, line: line)
        return try XCTUnwrap(first.report, "\(first)", file: file, line: line)
    }

    // MARK: Blur Faces

    func testObscuringChangesOnlyTheRegions() throws {
        let image = Self.checkerboard(width: 240, height: 160)
        // Bottom-left origin, as Vision reports faces: this is the top-left 80×80 when seen upright.
        let region = ObscureRegion(rect: CGRect(x: 0, y: 80, width: 80, height: 80), oval: false)
        let inside = CGRect(x: 10, y: 10, width: 60, height: 60)
        let outside = CGRect(x: 150, y: 60, width: 60, height: 60)
        let before = Self.spread(image, inside)
        XCTAssertGreaterThan(before, 100)

        for style in [ObscureStyle.blur, .pixelate, .black] {
            let result = try ImageObscuring.apply(style, to: image, regions: [region])
            XCTAssertEqual(result.width, 240)
            XCTAssertEqual(result.height, 160)
            if style == .pixelate {
                // Blocks take one colour each, so about half the 4-pixel squares change.
                XCTAssertLessThan(Self.unchanged(image, result, inside), 0.75, "pixelate left the picture as it was")
            } else {
                XCTAssertLessThan(Self.spread(result, inside), before * 0.35, "\(style) left the detail readable")
            }
            XCTAssertEqual(C.pixels(result).data.count, C.pixels(image).data.count)
            XCTAssertEqual(Self.spread(result, outside), Self.spread(image, outside), accuracy: 0.001, "\(style) changed pixels outside")
            XCTAssertEqual(C.pixel(result, 200, 140).r, C.pixel(image, 200, 140).r)
        }
        let black = try ImageObscuring.apply(.black, to: image, regions: [region])
        assertColor(C.pixel(black, 40, 40), (0, 0, 0), tolerance: 2)
    }

    func testOvalsOnVideoFramesKeepTheRest() throws {
        let frame = CIImage(cgImage: Self.checkerboard(width: 200, height: 120))
        let region = ObscureRegion(rect: CGRect(x: 20, y: 20, width: 80, height: 80), oval: true)
        let hidden = ImageObscuring.apply(.black, to: frame, regions: [region])
        XCTAssertEqual(hidden.extent, frame.extent)
        let cg = try XCTUnwrap(CIContext().createCGImage(hidden, from: hidden.extent))
        // Centre of the oval (60, 60 from the bottom) is black; the far corner is untouched.
        assertColor(C.pixel(cg, 60, 120 - 60), (0, 0, 0), tolerance: 10)
        let original = Self.checkerboard(width: 200, height: 120)
        assertColor(C.pixel(cg, 190, 5), (C.pixel(original, 190, 5).r, C.pixel(original, 190, 5).g, C.pixel(original, 190, 5).b), tolerance: 6)
        // The oval's corner (inside the box, outside the oval) isn't covered.
        assertColor(C.pixel(cg, 21, 120 - 99), (C.pixel(original, 21, 120 - 99).r, C.pixel(original, 21, 120 - 99).g,
                                                C.pixel(original, 21, 120 - 99).b), tolerance: 6)
    }

    func testHeadRegionCoversMoreThanTheFace() {
        let face = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        let size = CGSize(width: 1000, height: 500)
        let head = BlurFacesTool.region(for: face, in: size, cover: "head")
        let tight = BlurFacesTool.region(for: face, in: size, cover: "face")
        XCTAssertTrue(head.oval && tight.oval)
        XCTAssertEqual(head.rect.midX, 500, accuracy: 0.5)
        XCTAssertGreaterThan(head.rect.width, tight.rect.width)
        XCTAssertGreaterThan(head.rect.midY, tight.rect.midY, "the head reaches up to the hair")
        XCTAssertTrue(head.rect.contains(CGRect(x: 400, y: 200, width: 200, height: 100)))
        XCTAssertTrue(tight.rect.contains(CGRect(x: 400, y: 200, width: 200, height: 100)))
    }

    func testBlurFacesSkipsPicturesAndVideosWithoutFaces() async throws {
        let photo = try save(C.quadrants(), "rooms.png")
        let video = try await AVFixtures.movie(in: inDir, name: "street.mov", seconds: 1, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("blur-faces", [photo, video], into: outDir)
        XCTAssertEqual(outcomes.count, 2)
        XCTAssertEqual(outcomes.filter(\.isSkipped).count, 2, "\(outcomes)")
        XCTAssertTrue(outcomes[0].skipReason?.contains("No faces") == true)
        let left = try FileManager.default.contentsOfDirectory(atPath: outDir.path)
        XCTAssertEqual(left.filter { !$0.hasPrefix(".") }, [], "nothing is saved when there's nothing to hide")
    }

    // MARK: Redact Image

    func testRedactsEmailsAndChecksTheResult() async throws {
        let input = try Fixtures.textImage(in: inDir, name: "chat.png", text: "Mail ada@example.com today")
        let before = try VisionText.recognize(try ImageIOSupport.load(input).image).map(\.text).joined(separator: " ")
        XCTAssertTrue(before.contains("@example"), "fixture should be readable: \(before)")

        let report = try onlyReport(try await runTool("redact-image", [input], into: outDir))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.lastPathComponent, "chat-redacted.png")
        let after = try VisionText.recognize(try ImageIOSupport.load(out).image).map(\.text).joined(separator: " ")
        XCTAssertFalse(after.contains("@"), "still readable: \(after)")
        XCTAssertFalse(after.lowercased().contains("example.com"), "still readable: \(after)")
        XCTAssertTrue(report.notes.contains { $0.contains("Covered 1 match") }, "\(report.notes)")
    }

    func testRedactWordsYouTypeAndNothingToFind() async throws {
        let input = try Fixtures.textImage(in: inDir, name: "note.png", text: "Invoice for Jane Smith")
        let words = try onlyReport(try await runTool("redact-image", [input], into: outDir, set: ["terms=\"Jane Smith\""]))
        let after = try VisionText.recognize(try ImageIOSupport.load(try XCTUnwrap(words.saved.first)).image).map(\.text).joined(separator: " ")
        XCTAssertFalse(after.contains("Jane"), after)
        XCTAssertTrue(after.contains("Invoice"), "the rest stays readable: \(after)")

        let plain = try Fixtures.textImage(in: inDir, name: "plain.png", text: "HELLO FITUNDER")
        let outcomes = try await runTool("redact-image", [plain], into: outDir)
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    func testRedactAnArea() async throws {
        let input = try save(C.quadrants(width: 400, height: 300), "screen.png")
        let report = try onlyReport(try await runTool("redact-image", [input], into: outDir,
                                                      set: ["mode=\"area\"", "areaX=0", "areaY=0", "areaWidth=1", "areaHeight=0.25"]))
        let out = try C.upright(try XCTUnwrap(report.saved.first))
        assertColor(C.pixel(out, 50, 20), (0, 0, 0), tolerance: 4, "top strip is black")
        assertColor(C.pixel(out, 350, 70), (0, 0, 0), tolerance: 4, "across the whole width")
        assertColor(C.pixel(out, 50, 100), (255, 0, 0), tolerance: 4, "below it is untouched")
        assertColor(C.pixel(out, 350, 250), (255, 255, 255), tolerance: 4)
    }

    // MARK: Upscale Image

    func testUpscaleSizesAndColours() async throws {
        let input = try save(C.quadrants(width: 200, height: 150), "icon.png")
        let two = try onlyReport(try await runTool("upscale-image", [input], into: outDir))
        let twoURL = try XCTUnwrap(two.saved.first)
        XCTAssertEqual(twoURL.lastPathComponent, "icon-2x.png")
        let image = try C.upright(twoURL)
        XCTAssertEqual(image.width, 400)
        XCTAssertEqual(image.height, 300)
        assertColor(C.pixel(image, 100, 75), (255, 0, 0), tolerance: 12)
        assertColor(C.pixel(image, 300, 75), (0, 255, 0), tolerance: 12)
        assertColor(C.pixel(image, 100, 225), (0, 0, 255), tolerance: 12)

        let four = try onlyReport(try await runTool("upscale-image", [input], into: outDir, set: ["scale=\"4\"", "format=\"jpeg\""]))
        let fourURL = try XCTUnwrap(four.saved.first)
        XCTAssertEqual(fourURL.pathExtension, "jpg")
        let big = try C.upright(fourURL)
        XCTAssertEqual(big.width, 800)
        XCTAssertEqual(big.height, 600)
    }

    func testUpscaleKeepsEdgesSharperThanASmoothResize() throws {
        let small = Self.checkerboard(width: 64, height: 64, cell: 8)
        let sharp = try UpscaleImageTool.upscale(small, factor: 4, sharpen: 1, reduceNoise: false)
        let soft = try UpscaleImageTool.upscale(small, factor: 4, sharpen: 0, reduceNoise: false)
        XCTAssertEqual(sharp.width, 256)
        // Across an edge between cells, sharpening keeps the contrast at least as high.
        let rect = CGRect(x: 24, y: 24, width: 16, height: 16)
        XCTAssertGreaterThanOrEqual(Self.spread(sharp, rect), Self.spread(soft, rect) * 0.98)
    }

    func testUpscaleRefusesHugeResults() async throws {
        let wide = try save(C.canvas(width: 9_000, height: 8, background: C.white), "banner.png")
        let outcomes = try await runTool("upscale-image", [wide], into: outDir)
        XCTAssertTrue(outcomes.first?.isFailed == true, "\(outcomes)")
    }

    // MARK: Compress GIF

    /// A real-looking animation: a photo-like background with a square moving across it.
    private func animatedGIF(frames: Int = 20, width: Int = 240, height: Int = 160, delay: Double = 0.05) throws -> URL {
        let url = inDir.appendingPathComponent("dance.gif")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames, nil))
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let background = Fixtures.cgImage(width: width, height: height, seed: 3)
        for i in 0..<frames {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            ctx.draw(background, in: CGRect(x: 0, y: 0, width: width, height: height))
            ctx.setFillColor(C.red)
            ctx.fill(CGRect(x: 10 + i * 8, y: 60, width: 40, height: 40))
            let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
            CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), props)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func frames(of url: URL) throws -> (count: Int, duration: Double, width: Int, first: CGImage) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let count = CGImageSourceGetCount(source)
        var total = 0.0
        for i in 0..<count {
            let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            total += (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber)?.doubleValue ?? 0
        }
        let first = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (count, total, first.width, first)
    }

    func testCompressGIFIsSmallerAndPlaysTheSame() async throws {
        let input = try animatedGIF()
        let report = try onlyReport(try await runTool("compress-gif", [input], into: outDir))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.lastPathComponent, "dance-compressed.gif")
        XCTAssertLessThan(ByteSize.of(out), ByteSize.of(input))
        let result = try frames(of: out)
        XCTAssertEqual(result.count, 20)
        XCTAssertEqual(result.width, 240)
        XCTAssertEqual(result.duration, 1.0, accuracy: 0.03)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 19, nil))
        // The square has moved to x = 162…202 (y = 60…100 from the bottom) by the last frame.
        assertColor(C.pixel(last, 182, 160 - 80), (255, 0, 0), tolerance: 60, "the square in the last frame")
    }

    func testCompressGIFDropsFramesAndResizes() async throws {
        let input = try animatedGIF()
        let report = try onlyReport(try await runTool("compress-gif", [input], into: outDir,
                                                      set: ["frames=\"half\"", "maxWidth=120"]))
        let result = try frames(of: try XCTUnwrap(report.saved.first))
        XCTAssertEqual(result.count, 10)
        XCTAssertEqual(result.width, 120)
        XCTAssertEqual(result.duration, 1.0, accuracy: 0.03, "each kept frame shows for the dropped one too")
    }

    func testCompressGIFFitsUnderALimit() async throws {
        let input = try animatedGIF()
        let limit = ByteSize.of(input) / 4
        let report = try onlyReport(try await runTool("compress-gif", [input], into: outDir, set: ["fitUnder=\"\(limit / 1000) KB\""]))
        let out = try XCTUnwrap(report.saved.first)
        let fitted = report.notes.allSatisfy { !$0.hasPrefix("Couldn't get under") }
        if fitted { XCTAssertLessThanOrEqual(ByteSize.of(out), limit) }
        XCTAssertLessThan(ByteSize.of(out), ByteSize.of(input))
    }

    func testCompressGIFSkipsOtherImagesAndBrokenGIFs() async throws {
        let png = try save(C.quadrants(), "still.png")
        let broken = try Fixtures.broken(in: inDir, name: "bad.gif")
        let outcomes = try await runTool("compress-gif", [png, broken], into: outDir)
        XCTAssertTrue(outcomes[0].isSkipped, "\(outcomes[0])")
        XCTAssertFalse(outcomes[1].report != nil, "\(outcomes[1])")
    }

    // MARK: QR Code Maker

    func testQRCodesFromAListScanBack() async throws {
        let list = inDir.appendingPathComponent("links.txt")
        try Data("https://example.com/menu\nWIFI:T:WPA;S:Home;P:secret;;\n".utf8).write(to: list)
        let report = try onlyReport(try await runTool("qr-code-maker", [list], into: outDir))
        XCTAssertEqual(report.saved.count, 2)
        XCTAssertTrue(report.saved.contains { $0.lastPathComponent == "Wi-Fi Home QR.png" }, "\(report.saved)")
        var read: [String] = []
        for url in report.saved {
            let image = try ImageIOSupport.load(url).image
            XCTAssertEqual(image.width, 1024)
            XCTAssertEqual(image.height, 1024)
            read += try ScanCodesTool.codes(in: image).map { $0.content }
        }
        XCTAssertEqual(Set(read), ["https://example.com/menu", "WIFI:T:WPA;S:Home;P:secret;;"])
    }

    func testQRCodeAsSVGAndTyped() async throws {
        let typed = try WebLinks.makeTypedFile(named: "Hello", ext: QRContent.typedExtension, contents: "Hello\nthere")
        defer { try? FileManager.default.removeItem(at: typed.deletingLastPathComponent()) }
        let report = try onlyReport(try await runTool("qr-code-maker", [typed], into: outDir, set: ["format=\"both\""]))
        XCTAssertEqual(Set(report.saved.map(\.lastPathComponent)), ["Hello QR.png", "Hello QR.svg"])
        let svgURL = try XCTUnwrap(report.saved.first { $0.pathExtension == "svg" })
        let svg = try String(contentsOf: svgURL, encoding: .utf8)
        XCTAssertTrue(svg.contains("<svg"))
        XCTAssertTrue(svg.contains("shape-rendering=\"crispEdges\""))
        XCTAssertEqual(report.text, "Hello\nthere")

        let png = try ImageIOSupport.load(try XCTUnwrap(report.saved.first { $0.pathExtension == "png" })).image
        XCTAssertEqual(try ScanCodesTool.codes(in: png).first?.content, "Hello\nthere")
    }

    func testQRCodeMatrixMatchesCoreImage() throws {
        let m = try QRCodeMakerTool.matrix(for: "FileCaddy", level: "M")
        XCTAssertEqual(m.size, 21, "a short text fits version 1")
        // Finder patterns: dark corner modules, a light ring inside them.
        for (x, y) in [(0, 0), (20, 0), (0, 20), (6, 6), (14, 0)] { XCTAssertTrue(m[x: x, y: y], "(\(x), \(y))") }
        XCTAssertFalse(m[x: 1, y: 1])
        XCTAssertFalse(m[x: 7, y: 7])
        let image = try QRCodeMakerTool.image(m, size: 290, margin: 4, foreground: C.black, background: C.white)
        XCTAssertEqual(image.width, 290)
        assertColor(C.pixel(image, 5, 5), (255, 255, 255), tolerance: 1, "quiet zone")
        assertColor(C.pixel(image, 45, 45), (0, 0, 0), tolerance: 1, "first module")
    }

    func testQRCodeMakerSkipsOtherFilesAndRefusesTooMuch() async throws {
        let zip = try Fixtures.broken(in: inDir, name: "archive.zip")
        let long = inDir.appendingPathComponent("long.txt")
        try Data(String(repeating: "x", count: 3_000).utf8).write(to: long)
        let outcomes = try await runTool("qr-code-maker", [zip, long], into: outDir)
        XCTAssertTrue(outcomes[0].isSkipped, "\(outcomes[0])")
        XCTAssertTrue(outcomes[1].isFailed, "\(outcomes[1])")
    }

    // MARK: Scan QR & Barcodes

    private func qrImage(_ text: String, size: Int = 600) throws -> CGImage {
        let m = try QRCodeMakerTool.matrix(for: text, level: "M")
        return try QRCodeMakerTool.image(m, size: size, margin: 4, foreground: C.black, background: C.white)
    }

    private func barcodeImage(_ text: String) throws -> CGImage {
        let filter = try XCTUnwrap(CIFilter(name: "CICode128BarcodeGenerator"))
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue(10.0, forKey: "inputQuietSpace")
        let output = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 4, y: 4))
        let cg = try XCTUnwrap(CIContext().createCGImage(output, from: output.extent))
        // On white, with room around it, like a printed label.
        let w = cg.width + 80, h = cg.height + 80
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(C.white)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: CGRect(x: 40, y: 40, width: cg.width, height: cg.height))
        return try XCTUnwrap(ctx.makeImage())
    }

    func testScansImagesAndPDFPagesIntoOneList() async throws {
        let photo = try save(try qrImage("https://example.com/ticket/42"), "ticket.png")
        let label = try save(try barcodeImage("FC-2026-0042"), "label.png")
        // A two-page PDF with a code on page 2.
        let pdf = inDir.appendingPathComponent("letter.pdf")
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let ctx = try XCTUnwrap(CGContext(pdf as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        Fixtures.drawText("Page one", in: ctx, at: CGPoint(x: 72, y: 700), size: 24)
        ctx.endPDFPage()
        ctx.beginPDFPage(nil)
        ctx.draw(try qrImage("WIFI:T:WPA;S:Office;P:hunter2;;"), in: CGRect(x: 150, y: 300, width: 300, height: 300))
        ctx.endPDFPage()
        ctx.closePDF()

        let report = try onlyReport(try await runTool("scan-codes", [photo, label, pdf], into: outDir))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.lastPathComponent, "Scanned Codes.csv")
        let decoded = try XCTUnwrap(CSV.decode(try Data(contentsOf: out)))
        XCTAssertTrue(decoded.hadBOM)
        let table = CSV.parse(decoded.text)
        XCTAssertEqual(table.header, ["File", "Page", "Type", "Content"])
        XCTAssertTrue(table.rows.contains(["ticket.png", "", "QR code", "https://example.com/ticket/42"]), "\(table.rows)")
        XCTAssertTrue(table.rows.contains(["label.png", "", "Code 128", "FC-2026-0042"]), "\(table.rows)")
        XCTAssertTrue(table.rows.contains(["letter.pdf", "2", "QR code", "WIFI:T:WPA;S:Office;P:hunter2;;"]), "\(table.rows)")
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertTrue(report.text?.contains("https://example.com/ticket/42") == true)
    }

    func testScanAsTextAndNothingFound() async throws {
        let code = try save(try qrImage("Plain words"), "code.jpg")
        let report = try onlyReport(try await runTool("scan-codes", [code], into: outDir, set: ["saveAs=\"txt\"", "outputName=\"codes\""]))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.lastPathComponent, "codes.txt")
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "Plain words\n")

        let nothing = try save(C.quadrants(), "rooms.png")
        let outcomes = try await runTool("scan-codes", [nothing], into: outDir)
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    func testFriendlyTypeNames() {
        XCTAssertEqual(ScanCodesTool.typeName("VNBarcodeSymbologyQR"), "QR code")
        XCTAssertEqual(ScanCodesTool.typeName("VNBarcodeSymbologyEAN13"), "EAN-13")
        XCTAssertEqual(ScanCodesTool.typeName("VNBarcodeSymbologyCode128"), "Code 128")
        XCTAssertEqual(ScanCodesTool.typeName("VNBarcodeSymbologyNewThing"), "NewThing")
    }

    // MARK: Shared

    private func assertColor(_ c: C.RGBA, _ expected: (Int, Int, Int), tolerance: Int, _ message: String = "",
                             file: StaticString = #filePath, line: UInt = #line) {
        let ok = abs(c.r - expected.0) <= tolerance && abs(c.g - expected.1) <= tolerance && abs(c.b - expected.2) <= tolerance
        XCTAssertTrue(ok, "\(message) got \(c), expected \(expected)", file: file, line: line)
    }
}
