import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import Speech
import XCTest

/// Next 50, week 5: Reverse Video & Audio, Bass Boost & EQ, URL Encode & Decode, Regex Tester,
/// Change Pitch, Audiogram and Photos to Video, run through the real job pipeline on files made here.
final class Next50Week5Tests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    /// Resumes a continuation once, whichever of the run or the timer comes first.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    private struct Stalled: Error, CustomStringConvertible {
        let description: String
    }

    /// `runTool` with a time limit, so a stalled encoder (CI VMs) can't hang the whole suite. Video
    /// tools that stall are skipped, as the other video tests do; anything else that stalls fails.
    private func runTool(_ id: String, _ inputs: [URL], into dir: URL, set assignments: [String] = [], preset: String? = nil,
                         seconds: Double = 120) async throws -> [ItemOutcome] {
        let started = Date()
        FileHandle.standardError.write(Data("week5: \(id) \(inputs.map(\.lastPathComponent)) started\n".utf8))
        let once = Once()
        let video = id != "reverse-media" ? ["audiogram", "photos-to-video"].contains(id)
            : inputs.contains { FileKind.of($0) == .video }
        let result: [ItemOutcome] = try await withCheckedThrowingContinuation { continuation in
            let work = Task {
                do {
                    let r = try await FitToolsTests.runTool(id, inputs, into: dir, set: assignments, preset: preset)
                    if once.claim() { continuation.resume(returning: r) }
                } catch {
                    if once.claim() { continuation.resume(throwing: error) }
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if once.claim() {
                    work.cancel()
                    let what = "\(id) on \(inputs.map(\.lastPathComponent)) didn't finish in \(Int(seconds)) s"
                    FileHandle.standardError.write(Data("week5: \(what)\n".utf8))
                    if video {
                        continuation.resume(throwing: XCTSkip("Video encoding stalled on this machine: \(what)"))
                    } else {
                        continuation.resume(throwing: Stalled(description: what))
                    }
                }
            }
        }
        FileHandle.standardError.write(Data("week5: \(id) finished in \(String(format: "%.1f", Date().timeIntervalSince(started))) s\n".utf8))
        return result
    }

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private func onlyReport(_ outcomes: [ItemOutcome], file: StaticString = #filePath, line: UInt = #line) throws -> ItemReport {
        XCTAssertEqual(outcomes.count, 1, file: file, line: line)
        let first = try XCTUnwrap(outcomes.first, file: file, line: line)
        return try XCTUnwrap(first.report, "\(first)", file: file, line: line)
    }

    /// The report of a video run, or a skip when this machine can't encode video (CI VMs).
    private func encoded(_ outcomes: [ItemOutcome], file: StaticString = #filePath, line: UInt = #line) throws -> ItemReport {
        if let failure = outcomes.first?.failure,
           failure.message.contains("Encoding failed") || failure.message.contains("encoder") || failure.message.contains("Couldn't start writing")
            || failure.message.contains("can't encode") {
            throw XCTSkip("Video encoding isn't available on this machine: \(failure.message)")
        }
        return try onlyReport(outcomes, file: file, line: line)
    }

    /// A 16-bit WAV whose samples come from `sample(channel, index)`.
    private func wav(_ name: String, seconds: Double, rate: Double = 44_100, channels: Int = 1,
                     _ sample: (Int, Int) -> Float) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let frames = AVAudioFrameCount(seconds * rate)
        do {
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
        }
        return url
    }

    private func samples(_ url: URL) throws -> (rate: Double, channels: [[Float]]) {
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

    private func tone(_ f: Double, _ amplitude: Double, rate: Double = 44_100) -> (Int) -> Float {
        let step: Double = 2 * Double.pi * f / rate
        return { i in Float(sin(step * Double(i)) * amplitude) }
    }

    /// Power of one frequency in a stretch of samples (Goertzel).
    private func power(_ x: [Float], at f: Double, from a: Double, to b: Double, rate: Double) -> Double {
        let s = Int(a * rate), e = min(x.count, Int(b * rate))
        let k = 2 * cos(2 * .pi * f / rate)
        var s1 = 0.0, s2 = 0.0
        for i in s..<e {
            let v = Double(x[i]) + k * s1 - s2
            s2 = s1
            s1 = v
        }
        let n = Double(e - s)
        return (s1 * s1 + s2 * s2 - k * s1 * s2) / (n * n)
    }

    private func rms(_ x: [Float], from a: Double, to b: Double, rate: Double) -> Double {
        let s = Int(a * rate), e = min(x.count, Int(b * rate))
        guard e > s else { return 0 }
        var sum = 0.0
        for i in s..<e { sum += Double(x[i]) * Double(x[i]) }
        return (sum / Double(e - s)).squareRoot()
    }

    /// The pitch of a steady tone, from how often it crosses zero in the middle of the file.
    private func frequency(_ x: [Float], rate: Double) -> Double {
        let from = x.count / 3, to = min(x.count, from + Int(rate / 2))
        var crossings = 0
        for i in (from + 1)..<to where (x[i - 1] < 0) != (x[i] < 0) { crossings += 1 }
        return Double(crossings) / 2 / (Double(to - from) / rate)
    }

    private func track(_ url: URL, _ type: AVMediaType) async throws -> AVAssetTrack {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: type)
        return try XCTUnwrap(tracks.first, "no \(type.rawValue) track in \(url.lastPathComponent)")
    }

    private func has(_ url: URL, _ type: AVMediaType) async throws -> Bool {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: type)
        return !tracks.isEmpty
    }

    private func videoSize(_ url: URL) async throws -> CGSize {
        try await track(url, .video).load(.naturalSize)
    }

    /// The frame at `time`, drawn upright into a `width`×`height` RGBA bitmap (top row first).
    private func frame(_ url: URL, at time: Double, width: Int = 64, height: Int = 64) async throws -> [UInt8] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = ctx.data else {
            throw XCTSkip("Couldn't make a bitmap to look at the frame.")
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// Average red, green and blue over a box of a frame from `frame(_:at:)` (x, y in 0…1 from the top left).
    private func average(_ px: [UInt8], x: ClosedRange<Double>, y: ClosedRange<Double>, width: Int = 64, height: Int = 64) -> [Double] {
        var sum = [0.0, 0.0, 0.0]
        var n = 0.0
        for row in Int(y.lowerBound * Double(height))..<Int(y.upperBound * Double(height)) {
            for col in Int(x.lowerBound * Double(width))..<Int(x.upperBound * Double(width)) {
                let o = (row * width + col) * 4
                for c in 0..<3 { sum[c] += Double(px[o + c]) }
                n += 1
            }
        }
        return sum.map { $0 / max(1, n) }
    }

    /// A silent movie whose frames get brighter frame by frame (grey 0 to 250), so order can be checked.
    private func rampMovie(_ name: String = "ramp.mp4", seconds: Double = 2, fps: Int32 = 30, width: Int = 320, height: Int = 180) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_000_000, AVVideoMaxKeyFrameIntervalKey: 15],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw XCTSkip("Video encoding isn't available here: \(String(describing: writer.error))") }
        writer.startSession(atSourceTime: .zero)
        let total = Int(seconds * Double(fps))
        let deadline = Date().addingTimeInterval(45)
        for k in 0..<total {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed || Date() > deadline { throw XCTSkip("Video encoding isn't available here.") }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            var buffer: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
            if buffer == nil {
                CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                    [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
            }
            let pb = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(pb, [])
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pb))
            let grey = UInt8(min(250, k * 250 / max(1, total - 1)))
            for y in 0..<height {
                let row = (base + y * CVPixelBufferGetBytesPerRow(pb)).assumingMemoryBound(to: UInt8.self)
                for x in 0..<(width * 4) { row[x] = x % 4 == 3 ? 255 : grey }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            XCTAssertTrue(adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw XCTSkip("Video encoding isn't available here: \(String(describing: writer.error))") }
        return url
    }

    /// A JPEG or PNG made of flat colours: `left` on the left half, `right` on the right (as stored).
    private func picture(_ name: String, width: Int = 400, height: Int = 300, left: (UInt8, UInt8, UInt8), right: (UInt8, UInt8, UInt8)? = nil,
                         orientation: Int = 1) throws -> URL {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        func color(_ c: (UInt8, UInt8, UInt8)) -> CGColor {
            CGColor(colorSpace: space, components: [CGFloat(c.0) / 255, CGFloat(c.1) / 255, CGFloat(c.2) / 255, 1])!
        }
        ctx.setFillColor(color(left))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let right {
            ctx.setFillColor(color(right))
            ctx.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
        let url = dir.appendingPathComponent(name)
        let type = url.pathExtension == "png" ? "public.png" : "public.jpeg"
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    // MARK: URL Encode & Decode

    func testURLDecodeAndEncodeTextFiles() async throws {
        let links = try write("https://example.com/a%20page?q=red+shoes&x=caf%C3%A9\nplain line\n", "links.txt")
        let decoded = try onlyReport(try await runTool("url-encode", [links], into: dir))
        XCTAssertEqual(decoded.saved.map(\.lastPathComponent), ["links-decoded.txt"])
        XCTAssertEqual(try read(decoded.saved[0]), "https://example.com/a page?q=red+shoes&x=café\nplain line\n")
        XCTAssertEqual(decoded.text, "https://example.com/a page?q=red+shoes&x=café\nplain line\n")

        let value = try write("Tom & Jerry / 50%", "value.txt")
        let encoded = try onlyReport(try await runTool("url-encode", [value], into: dir, preset: "Encode a value"))
        XCTAssertEqual(encoded.text, "Tom%20%26%20Jerry%20%2F%2050%25")
        XCTAssertEqual(URLCoding.decode(try read(encoded.saved[0]).trimmingCharacters(in: .newlines)).text, "Tom & Jerry / 50%")

        let params = try onlyReport(try await runTool("url-encode", [links], into: dir, preset: "List the parameters"))
        XCTAssertTrue(params.text?.contains("  q = red shoes") == true, params.text ?? "")
        XCTAssertTrue(params.text?.contains("  x = café") == true, params.text ?? "")

        let html = try write("<b>Fish & Chips</b>", "page.txt")
        let entities = try onlyReport(try await runTool("url-encode", [html], into: dir, preset: "Text to HTML entities"))
        XCTAssertEqual(entities.text, "&lt;b&gt;Fish &amp; Chips&lt;/b&gt;")
        let back = try onlyReport(try await runTool("url-encode", [entities.saved[0]], into: dir, preset: "HTML entities to text"))
        XCTAssertEqual(back.text, "<b>Fish & Chips</b>\n", "the saved file's line break comes back too")
    }

    func testURLDecodeSkipsWhenThereIsNothingToDo() async throws {
        let plain = try write("nothing encoded here", "plain.txt")
        let outcomes = try await runTool("url-encode", [plain], into: dir)
        XCTAssertTrue(outcomes.first?.skipReason?.contains("no %-codes") == true, "\(outcomes)")
        let binary = dir.appendingPathComponent("blob.bin")
        try Data([0x00, 0x01, 0x02, 0xFF, 0x00]).write(to: binary)
        let skipped = try await runTool("url-encode", [binary], into: dir)
        XCTAssertTrue(skipped.first?.skipReason?.contains("isn't a text file") == true, "\(skipped)")
    }

    func testURLToolReadsLinkFiles() async throws {
        let link = dir.appendingPathComponent("Shop.webloc")
        let plist = try PropertyListSerialization.data(fromPropertyList: ["URL": "https://shop.example/find?colour=dark%20blue&size=10"],
                                                       format: .xml, options: 0)
        try plist.write(to: link)
        let report = try onlyReport(try await runTool("url-encode", [link], into: dir, preset: "List the parameters"))
        XCTAssertEqual(report.text, "Address: https://shop.example/find\nParameters (2):\n  colour = dark blue\n  size = 10")
    }

    // MARK: Regex Tester

    func testRegexTesterReportsMatchesAndReplaces() async throws {
        let sample = try write("Order 12 shipped 2026-12-05\nOrder 7 due 2027-01-10\n", "orders.txt")
        let outcomes = try await runTool("regex-tester", [sample], into: dir,
                                         set: [#"pattern="Order (\\d+)""#, "replace=true", "replacement=\"#$1\""])
        let report = try onlyReport(outcomes)
        XCTAssertEqual(report.saved.map(\.lastPathComponent).sorted(), ["orders-matches.txt", "orders-replaced.txt"])
        let text = try read(try XCTUnwrap(report.saved.first { $0.lastPathComponent == "orders-matches.txt" }))
        XCTAssertTrue(text.contains("2 matches."), text)
        XCTAssertTrue(text.contains("Match 2 · line 2, column 1"), text)
        XCTAssertTrue(text.contains("Group 1: “7” at line 2, column 7"), text)
        XCTAssertEqual(report.text, text)
        let replaced = try read(try XCTUnwrap(report.saved.first { $0.lastPathComponent == "orders-replaced.txt" }))
        XCTAssertEqual(replaced, "#12 shipped 2026-12-05\n#7 due 2027-01-10\n")
        XCTAssertTrue(report.notes.first?.hasPrefix("2 matches") == true, "\(report.notes)")
    }

    func testRegexTesterPresetsAndProblems() async throws {
        let sample = try write("Write to ada@example.com or BOB@Example.org, see https://example.com/x.", "mail.txt")
        let emails = try onlyReport(try await runTool("regex-tester", [sample], into: dir, preset: "Find email addresses"))
        XCTAssertTrue(emails.text?.contains("“ada@example.com”") == true)
        XCTAssertTrue(emails.text?.contains("“BOB@Example.org”") == true)
        let links = try onlyReport(try await runTool("regex-tester", [sample], into: dir, preset: "Find links"))
        XCTAssertTrue(links.text?.contains("“https://example.com/x.”") == true, links.text ?? "")

        let bad = try await runTool("regex-tester", [sample], into: dir, set: [#"pattern="(abc""#])
        let failure = try XCTUnwrap(bad.first?.failure, "\(bad)")
        XCTAssertTrue(failure.message.contains("character 1"), failure.message)
        let empty = try await runTool("regex-tester", [sample], into: dir)
        XCTAssertEqual(empty.first?.failure?.message, "Type a pattern to test.")

        let none = try onlyReport(try await runTool("regex-tester", [sample], into: dir, set: [#"pattern="zzz""#]))
        XCTAssertEqual(none.notes.first, "No matches.")
    }

    // MARK: Bass Boost & EQ

    func testBassBoostLiftsTheBassAndNeverClips() async throws {
        let rate = 44_100.0
        let bass = tone(60, 0.25), treble = tone(5_000, 0.25)
        let input = try wav("mix.wav", seconds: 2) { _, i in bass(i) + treble(i) }
        let report = try onlyReport(try await runTool("audio-eq", [input], into: dir))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["mix-eq.wav"])
        let before = try samples(input).channels[0], after = try samples(report.saved[0]).channels[0]
        XCTAssertEqual(after.count, before.count, "same length")
        let lowGain = 10 * log10(power(after, at: 60, from: 0.5, to: 1.5, rate: rate) / power(before, at: 60, from: 0.5, to: 1.5, rate: rate))
        let highGain = 10 * log10(power(after, at: 5_000, from: 0.5, to: 1.5, rate: rate) / power(before, at: 5_000, from: 0.5, to: 1.5, rate: rate))
        XCTAssertGreaterThan(lowGain - highGain, 4, "bass up against treble (\(lowGain) vs \(highGain) dB)")
        XCTAssertLessThanOrEqual(after.map { abs($0) }.max() ?? 2, 0.95, "kept under −1 dBFS")
        XCTAssertTrue(report.notes.first?.hasPrefix("Bass boost") == true, "\(report.notes)")
    }

    func testEQTurnsDownALoudFileAndKeepsTheRestAlone() async throws {
        let loud = tone(60, 0.9)
        let input = try wav("loud.wav", seconds: 1.5) { _, i in loud(i) }
        let report = try onlyReport(try await runTool("audio-eq", [input], into: dir, preset: "Heavy bass"))
        let after = try samples(report.saved[0]).channels[0]
        XCTAssertLessThanOrEqual(after.map { abs($0) }.max() ?? 2, 0.95)
        XCTAssertTrue(report.notes.contains { $0.hasPrefix("Turned down by") }, "\(report.notes)")

        let flat = try await runTool("audio-eq", [input], into: dir, set: [#"curve="custom""#])
        XCTAssertNotNil(flat.first?.skipReason, "a flat custom curve changes nothing")
        let treble = try onlyReport(try await runTool("audio-eq", [input], into: dir, set: [#"curve="custom""#, "treble=6"]))
        XCTAssertTrue(treble.notes.first?.contains("above 6 kHz") == true, "\(treble.notes)")
    }

    func testEQOnAVideoKeepsThePicture() async throws {
        let movie = try await AVFixtures.movie(in: dir, name: "talk.mov", seconds: 2, width: 320, height: 180, audio: true)
        let report = try onlyReport(try await runTool("audio-eq", [movie], into: dir, preset: "Voice clarity"))
        XCTAssertEqual(report.saved.first?.pathExtension, "mov")
        let video = try await track(report.saved[0], .video)
        let hasSound = try await has(report.saved[0], .audio)
        XCTAssertTrue(hasSound)
        let range = try await video.load(.timeRange)
        XCTAssertEqual(range.duration.seconds, 2, accuracy: 0.1)
    }

    // MARK: Change Pitch

    func testChangePitchMovesTheToneAndKeepsTheLength() async throws {
        let rate = 44_100.0
        let a = tone(440, 0.5)
        let input = try wav("a440.wav", seconds: 3) { _, i in a(i) }
        let up = try onlyReport(try await runTool("change-pitch", [input], into: dir, preset: "Up an octave"))
        XCTAssertEqual(up.saved.map(\.lastPathComponent), ["a440-up-12.wav"])
        let higher = try samples(up.saved[0]).channels[0]
        XCTAssertEqual(higher.count, Int(3 * rate), "the length doesn't change")
        XCTAssertEqual(frequency(higher, rate: rate), 880, accuracy: 880 * 0.03)
        XCTAssertGreaterThan(rms(higher, from: 1, to: 2, rate: rate), 0.2, "still loud in the middle")

        let down = try onlyReport(try await runTool("change-pitch", [input], into: dir, set: ["semitones=-12"]))
        XCTAssertEqual(frequency(try samples(down.saved[0]).channels[0], rate: rate), 220, accuracy: 220 * 0.03)
        XCTAssertTrue(down.notes.first?.contains("down an octave") == true, "\(down.notes)")

        let fifth = try onlyReport(try await runTool("change-pitch", [input], into: dir, set: ["semitones=7"]))
        XCTAssertEqual(frequency(try samples(fifth.saved[0]).channels[0], rate: rate), 440 * PitchShift.ratio(cents: 700), accuracy: 15)

        let none = try await runTool("change-pitch", [input], into: dir, set: ["semitones=0"])
        XCTAssertNotNil(none.first?.skipReason)
    }

    // MARK: Reverse

    func testReverseAudioPlaysBackwards() async throws {
        let rate = 44_100.0
        // Loud for the first second, then quiet: reversed, it's quiet first.
        let t = tone(330, 0.6)
        let input = try wav("rise.wav", seconds: 2, channels: 2) { c, i in
            Double(i) < rate ? t(i) * (c == 0 ? 1 : 0.5) : t(i) * 0.05
        }
        let report = try onlyReport(try await runTool("reverse-media", [input], into: dir))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["rise-reversed.wav"])
        let before = try samples(input).channels, after = try samples(report.saved[0]).channels
        XCTAssertEqual(after.count, 2)
        XCTAssertEqual(after[0].count, before[0].count)
        let n = before[0].count
        for i in [0, 1_000, 44_099, 44_100, 70_000, n - 1] {
            XCTAssertEqual(after[0][i], before[0][n - 1 - i], accuracy: 0.0002, "left sample \(i)")
            XCTAssertEqual(after[1][i], before[1][n - 1 - i], accuracy: 0.0002, "right sample \(i)")
        }
        XCTAssertLessThan(rms(after[0], from: 0, to: 0.9, rate: rate), 0.1)
        XCTAssertGreaterThan(rms(after[0], from: 1.1, to: 2, rate: rate), 0.3)

        let boomerang = try onlyReport(try await runTool("reverse-media", [input], into: dir, preset: "Boomerang"))
        let both = try samples(boomerang.saved[0]).channels[0]
        XCTAssertEqual(both.count, 2 * n)
        XCTAssertEqual(both[10], before[0][10], accuracy: 0.0002, "forwards first")
        XCTAssertEqual(both[2 * n - 1 - 10], before[0][10], accuracy: 0.0002, "then backwards")

        let silent = try await runTool("reverse-media", [input], into: dir, preset: "Reverse without sound")
        XCTAssertNotNil(silent.first?.failure, "a sound file without its sound is nothing")
    }

    func testReverseVideoPutsTheLastFrameFirst() async throws {
        let input = try await rampMovie()
        let report = try encoded(try await runTool("reverse-media", [input], into: dir))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["ramp-reversed.mp4"])
        let out = report.saved[0]
        let video = try await track(out, .video)
        let range = try await video.load(.timeRange)
        XCTAssertEqual(range.duration.seconds, 2, accuracy: 0.1)
        XCTAssertTrue(report.notes.first?.contains("60 frames") == true, "\(report.notes)")
        let start = average(try await frame(out, at: 0.1), x: 0.2...0.8, y: 0.2...0.8)[0]
        let end = average(try await frame(out, at: 1.9), x: 0.2...0.8, y: 0.2...0.8)[0]
        XCTAssertGreaterThan(start, 200, "starts bright, where the original ended")
        XCTAssertLessThan(end, 50, "ends dark, where the original started")

        let boomerang = try encoded(try await runTool("reverse-media", [input], into: dir, preset: "Boomerang"))
        let looped = boomerang.saved[0]
        let loopedRange = try await track(looped, .video).load(.timeRange)
        XCTAssertEqual(loopedRange.duration.seconds, 4, accuracy: 0.15)
        let a = average(try await frame(looped, at: 0.1), x: 0.2...0.8, y: 0.2...0.8)[0]
        let b = average(try await frame(looped, at: 2.0), x: 0.2...0.8, y: 0.2...0.8)[0]
        let c = average(try await frame(looped, at: 3.9), x: 0.2...0.8, y: 0.2...0.8)[0]
        XCTAssertLessThan(a, 50)
        XCTAssertGreaterThan(b, 200, "bright at the turn")
        XCTAssertLessThan(c, 50, "back where it began")
    }

    func testReverseVideoAcrossManyChunksKeepsEveryFrameInOrder() async throws {
        // About ten frames a chunk, so a 2-second clip crosses several chunk boundaries (and keyframes).
        let input = try await rampMovie("chunks.mp4")
        let saved = VideoReverser.chunkBudgetBytes
        VideoReverser.chunkBudgetBytes = 320 * 180 * 3 / 2 * 10
        defer { VideoReverser.chunkBudgetBytes = saved }
        let report = try encoded(try await runTool("reverse-media", [input], into: dir))
        XCTAssertTrue(report.notes.first?.contains("60 frames") == true, "every frame once: \(report.notes)")
        let out = report.saved[0]
        let range = try await track(out, .video).load(.timeRange)
        XCTAssertEqual(range.duration.seconds, 2, accuracy: 0.1)
        // Brightness falls steadily: the original's ramp, backwards.
        var previous = 999.0
        for t in stride(from: 0.05, to: 2.0, by: 0.2) {
            let v = average(try await frame(out, at: t), x: 0.2...0.8, y: 0.2...0.8)[0]
            XCTAssertLessThan(v, previous + 4, "darker at \(t) s than before (\(v) after \(previous))")
            previous = v
        }
        XCTAssertLessThan(previous, 40)
    }

    func testReverseVideoKeepsTheSoundWhenAsked() async throws {
        let movie = try await AVFixtures.movie(in: dir, name: "clip.mov", seconds: 2, width: 320, height: 180, audio: true)
        let report = try encoded(try await runTool("reverse-media", [movie], into: dir))
        XCTAssertEqual(report.saved.first?.pathExtension, "mov")
        let withSound = try await has(report.saved[0], .audio)
        XCTAssertTrue(withSound)
        let silent = try encoded(try await runTool("reverse-media", [movie], into: dir, preset: "Reverse without sound"))
        let stillHasSound = try await has(silent.saved[0], .audio)
        XCTAssertFalse(stillHasSound)
    }

    // MARK: Audiogram

    func testAudiogramMakesAVideoWithMovingBars() async throws {
        let rate = 44_100.0
        let t = tone(200, 0.7)
        // Loud for one second, then silent for one.
        let input = try wav("episode.wav", seconds: 2) { _, i in Double(i) < rate ? t(i) : 0 }
        let report = try encoded(try await runTool("audiogram", [input], into: dir, set: [#"shape="square""#, "captions=false"]))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["episode-audiogram.mp4"])
        let out = report.saved[0]
        let size = try await videoSize(out)
        XCTAssertEqual(size.width, 1_080)
        XCTAssertEqual(size.height, 1_080)
        let hasSound = try await has(out, .audio)
        XCTAssertTrue(hasSound)
        let seconds = try await AVFixtures.duration(out)
        XCTAssertEqual(seconds, 2, accuracy: 0.1)
        // The bars are tall while it's loud and short when it's quiet: the wave's band is brighter.
        func brightness(_ px: [UInt8]) -> Double { average(px, x: 0.1...0.9, y: 0.4...0.66).reduce(0, +) / 3 }
        let loud = brightness(try await frame(out, at: 0.5))
        let quiet = brightness(try await frame(out, at: 1.9))
        XCTAssertGreaterThan(loud, quiet + 15, "loud \(loud), quiet \(quiet)")
    }

    func testAudiogramShapes() async throws {
        let t = tone(300, 0.5)
        let input = try wav("clip.wav", seconds: 1) { _, i in t(i) }
        let story = try encoded(try await runTool("audiogram", [input], into: dir, set: [#"title="My Show, episode 12""#, "captions=false"]))
        let size = try await videoSize(story.saved[0])
        XCTAssertEqual(size, CGSize(width: 1_080, height: 1_920))
        XCTAssertTrue(story.notes.first?.hasPrefix("9:16") == true, "\(story.notes)")
        let wide = try encoded(try await runTool("audiogram", [input], into: dir, set: [#"shape="wide""#, #"style="wave""#, "captions=false"]))
        let wideSize = try await videoSize(wide.saved[0])
        XCTAssertEqual(wideSize, CGSize(width: 1_920, height: 1_080))
        XCTAssertFalse(wide.notes.contains { $0.hasPrefix("No captions") }, "captions were off, so nothing to explain")
    }

    /// Without speech recognition (test runners, the CLI, a missing model) the video is still made, with a note.
    func testAudiogramWithoutSpeechRecognitionStillMakesTheVideo() async throws {
        // A runner that declares speech use but isn't authorised would show a permission prompt
        // nobody can answer on CI; don't wait on it (as Transcribe's test does).
        if Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil
            && SFSpeechRecognizer.authorizationStatus() != .authorized {
            throw XCTSkip("Speech recognition would ask for permission here (status \(SFSpeechRecognizer.authorizationStatus().rawValue)).")
        }
        let t = tone(300, 0.5)
        let input = try wav("talk.wav", seconds: 1) { _, i in t(i) }
        let report = try encoded(try await runTool("audiogram", [input], into: dir, preset: "1:1 Square"))
        XCTAssertEqual(report.saved.count, 1)
        XCTAssertTrue(report.notes.contains { $0.hasPrefix("No captions") }, "\(report.notes)")
    }

    // MARK: Photos to Video

    func testPhotosToVideoShowsEachPhotoInOrder() async throws {
        let red = try picture("1 red.jpg", left: (230, 20, 20))
        let green = try picture("2 green.jpg", left: (20, 200, 20))
        let blue = try picture("3 blue.png", left: (20, 20, 230))
        let report = try encoded(try await runTool("photos-to-video", [red, green, blue], into: dir,
                                                   set: ["secondsPerPhoto=1", "crossfade=false", "zoom=false"]))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["1 red-slideshow.mp4"])
        let out = report.saved[0]
        let size = try await videoSize(out)
        XCTAssertEqual(size, CGSize(width: 1_920, height: 1_080))
        let seconds = try await AVFixtures.duration(out)
        XCTAssertEqual(seconds, 3, accuracy: 0.1)
        let hasSound = try await has(out, .audio)
        XCTAssertFalse(hasSound)
        let first = average(try await frame(out, at: 0.5), x: 0.3...0.7, y: 0.3...0.7)
        let second = average(try await frame(out, at: 1.5), x: 0.3...0.7, y: 0.3...0.7)
        let third = average(try await frame(out, at: 2.5), x: 0.3...0.7, y: 0.3...0.7)
        XCTAssertGreaterThan(first[0], 150); XCTAssertLessThan(first[1], 80)
        XCTAssertGreaterThan(second[1], 130); XCTAssertLessThan(second[0], 80)
        XCTAssertGreaterThan(third[2], 150); XCTAssertLessThan(third[0], 80)
    }

    func testPhotosToVideoFadesAndAddsMusic() async throws {
        let red = try picture("a.jpg", left: (230, 20, 20))
        let blue = try picture("b.jpg", left: (20, 20, 230))
        let t = tone(440, 0.3)
        let song = try wav("song.wav", seconds: 1.5) { _, i in t(i) }
        let report = try encoded(try await runTool("photos-to-video", [red, blue, song], into: dir,
                                                   set: ["secondsPerPhoto=2", #"shape="square""#, #"outputName="Holiday""#]))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["Holiday.mp4"])
        let out = report.saved[0]
        let size = try await videoSize(out)
        XCTAssertEqual(size, CGSize(width: 1_080, height: 1_080))
        let audio = try await track(out, .audio)
        let musicRange = try await audio.load(.timeRange)
        XCTAssertEqual(musicRange.duration.seconds, 4, accuracy: 0.15, "repeated to fill the slideshow")
        // Halfway through the fade at 2 s, both photos show.
        let middle = average(try await frame(out, at: 2.0), x: 0.4...0.6, y: 0.4...0.6)
        XCTAssertGreaterThan(middle[0], 60)
        XCTAssertGreaterThan(middle[2], 60)
        XCTAssertTrue(report.notes.contains { $0.contains("the slideshow") }, "\(report.notes)")
    }

    func testPhotosToVideoKeepsPhotosUpright() async throws {
        // Stored landscape, red on the left and blue on the right, tagged "rotate 90° clockwise to show":
        // upright it's portrait with red at the top.
        let sideways = try picture("phone.jpg", width: 400, height: 200, left: (230, 20, 20), right: (20, 20, 230), orientation: 6)
        let report = try encoded(try await runTool("photos-to-video", [sideways], into: dir,
                                                   set: [#"shape="square""#, #"framing="fit""#, "zoom=false", "secondsPerPhoto=1"]))
        let px = try await frame(report.saved[0], at: 0.5)
        let top = average(px, x: 0.45...0.55, y: 0.1...0.3)
        let bottom = average(px, x: 0.45...0.55, y: 0.7...0.9)
        XCTAssertGreaterThan(top[0], 150, "red at the top: \(top)")
        XCTAssertGreaterThan(bottom[2], 150, "blue at the bottom: \(bottom)")
    }

    func testPhotosToVideoNeedsPhotos() async throws {
        let t = tone(440, 0.3)
        let song = try wav("only.wav", seconds: 1) { _, i in t(i) }
        let outcomes = try await runTool("photos-to-video", [song], into: dir)
        XCTAssertNotNil(outcomes.first?.skipReason, "\(outcomes)")
    }
}
