import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import PDFKit
import XCTest

/// Next 50, week 3: Clean Up Text, Compare Documents, Icon & Favicon Maker, Edit GIF, Image to
/// SVG and Remove Video Background, run through the real job pipeline with generated files.
final class Week3ToolsTests: XCTestCase {
    private var dir: URL!
    private var out: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
        out = dir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func saved(_ outcome: ItemOutcome?, file: StaticString = #filePath, line: UInt = #line) throws -> [URL] {
        let report = try XCTUnwrap(outcome?.report, "not done: \(String(describing: outcome))", file: file, line: line)
        XCTAssertFalse(report.saved.isEmpty, file: file, line: line)
        return report.saved
    }

    // MARK: Clean Up Text

    func testCleanUpTextTitleCaseAndTidy() async throws {
        let input = try write("the  quick brown fox\n\n\n\njumps over   the lazy dog  \n", "notes.txt")
        let outcomes = try await runTool("clean-up-text", [input], into: out, preset: "Title Case")
        let file = try XCTUnwrap(try saved(outcomes.first).first)
        XCTAssertEqual(file.lastPathComponent, "notes-cleaned.txt")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "The Quick Brown Fox\n\nJumps Over the Lazy Dog\n")
        XCTAssertEqual(try String(contentsOf: input, encoding: .utf8), "the  quick brown fox\n\n\n\njumps over   the lazy dog  \n", "original untouched")
    }

    func testCleanUpTextSortsDedupesAndSkipsWhenClean() async throws {
        let list = try write("pear\napple\npear\nBanana\n", "list.csv")
        let sorted = try await runTool("clean-up-text", [list], into: out, preset: "Sort, no duplicates")
        let file = try XCTUnwrap(try saved(sorted.first).first)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "apple\nBanana\npear\n")
        XCTAssertTrue(sorted.first?.report?.notes.contains { $0.contains("Removed 1 repeated line") } ?? false)

        let clean = try write("Already tidy.\n", "tidy.md")
        let skipped = try await runTool("clean-up-text", [clean], into: out)
        XCTAssertTrue(skipped.first?.skipReason?.contains("Already clean") ?? false, "\(String(describing: skipped.first))")
        let bad = try await runTool("clean-up-text", [clean], into: out, set: ["textCase=\"shouty\""])
        XCTAssertTrue(bad.first?.isFailed ?? false)
    }

    // MARK: Compare Documents

    func testCompareTextFilesMakesAHighlightedReport() async throws {
        let old = try write("Dear Sam,\nThe meeting is on Monday at 10.\nBring the report.\n", "letter v1.txt")
        let new = try write("Dear Sam,\nThe meeting is on Tuesday at 10.\nBring the report.\nThanks!\n", "letter v2.txt")
        let outcomes = try await runTool("compare-documents", [old, new], into: out)
        XCTAssertEqual(outcomes.count, 1)
        let file = try XCTUnwrap(try saved(outcomes.first).first)
        XCTAssertEqual(file.pathExtension, "html")
        let html = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(html.contains("<del>Monday</del><ins>Tuesday</ins>"), html)
        XCTAssertTrue(html.contains("<ins>Thanks!"), html)
        XCTAssertTrue(outcomes.first?.report?.notes.first?.contains("2 words added") ?? false, "\(String(describing: outcomes.first?.report?.notes))")

        let same = try await runTool("compare-documents", [old, old], into: out)
        XCTAssertTrue(same.first?.skipReason?.contains("No differences") ?? false)
        let one = try await runTool("compare-documents", [old], into: out)
        XCTAssertTrue(one.first?.failure?.message.contains("exactly two files") ?? false)
    }

    func testCompareRTFWithTextAndPDFReport() async throws {
        let rtfText = NSAttributedString(string: "Version one of the plan.\nShip on Friday.\n")
        let rtfData = try rtfText.data(from: NSRange(location: 0, length: rtfText.length),
                                       documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let old = dir.appendingPathComponent("plan.rtf")
        try rtfData.write(to: old)
        let new = try write("Version two of the plan.\nShip on Friday.\n", "plan.txt")
        let outcomes = try await runTool("compare-documents", [old, new], into: out, preset: "Report as PDF")
        let file = try XCTUnwrap(try saved(outcomes.first).first)
        XCTAssertEqual(file.pathExtension, "pdf")
        let doc = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 1)
        let text = doc.string ?? ""
        XCTAssertTrue(text.contains("two"), text)
        XCTAssertTrue(text.contains("What changed"), text)
    }

    func testComparePDFsByTextAndByPicture() async throws {
        let old = try Fixtures.pdf(in: dir, name: "old.pdf", pages: 2, textPrefix: "Chapter")
        let new = try Fixtures.pdf(in: dir, name: "new.pdf", pages: 2, textPrefix: "Section")
        let text = try await runTool("compare-documents", [old, new], into: out, preset: "Line by line")
        let html = try String(contentsOf: try XCTUnwrap(try saved(text.first).first), encoding: .utf8)
        XCTAssertTrue(html.contains("<del>Chapter</del><ins>Section</ins>"), html)

        let visual = try await runTool("compare-documents", [old, new], into: out, preset: "Spot changes in PDF pages")
        let report = try XCTUnwrap(try saved(visual.first).first)
        let doc = try XCTUnwrap(PDFDocument(url: report))
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertTrue(visual.first?.report?.notes.first?.contains("pages 1, 2") ?? false, "\(String(describing: visual.first?.report?.notes))")

        let same = try await runTool("compare-documents", [old, old], into: out, preset: "Spot changes in PDF pages")
        XCTAssertTrue(same.first?.isSkipped ?? false, "\(String(describing: same.first))")
        let txt = try write("not a pdf", "a.txt")
        let wrong = try await runTool("compare-documents", [txt, old], into: out, preset: "Spot changes in PDF pages")
        XCTAssertTrue(wrong.first?.failure?.message.contains("two PDFs") ?? false)
    }

    func testChangedAreasFromCoreImageDifference() throws {
        func picture(box: Bool) -> CGImage {
            let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
            if box {
                ctx.setFillColor(CGColor(gray: 0, alpha: 1))
                ctx.fill(CGRect(x: 150, y: 70, width: 20, height: 20)) // near the top-right
            }
            return ctx.makeImage()!
        }
        let boxes = CompareDocumentsTool.differences(picture(box: false), picture(box: true), context: CIContext())
        XCTAssertEqual(boxes.count, 1)
        let b = try XCTUnwrap(boxes.first)
        XCTAssertTrue(b.x <= 150 && b.x + b.width >= 170, "\(b)")
        XCTAssertTrue(b.y <= 10 && b.y + b.height >= 30, "measured from the top: \(b)")
    }

    // MARK: Icon & Favicon Maker

    private func logo(width: Int = 600, height: Int = 400) throws -> URL {
        try Fixtures.image(in: dir, name: "logo.png", width: width, height: height, alpha: true)
    }

    func testFaviconSet() async throws {
        let outcomes = try await runTool("icon-maker", [try logo()], into: out, preset: "Favicon set")
        let folder = try XCTUnwrap(try saved(outcomes.first).first)
        XCTAssertEqual(folder.lastPathComponent, "logo favicon")
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        XCTAssertEqual(names, ["favicon.ico", "favicon-16x16.png", "favicon-32x32.png", "apple-touch-icon.png",
                               "android-chrome-192x192.png", "android-chrome-512x512.png", "site.webmanifest", "add-to-head.html"])
        let ico = try Data(contentsOf: folder.appendingPathComponent("favicon.ico"))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(ico as CFData, nil))
        var widths: [Int] = []
        for i in 0..<CGImageSourceGetCount(source) {
            widths.append(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, i, nil)).width)
        }
        XCTAssertEqual(widths.sorted(), [16, 32, 48])
        let touch = try ImageIOSupport.load(folder.appendingPathComponent("apple-touch-icon.png"))
        XCTAssertEqual(touch.width, 180)
        XCTAssertEqual(touch.height, 180)
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("site.webmanifest"))) as? [String: Any]
        XCTAssertEqual(manifest?["name"] as? String, "logo")
    }

    func testWindowsMacAndIOSIconsAndBackToPNG() async throws {
        let input = try logo(width: 1100, height: 1100)
        let windows = try await runTool("icon-maker", [input], into: out, preset: "Windows .ico")
        let ico = try XCTUnwrap(try saved(windows.first).first)
        XCTAssertEqual(ico.pathExtension, "ico")
        let icoSource = try XCTUnwrap(CGImageSourceCreateWithURL(ico as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(icoSource), IconSets.windowsICOSizes.count)

        let mac = try await runTool("icon-maker", [input], into: out, preset: "Mac .icns")
        let icns = try XCTUnwrap(try saved(mac.first).first)
        let icnsSource = try XCTUnwrap(CGImageSourceCreateWithURL(icns as CFURL, nil))
        var largest = 0
        for i in 0..<CGImageSourceGetCount(icnsSource) {
            largest = max(largest, CGImageSourceCreateImageAtIndex(icnsSource, i, nil)?.width ?? 0)
        }
        XCTAssertEqual(largest, 1024)

        let ios = try await runTool("icon-maker", [input], into: out, preset: "iOS app icon")
        let set = try XCTUnwrap(try saved(ios.first).first)
        XCTAssertEqual(set.pathExtension, "appiconset")
        let marketing = try ImageIOSupport.load(set.appendingPathComponent("Icon-1024@1x.png"))
        XCTAssertEqual(marketing.width, 1024)
        XCTAssertFalse(marketing.hasAlpha && Self.cornerAlpha(marketing.image) < 255, "iOS icons are opaque")
        XCTAssertNotNil(try JSONSerialization.jsonObject(with: Data(contentsOf: set.appendingPathComponent("Contents.json"))))

        let back = try await runTool("icon-maker", [ico], into: out, preset: "ICO to PNG")
        let png = try XCTUnwrap(try saved(back.first).first)
        XCTAssertEqual(png.pathExtension, "png")
        XCTAssertEqual(try ImageIOSupport.load(png).width, 256)
        let notIcon = try await runTool("icon-maker", [input], into: out, preset: "ICO to PNG")
        XCTAssertTrue(notIcon.first?.isSkipped ?? false)
    }

    func testIconSetCanBeZipped() async throws {
        let outcomes = try await runTool("icon-maker", [try logo()], into: out, set: ["zip=true"])
        let zip = try XCTUnwrap(try saved(outcomes.first).first)
        XCTAssertEqual(zip.pathExtension, "zip")
        let archive = try ZipArchive(data: Data(contentsOf: zip))
        XCTAssertTrue(archive.contains("favicon.ico"))
        XCTAssertTrue(archive.contains("site.webmanifest"))
    }

    static func cornerAlpha(_ image: CGImage) -> Int {
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Int(px[3])
    }

    // MARK: Edit GIF

    /// An animated picture whose frame i is white with a black square at x = i × 30.
    private func animation(_ name: String = "dance.gif", frames: Int = 6, delay: Double = 0.1) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let isGIF = name.hasSuffix(".gif")
        let type = isGIF ? "com.compuserve.gif" : "public.png"
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, frames, nil))
        let loop: [CFString: Any] = isGIF ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
            : [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]]
        CGImageDestinationSetProperties(dest, loop as CFDictionary)
        for i in 0..<frames {
            let ctx = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fill(CGRect(x: i * 30, y: 30, width: 20, height: 40))
            let props: [CFString: Any] = isGIF ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]]
                : [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: delay]]
            CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func frames(_ url: URL) throws -> (images: [CGImage], delays: [Double]) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        var images: [CGImage] = [], delays: [Double] = []
        for i in 0..<CGImageSourceGetCount(source) {
            images.append(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, i, nil)))
            delays.append(GIFToVideoTool.delay(source, at: i) ?? 0)
        }
        return (images, delays)
    }

    /// Where the black square is in a frame (its left edge as a share of the width), or nil.
    private func squareX(_ image: CGImage) -> Double? {
        let w = image.width, h = image.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let row = h / 2
        for x in 0..<w where px[(row * w + x) * 4] < 80 { return Double(x) / Double(w) }
        return nil
    }

    func testReverseAndSpeedUp() async throws {
        let gif = try animation()
        let reversed = try await runTool("edit-gif", [gif], into: out, preset: "Reverse")
        let r = try frames(try XCTUnwrap(try saved(reversed.first).first))
        XCTAssertEqual(r.images.count, 6)
        XCTAssertEqual(try XCTUnwrap(squareX(r.images[0])), 150.0 / 200, accuracy: 0.02, "starts with the last frame")
        XCTAssertEqual(try XCTUnwrap(squareX(r.images[5])), 0, accuracy: 0.02)

        let fast = try await runTool("edit-gif", [gif], into: out, preset: "2× speed")
        let f = try frames(try XCTUnwrap(try saved(fast.first).first))
        XCTAssertEqual(f.images.count, 6)
        for d in f.delays { XCTAssertEqual(d, 0.05, accuracy: 0.011) }

        let nothing = try await runTool("edit-gif", [gif], into: out)
        XCTAssertTrue(nothing.first?.skipReason?.contains("Nothing to change") ?? false)
    }

    func testCropResizeSplitAndConvert() async throws {
        let gif = try animation()
        let cropped = try await runTool("edit-gif", [gif], into: out, preset: "Crop")
        let c = try frames(try XCTUnwrap(try saved(cropped.first).first))
        XCTAssertEqual(c.images.first?.width, 100)
        XCTAssertEqual(c.images.first?.height, 100)

        let small = try await runTool("edit-gif", [gif], into: out, set: ["maxWidth=100"])
        let s = try frames(try XCTUnwrap(try saved(small.first).first))
        XCTAssertEqual(s.images.first?.width, 100)
        XCTAssertEqual(s.images.first?.height, 50)

        let split = try await runTool("edit-gif", [gif], into: out, preset: "Split into frames")
        let folder = try XCTUnwrap(try saved(split.first).first)
        XCTAssertEqual(folder.lastPathComponent, "dance frames")
        let pngs = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(pngs, (1...6).map { AnimationEdits.frameName($0, of: 6) })
        let third = try ImageIOSupport.load(folder.appendingPathComponent(pngs[2])).image
        XCTAssertEqual(try XCTUnwrap(squareX(third)), 60.0 / 200, accuracy: 0.02)

        let apng = try animation("dance.png", frames: 4)
        let converted = try await runTool("edit-gif", [apng], into: out, preset: "WebP to GIF")
        let gifOut = try XCTUnwrap(try saved(converted.first).first)
        XCTAssertEqual(gifOut.pathExtension, "gif")
        XCTAssertEqual(try frames(gifOut).images.count, 4)

        let broken = try Fixtures.broken(in: dir, name: "broken.gif")
        let failed = try await runTool("edit-gif", [broken], into: out, preset: "Reverse")
        XCTAssertTrue(failed.first?.isFailed ?? false)
    }

    // MARK: Image to SVG

    /// White, with a red square (50…150, 50…150 from the top-left) and a blue circle.
    private func shapes() throws -> URL {
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        ctx.setFillColor(CGColor(red: 0.85, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 50, y: 150, width: 100, height: 100)) // bottom-left origin: top edge at 50
        ctx.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 230, y: 80, width: 120, height: 120))
        let url = dir.appendingPathComponent("shapes.png")
        try ImageIOSupport.write(ctx.makeImage()!, to: url, format: .png)
        return url
    }

    func testLogoBecomesTwoColouredShapes() async throws {
        let outcomes = try await runTool("image-to-svg", [try shapes()], into: out, preset: "Logo")
        let file = try XCTUnwrap(try saved(outcomes.first).first)
        XCTAssertEqual(file.pathExtension, "svg")
        let svg = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(XMLParser(data: Data(svg.utf8)).parse(), "valid XML")
        XCTAssertTrue(svg.contains("viewBox=\"0 0 400 300\""))
        let fills = svg.components(separatedBy: "fill=\"#").dropFirst().map { String($0.prefix(6)) }
        XCTAssertEqual(fills.count, 2, "red and blue, the white background left out: \(fills)")
        func rgb(_ hex: String) -> (Int, Int, Int) {
            let v = Int(hex, radix: 16) ?? 0
            return (v >> 16, (v >> 8) & 255, v & 255)
        }
        XCTAssertTrue(fills.contains { let c = rgb($0); return c.0 > 180 && c.1 < 70 && c.2 < 70 }, "\(fills)")
        XCTAssertTrue(fills.contains { let c = rgb($0); return c.2 > 160 && c.0 < 70 }, "\(fills)")

        // The red square's outline sits where the square is.
        let redPath = try XCTUnwrap(svg.components(separatedBy: "<path").first { line in
            guard let hex = line.components(separatedBy: "fill=\"#").dropFirst().first?.prefix(6) else { return false }
            return rgb(String(hex)).0 > 180
        })
        let numbers = redPath.components(separatedBy: "d=\"").last!.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        let xs = stride(from: 0, to: numbers.count - 1, by: 2).map { numbers[$0] }
        let ys = stride(from: 1, to: numbers.count, by: 2).map { numbers[$0] }
        XCTAssertEqual(try XCTUnwrap(xs.min()), 50, accuracy: 3)
        XCTAssertEqual(try XCTUnwrap(xs.max()), 150, accuracy: 3)
        XCTAssertEqual(try XCTUnwrap(ys.min()), 50, accuracy: 3)
        XCTAssertEqual(try XCTUnwrap(ys.max()), 150, accuracy: 3)
    }

    func testLineArtAndPlainPictures() async throws {
        let text = try Fixtures.textImage(in: dir, name: "sign.png", text: "Ada")
        let outcomes = try await runTool("image-to-svg", [text], into: out, preset: "Black and white line art")
        let svg = try String(contentsOf: try XCTUnwrap(try saved(outcomes.first).first), encoding: .utf8)
        XCTAssertTrue(svg.contains("fill=\"#000000\""))
        XCTAssertFalse(svg.contains("fill=\"#ffffff\""), "paper is left out")

        let ctx = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        let plain = dir.appendingPathComponent("grey.png")
        try ImageIOSupport.write(ctx.makeImage()!, to: plain, format: .png)
        let skipped = try await runTool("image-to-svg", [plain], into: out)
        XCTAssertTrue(skipped.first?.isSkipped ?? false, "\(String(describing: skipped.first))")
        let broken = try Fixtures.broken(in: dir, name: "broken.png")
        let failed = try await runTool("image-to-svg", [broken], into: out)
        XCTAssertTrue(failed.first?.isFailed ?? false)
    }

    // MARK: Remove Video Background

    /// The first decoded frame: BGRA bytes, row 0 at the top.
    private func firstFrame(_ url: URL) async throws -> (width: Int, height: Int, bytes: [UInt8], rowBytes: Int) {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        let sample = try XCTUnwrap(output.copyNextSampleBuffer())
        let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let bytes = Array(UnsafeBufferPointer(start: base, count: row * h))
        reader.cancelReading()
        return (w, h, bytes, row)
    }

    /// A mask that says "person" on the left half of every frame.
    private let leftHalf: RemoveVideoBackgroundTool.PersonMasker = { _ in
        let w = 64, h = 36
        var bytes = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<(w / 2) { bytes[y * w + x] = 255 } }
        return (bytes, w, h)
    }

    private func renderWithLeftHalf(_ backdrop: RemoveVideoBackgroundTool.Backdrop, ext: String) async throws -> URL {
        let movie = try await AVFixtures.movie(in: dir, name: "person.mov", seconds: 1, width: 320, height: 180, audio: false)
        let source = try await MediaSource.load(movie)
        let video = try source.requireVideo("test")
        let url = out.appendingPathComponent("result.\(ext)")
        do {
            let counts = try await RemoveVideoBackgroundTool.render(source, video: video, to: url, backdrop: backdrop, picture: nil,
                                                                    steadiness: 0.5, masker: leftHalf, progress: { _ in })
            XCTAssertEqual(counts.withPerson, counts.total)
            XCTAssertGreaterThan(counts.total, 20)
        } catch let failure as ToolFailure where backdrop == .transparent
                    && ["can't make see-through", "Encoding failed", "Couldn't start writing"].contains(where: { failure.message.contains($0) }) {
            // HEVC with alpha needs Apple's hardware encoder, which CI's virtual Macs may not have.
            throw XCTSkip("This machine can't encode see-through HEVC: \(failure.message)")
        }
        return url
    }

    func testGreenScreenKeepsThePersonAndReplacesTheRest() async throws {
        let url = try await renderWithLeftHalf(.green, ext: "mp4")
        let frame = try await firstFrame(url)
        XCTAssertEqual(frame.width, 320)
        func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let o = y * frame.rowBytes + x * 4
            return (Int(frame.bytes[o + 2]), Int(frame.bytes[o + 1]), Int(frame.bytes[o]))
        }
        let right = pixel(260, 90)
        XCTAssertTrue(right.g > 140 && right.r < 60 && right.b < 110, "green behind: \(right)")
        // The left (the "person") is the original noisy picture, not green.
        var greenish = 0
        for x in stride(from: 10, to: 140, by: 10) { let p = pixel(x, 90); if p.g > 140 && p.r < 60 && p.b < 110 { greenish += 1 } }
        XCTAssertLessThan(greenish, 3)
    }

    func testTransparentIsHEVCWithAlpha() async throws {
        let url = try await renderWithLeftHalf(.transparent, ext: "mov")
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let formats = try await track.load(.formatDescriptions)
        XCTAssertEqual(formats.first.map { CMFormatDescriptionGetMediaSubType($0) }, kCMVideoCodecType_HEVC)
        let frame = try await firstFrame(url)
        XCTAssertLessThan(Int(frame.bytes[90 * frame.rowBytes + 280 * 4 + 3]), 30, "see-through on the right")
        XCTAssertGreaterThan(Int(frame.bytes[90 * frame.rowBytes + 40 * 4 + 3]), 220, "solid where the person is")
    }

    func testVideoWithoutAPersonIsSkipped() async throws {
        let movie = try await AVFixtures.movie(in: dir, name: "empty.mov", seconds: 1, width: 320, height: 180, audio: false)
        let outcome = try await runTool("remove-video-background", [movie], into: out, preset: "Green screen").first
        if let failure = outcome?.failure, failure.message.contains("isn't available") || failure.message.contains("can't encode") {
            throw XCTSkip("Person segmentation or encoding isn't available here: \(failure.message)")
        }
        XCTAssertTrue(outcome?.skipReason?.contains("No person") ?? false, "\(String(describing: outcome))")
        let picture = try await runTool("remove-video-background", [movie], into: out, preset: "Picture background").first
        XCTAssertTrue(picture?.failure?.message.contains("Choose a picture") ?? false, "\(String(describing: picture))")
    }
}
