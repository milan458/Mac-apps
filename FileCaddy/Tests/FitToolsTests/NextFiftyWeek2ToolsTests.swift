import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import PDFKit
import XCTest

/// Next 50, week 2: Edit PDF, Vocal Remover, BPM & Key Finder, Signature Maker, Colour Picker &
/// Palette, Lorem Ipsum & Placeholders and Timestamp Converter, run through the real job pipeline.
final class NextFiftyWeek2ToolsTests: XCTestCase {
    var dir: URL!
    var outDir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
        outDir = dir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func onlyReport(_ outcomes: [ItemOutcome], file: StaticString = #filePath, line: UInt = #line) throws -> ItemReport {
        XCTAssertEqual(outcomes.count, 1, file: file, line: line)
        let first = try XCTUnwrap(outcomes.first, file: file, line: line)
        return try XCTUnwrap(first.report, "\(first)", file: file, line: line)
    }

    // MARK: Helpers

    /// A 16-bit WAV whose samples come from `sample(channel, index)`.
    private func wav(_ name: String, seconds: Double, rate: Double = 44_100, channels: Int = 1,
                     _ sample: (Int, Int) -> Float) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let frames = AVAudioFrameCount(seconds * rate)
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        buffer.frameLength = frames
        let data = try XCTUnwrap(buffer.floatChannelData)
        for c in 0..<channels {
            for i in 0..<Int(frames) { data[c][i] = sample(c, i) }
        }
        try file.write(from: buffer)
        return url
    }

    private func read(_ url: URL) throws -> (rate: Double, channels: [[Float]]) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, file.length))))
        try file.read(into: buffer)
        let data = try XCTUnwrap(buffer.floatChannelData)
        let channels = (0..<Int(format.channelCount)).map { c in
            Array(UnsafeBufferPointer(start: data[c], count: Int(buffer.frameLength)))
        }
        return (format.sampleRate, channels)
    }

    /// The amplitude of one frequency in `x`.
    private func level(_ x: ArraySlice<Float>, at frequency: Double, rate: Double) -> Double {
        var re = 0.0, im = 0.0
        for (k, v) in x.enumerated() {
            let a = 2 * Double.pi * frequency * Double(k) / rate
            re += Double(v) * cos(a)
            im -= Double(v) * sin(a)
        }
        return 2 * (re * re + im * im).squareRoot() / Double(max(1, x.count))
    }

    private func png(_ name: String, width: Int, height: Int, draw: (CGContext) -> Void) throws -> URL {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(ctx)
        let url = dir.appendingPathComponent(name)
        try ImageIOSupport.write(try XCTUnwrap(ctx.makeImage()), to: url, format: .png)
        return url
    }

    /// RGBA of one pixel, (0, 0) at the top left.
    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> (r: Int, g: Int, b: Int, a: Int) {
        var bytes = [UInt8](repeating: 0, count: 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            return true
        }
        XCTAssertTrue(drawn)
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]), Int(bytes[3]))
    }

    // MARK: Edit PDF

    func testEditPDFAddsRealTextOnTheChosenPageOnly() async throws {
        let pdf = try Fixtures.pdf(in: dir, pages: 2)
        let report = try onlyReport(try await runTool("edit-pdf", [pdf], into: outDir,
                                                      set: ["text=\"Approved by FileCaddy\"", "pages=\"1\"", "y=0.2", "fontSize=20"]))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertTrue(out.lastPathComponent.hasSuffix("-edited.pdf"))
        let doc = try XCTUnwrap(PDFDocument(url: out))
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertTrue(doc.page(at: 0)?.string?.contains("Approved by FileCaddy") == true, doc.page(at: 0)?.string ?? "")
        XCTAssertTrue(doc.page(at: 0)?.string?.contains("Page 1 of 2") == true, "the page's own text is kept")
        XCTAssertFalse(doc.page(at: 1)?.string?.contains("Approved") == true)
        XCTAssertTrue(PDFDocument(url: pdf)?.page(at: 0)?.string?.contains("Approved") == false, "the original is unchanged")
    }

    func testEditPDFWhiteOutCoversThePageAndSaysTextRemains() async throws {
        let pdf = try Fixtures.pdf(in: dir, pages: 1)
        // The fixture's line of text sits 120 pt up from the bottom of a 792 pt page.
        let report = try onlyReport(try await runTool("edit-pdf", [pdf], into: outDir, preset: "White out"))
        XCTAssertTrue(report.notes.contains { $0.contains("Redact PDF") }, "\(report.notes)")
        let covered = try onlyReport(try await runTool("edit-pdf", [pdf], into: outDir,
                                                       set: ["add=\"whiteout\"", "x=0.05", "y=0.8", "width=0.9", "height=0.08"]))
        let doc = try XCTUnwrap(PDFDocument(url: try XCTUnwrap(covered.saved.first)))
        let image = try PDFSupport.image(of: try XCTUnwrap(doc.page(at: 0)), dpi: 72)
        // Where the text was (left end of the line), the page is now plain white.
        let original = try PDFSupport.image(of: try XCTUnwrap(PDFDocument(url: pdf)?.page(at: 0)), dpi: 72)
        var darkBefore = 0, darkAfter = 0
        for x in 72..<300 {
            for y in (792 - 135)..<(792 - 118) {
                if try pixel(original, x, y).r < 128 { darkBefore += 1 }
                if try pixel(image, x, y).r < 128 { darkAfter += 1 }
            }
        }
        XCTAssertGreaterThan(darkBefore, 50, "the fixture has text there")
        XCTAssertEqual(darkAfter, 0)
    }

    func testEditPDFAddsAPictureAndRefusesEmptyText() async throws {
        let pdf = try Fixtures.pdf(in: dir, pages: 1)
        let logo = try png("logo.png", width: 200, height: 100) { ctx in
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        }
        let report = try onlyReport(try await runTool("edit-pdf", [pdf], into: outDir,
                                                      set: ["add=\"image\"", "imagePath=\"\(logo.path)\"", "x=0.5", "y=0.1", "width=0.4"]))
        let image = try PDFSupport.image(of: try XCTUnwrap(PDFDocument(url: try XCTUnwrap(report.saved.first))?.page(at: 0)), dpi: 72)
        // 0.5 → 0.9 of 612 wide, from 0.1 of 792 down, 0.2 of the width tall: centre about (428, 110).
        let p = try pixel(image, 428, 110)
        XCTAssertGreaterThan(p.r, 200)
        XCTAssertLessThan(p.g, 60)

        let empty = try await runTool("edit-pdf", [pdf], into: outDir, set: ["text=\"  \""])
        XCTAssertTrue(empty[0].isFailed, "\(empty[0])")
    }

    // MARK: Vocal Remover

    func testCentreCutRemovesTheCentredVoiceAndKeepsTheBass() async throws {
        let rate = 44_100.0
        let noise = (0..<Int(rate * 3)).map { _ in Float.random(in: -0.15...0.15) }
        let song = try wav("song.wav", seconds: 3, channels: 2) { c, i in
            let t = Double(i) / rate
            let voice = Float(0.3 * sin(2 * Double.pi * 440 * t))
            let bass = Float(0.3 * sin(2 * Double.pi * 55 * t))
            return voice + bass + (c == 0 ? noise[i] : 0)
        }
        let report = try onlyReport(try await runTool("vocal-remover", [song], into: outDir, preset: "Centre cut"))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.lastPathComponent, "song-instrumental.wav")
        let (outRate, channels) = try read(out)
        XCTAssertEqual(channels.count, 2)
        XCTAssertEqual(Double(channels[0].count) / outRate, 3, accuracy: 0.01)
        let middle = channels[0][Int(outRate * 0.5)..<Int(outRate * 2.5)]
        XCTAssertLessThan(level(middle, at: 440, rate: outRate), 0.02, "the voice is gone")
        XCTAssertGreaterThan(level(middle, at: 55, rate: outRate), 0.2, "the bass stays")
        XCTAssertTrue(report.notes.contains { $0.contains("centre") }, "\(report.notes)")
    }

    func testVocalRemoverRefusesMonoForCentreCutAndMakesBothWhereItCan() async throws {
        let mono = try wav("mono.wav", seconds: 2) { _, i in Float(0.3 * sin(Double(i) / 20)) }
        let refused = try await runTool("vocal-remover", [mono], into: outDir, preset: "Centre cut")
        XCTAssertTrue(refused[0].isFailed, "\(refused[0])")
        let fake = try wav("fake-stereo.wav", seconds: 2, channels: 2) { _, i in Float(0.3 * sin(Double(i) / 20)) }
        let fakeOutcome = try await runTool("vocal-remover", [fake], into: outDir, preset: "Centre cut")
        XCTAssertTrue(fakeOutcome[0].isFailed, "\(fakeOutcome[0])")

        // Automatic, both: two files with Apple's voice isolation, or the instrumental and a note without it.
        let rate = 44_100.0
        let stereo = try wav("duet.wav", seconds: 3, channels: 2) { c, i in
            let t = Double(i) / rate
            return Float(0.2 * sin(2 * Double.pi * 220 * t) * (1 + sin(2 * Double.pi * 3 * t))) + (c == 0 ? Float(0.1 * sin(2 * Double.pi * 660 * t)) : 0)
        }
        let report = try onlyReport(try await runTool("vocal-remover", [stereo], into: outDir, preset: "Both"))
        XCTAssertTrue(report.saved.contains { $0.lastPathComponent == "duet-instrumental.wav" }, "\(report.saved)")
        if report.saved.count == 2 {
            let vocals = try XCTUnwrap(report.saved.first { $0.lastPathComponent == "duet-vocals.wav" })
            let (r, ch) = try read(vocals)
            XCTAssertEqual(Double(ch[0].count) / r, 3, accuracy: 0.01)
        } else {
            XCTAssertTrue(report.notes.contains { $0.contains("only the instrumental") }, "\(report.notes)")
        }
        for url in report.saved {
            let (r, ch) = try read(url)
            XCTAssertEqual(Double(ch[0].count) / r, 3, accuracy: 0.01, url.lastPathComponent)
            XCTAssertTrue(ch.allSatisfy { $0.allSatisfy(\.isFinite) })
        }
    }

    // MARK: BPM & Key Finder

    func testBPMAndKeyForTwoFilesInOneSpreadsheet() async throws {
        let rate = 44_100.0
        let tickLength = Int(0.02 * rate)
        let clicks = try wav("drums.wav", seconds: 15) { _, i in
            // 120 BPM: a tick every half second.
            let k = (i - Int(0.1 * rate)) % Int(rate / 2)
            guard i >= Int(0.1 * rate), k < tickLength else { return 0 }
            let t = Double(k) / rate
            return Float(0.8 * sin(2 * Double.pi * 1_500 * t) * exp(-t / 0.004))
        }
        let chord: [[Int]] = [[48, 60, 64, 67], [53, 60, 65, 69], [55, 59, 62, 67], [48, 60, 64, 67]]
        let chords = try wav("chords.wav", seconds: 8) { _, i in
            let t = Double(i) / rate
            let notes = chord[(i / Int(rate)) % chord.count]
            var v = 0.0
            for n in notes {
                let f = 440 * pow(2, Double(n - 69) / 12)
                v += 0.08 * (sin(2 * Double.pi * f * t) + 0.5 * sin(4 * Double.pi * f * t))
            }
            return Float(v)
        }
        let report = try onlyReport(try await runTool("bpm-key-finder", [clicks, chords], into: outDir, preset: "Spreadsheet"))
        let csvURL = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(csvURL.lastPathComponent, "BPM and Key.csv")
        let table = CSV.parse(try XCTUnwrap(CSV.decode(try Data(contentsOf: csvURL))).text)
        XCTAssertEqual(table.header.first, "File")
        XCTAssertEqual(table.rows.count, 2)
        let drums = try XCTUnwrap(table.rows.first { $0[0] == "drums.wav" })
        XCTAssertEqual(try XCTUnwrap(Double(drums[1])), 120, accuracy: 1)
        let song = try XCTUnwrap(table.rows.first { $0[0] == "chords.wav" })
        XCTAssertEqual(song[4], "C major")
        XCTAssertEqual(song[5], "8B")
        XCTAssertTrue(report.text?.contains("Tempo: 120 BPM") == true, report.text ?? "")
    }

    func testBPMTagGoesIntoACopyOfAnM4A() async throws {
        let rate = 44_100.0
        let url = dir.appendingPathComponent("beat.m4a")
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000,
            ])
            let frames = AVAudioFrameCount(rate * 15)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
            buffer.frameLength = frames
            let data = try XCTUnwrap(buffer.floatChannelData)
            let period = Int(rate * 60 / 100)
            for i in 0..<Int(frames) {
                let k = i % period
                let t = Double(k) / rate
                data[0][i] = k < 900 ? Float(0.8 * sin(2 * Double.pi * 1_500 * t) * exp(-t / 0.004)) : 0
            }
            try file.write(from: buffer)
        }
        let original = try Data(contentsOf: url)
        let report = try onlyReport(try await runTool("bpm-key-finder", [url], into: outDir, preset: "Write BPM into tags"))
        let tagged = try XCTUnwrap(report.saved.first { $0.lastPathComponent == "beat-bpm.m4a" }, "\(report.saved)")
        XCTAssertEqual(try MP4File(contentsOf: tagged).tags.bpm, 100)
        XCTAssertEqual(try Data(contentsOf: url), original, "the original isn't touched")
        XCTAssertTrue(report.saved.contains { $0.pathExtension == "txt" })
    }

    // MARK: Signature Maker

    private func signaturePhoto(blank: Bool = false) throws -> URL {
        let url = dir.appendingPathComponent(blank ? "blank.jpg" : "signature.jpg")
        let w = 1_200, h = 800
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        // Paper in uneven light: darker on the left.
        let colours = [CGColor(red: 0.72, green: 0.70, blue: 0.66, alpha: 1), CGColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1)] as CFArray
        let gradient = try XCTUnwrap(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colours, locations: [0, 1]))
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: w, y: 0), options: [])
        if !blank {
            ctx.setStrokeColor(CGColor(red: 0.08, green: 0.1, blue: 0.25, alpha: 1))
            ctx.setLineWidth(7)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 250, y: 380))
            ctx.addCurve(to: CGPoint(x: 600, y: 420), control1: CGPoint(x: 320, y: 560), control2: CGPoint(x: 480, y: 200))
            ctx.addCurve(to: CGPoint(x: 950, y: 400), control1: CGPoint(x: 700, y: 600), control2: CGPoint(x: 850, y: 250))
            ctx.strokePath()
        }
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func testSignatureBecomesATransparentCroppedPNG() async throws {
        let photo = try signaturePhoto()
        let report = try onlyReport(try await runTool("signature-maker", [photo], into: outDir))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.lastPathComponent, "signature-signature.png")
        let image = try ImageIOSupport.load(out).image
        // Cropped to the ink (700 px of stroke plus a little room), not the whole 1200 px photo.
        XCTAssertLessThan(image.width, 800)
        XCTAssertGreaterThan(image.width, 650)
        XCTAssertLessThan(image.height, 500)
        XCTAssertEqual(try pixel(image, 0, 0).a, 0, "the corner is see-through")
        XCTAssertEqual(try pixel(image, image.width - 1, image.height - 1).a, 0)
        var opaque = 0
        for y in stride(from: 0, to: image.height, by: 4) {
            for x in stride(from: 0, to: image.width, by: 4) {
                let p = try pixel(image, x, y)
                if p.a > 200 {
                    opaque += 1
                    XCTAssertLessThan(p.r, 40, "black ink")
                }
            }
        }
        XCTAssertGreaterThan(opaque, 100, "the stroke is there")
        XCTAssertTrue(report.notes.contains { $0.contains("Sign PDF") })
    }

    func testSignatureForAFormUploadFitsSizeAndLimit() async throws {
        let photo = try signaturePhoto()
        let report = try onlyReport(try await runTool("signature-maker", [photo], into: outDir, preset: "Form upload 140×60"))
        let out = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(out.pathExtension, "jpg")
        XCTAssertLessThanOrEqual(ByteSize.of(out), 20_000)
        let image = try ImageIOSupport.load(out).image
        XCTAssertEqual(image.width, 140)
        XCTAssertEqual(image.height, 60)

        let blank = try await runTool("signature-maker", [try signaturePhoto(blank: true)], into: outDir)
        XCTAssertTrue(blank[0].isSkipped, "\(blank[0])")
    }

    // MARK: Colour Picker & Palette

    func testPaletteOfAPictureWithSwatchAndCSS() async throws {
        // 200 px wide, so it is read at full size and no pixels are blended.
        let picture = try png("flag.png", width: 200, height: 100) { ctx in
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 100, y: 0, width: 66, height: 100))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 166, y: 0, width: 34, height: 100))
        }
        let report = try onlyReport(try await runTool("colour-picker", [picture], into: outDir, set: ["colours=3"]))
        XCTAssertEqual(Set(report.saved.map(\.lastPathComponent)), ["flag palette.txt", "flag palette.png"])
        let lines = try XCTUnwrap(report.text).components(separatedBy: "\n")
        XCTAssertEqual(lines, ["#FF0000", "#0000FF", "#FFFFFF"])
        let swatch = try ImageIOSupport.load(try XCTUnwrap(report.saved.first { $0.pathExtension == "png" })).image
        XCTAssertEqual(swatch.width, 600)
        let red = try pixel(swatch, 100, 150)
        XCTAssertEqual(red.r, 255)
        XCTAssertEqual(red.g, 0)

        let css = try onlyReport(try await runTool("colour-picker", [picture], into: outDir, preset: "CSS variables"))
        let cssText = try String(contentsOf: try XCTUnwrap(css.saved.first), encoding: .utf8)
        XCTAssertTrue(cssText.contains("--colour-1: #ff0000;"), cssText)
    }

    func testATypedColourIsConvertedWithoutSavingAFile() async throws {
        let typed = try WebLinks.makeTypedFile(named: "Colour 1E90FF", ext: ColourPickerTool.typedExtension, contents: "#1E90FF")
        defer { try? FileManager.default.removeItem(at: typed.deletingLastPathComponent()) }
        let report = try onlyReport(try await runTool("colour-picker", [typed], into: outDir))
        XCTAssertTrue(report.saved.isEmpty)
        XCTAssertTrue(report.text?.contains("RGB: rgb(30, 144, 255)") == true, report.text ?? "")
        XCTAssertTrue(report.text?.contains("HSL: hsl(210, 100%, 56%)") == true)

        let bad = try WebLinks.makeTypedFile(named: "Colour bad", ext: ColourPickerTool.typedExtension, contents: "not a colour")
        defer { try? FileManager.default.removeItem(at: bad.deletingLastPathComponent()) }
        let badOutcome = try await runTool("colour-picker", [bad], into: outDir)
        XCTAssertTrue(badOutcome[0].isFailed, "\(badOutcome[0])")
    }

    // MARK: Lorem Ipsum & Placeholders

    func testPlaceholderTextAndImagesFromARequest() async throws {
        let request = try WebLinks.makeTypedFile(named: "Placeholders", ext: PlaceholderMakerTool.typedExtension, contents: "300x250, 64")
        defer { try? FileManager.default.removeItem(at: request.deletingLastPathComponent()) }
        let report = try onlyReport(try await runTool("placeholder-maker", [request], into: outDir))
        let names = Set(report.saved.map(\.lastPathComponent))
        XCTAssertEqual(names, ["Lorem Ipsum.txt", "Placeholder 300x250.png", "Placeholder 64x64.png"])
        let text = try String(contentsOf: try XCTUnwrap(report.saved.first { $0.pathExtension == "txt" }), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("Lorem ipsum dolor sit amet"))
        XCTAssertEqual(text.components(separatedBy: "\n\n").count, 5)
        let image = try ImageIOSupport.load(try XCTUnwrap(report.saved.first { $0.lastPathComponent == "Placeholder 300x250.png" })).image
        XCTAssertEqual(image.width, 300)
        XCTAssertEqual(image.height, 250)
        let corner = try pixel(image, 2, 2)
        XCTAssertEqual(Double(corner.r), 204, accuracy: 2)
        XCTAssertEqual(report.text?.hasPrefix("Lorem ipsum") == true, true)
    }

    func testPlaceholderWordDocument() async throws {
        let request = try WebLinks.makeTypedFile(named: "Placeholders", ext: PlaceholderMakerTool.typedExtension, contents: "")
        defer { try? FileManager.default.removeItem(at: request.deletingLastPathComponent()) }
        let report = try onlyReport(try await runTool("placeholder-maker", [request], into: outDir, preset: "Word document"))
        let docx = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(docx.lastPathComponent, "Lorem Ipsum.docx")
        let read = try NSAttributedString(url: docx, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
                                          documentAttributes: nil)
        XCTAssertTrue(read.string.hasPrefix("Lorem ipsum dolor sit amet"), read.string)

        let nothing = try await runTool("placeholder-maker", [request], into: outDir, set: ["text=\"none\""])
        XCTAssertTrue(nothing[0].isSkipped, "\(nothing[0])")
    }

    // MARK: Timestamp Converter

    func testTimestampsTypedAndInACSV() async throws {
        let typed = try WebLinks.makeTypedFile(named: "Timestamp 1767225600", ext: TimestampConverterTool.typedExtension,
                                               contents: "1767225600\n2026-12-04T14:30:00Z")
        defer { try? FileManager.default.removeItem(at: typed.deletingLastPathComponent()) }
        let report = try onlyReport(try await runTool("timestamp-converter", [typed], into: outDir, preset: "UTC"))
        let text = try XCTUnwrap(report.text)
        XCTAssertTrue(text.contains("2026-01-01T00:00:00Z"), text)
        XCTAssertTrue(text.contains("Unix seconds:       1796394600"), text)
        XCTAssertEqual(report.saved.first?.lastPathComponent, "Timestamp 1767225600 converted.txt")

        let csv = dir.appendingPathComponent("orders.csv")
        try Data("order,placed\nA1,1767225600\nA2,1767312000\n".utf8).write(to: csv)
        let converted = try onlyReport(try await runTool("timestamp-converter", [csv], into: outDir, preset: "UTC"))
        let out = try XCTUnwrap(converted.saved.first)
        XCTAssertEqual(out.lastPathComponent, "orders-converted.csv")
        let table = CSV.parse(try String(contentsOf: out, encoding: .utf8))
        XCTAssertEqual(table.header, ["order", "placed", "placed (ISO 8601)"])
        XCTAssertEqual(table.rows[1], ["A2", "1767312000", "2026-01-02T00:00:00Z"])

        let words = dir.appendingPathComponent("notes.txt")
        try Data("hello there\n".utf8).write(to: words)
        let wordsOutcome = try await runTool("timestamp-converter", [words], into: outDir)
        XCTAssertTrue(wordsOutcome[0].isFailed, "\(wordsOutcome[0])")
    }
}
