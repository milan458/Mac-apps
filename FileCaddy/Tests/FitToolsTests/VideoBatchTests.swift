import AVFoundation
import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import XCTest

/// Launch batch A: Screen Recording to MP4, Split Video, Rotate & Flip Video, Extract Frames,
/// Media Info and Images to GIF. Videos are generated in code (see AVFixtures); tests skip on
/// machines that can't encode video.
final class VideoBatchTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    private func videoTrack(_ url: URL) async throws -> AVAssetTrack {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
        return try XCTUnwrap(tracks.first, "no video track in \(url.lastPathComponent)")
    }

    /// Size as shown (track transform applied).
    private func displaySize(_ url: URL) async throws -> CGSize {
        let track = try await videoTrack(url)
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        return CGSize(width: abs(rect.width).rounded(), height: abs(rect.height).rounded())
    }

    /// The upright frame at `seconds`, small.
    private func frame(_ url: URL, at seconds: Double = 0.5) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }

    /// Mean brightness (0…255) of a region given in fractions of the image (origin top-left).
    private func brightness(_ image: CGImage, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Double {
        let w = image.width, h = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let data = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var total = 0.0, n = 0.0
        // Memory rows run top to bottom.
        for row in Int(y.lowerBound * Double(h))..<Int(y.upperBound * Double(h)) {
            for col in Int(x.lowerBound * Double(w))..<Int(x.upperBound * Double(w)) {
                total += Double(data[row * w * 4 + col * 4])
                n += 1
            }
        }
        return n > 0 ? total / n : 0
    }

    // MARK: Screen Recording to MP4

    func testScreenRecordingBecomesSmallerMP4() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "Screen Recording.mov", seconds: 2, fps: 60)
        let outcomes = try await runTool("screen-recording-to-mp4", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].lastPathComponent, "Screen Recording.mp4")
        XCTAssertLessThan(report.outputBytes, report.inputBytes)
        let track = try await videoTrack(report.saved[0])
        let fps = try await track.load(.nominalFrameRate)
        XCTAssertLessThanOrEqual(fps, 30.5, "Balanced caps at 30 fps")
        let size = try await displaySize(report.saved[0])
        XCTAssertEqual(size, CGSize(width: 1280, height: 720), "text stays at full resolution")
        let audio = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio.count, 1)
    }

    func testScreenRecordingSmallDropsAudioWhenAsked() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "rec.mov", seconds: 2)
        let outcomes = try await runTool("screen-recording-to-mp4", [input], into: dir, set: ["quality=\"small\"", "keepAudio=false"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let track = try await videoTrack(report.saved[0])
        let fps = try await track.load(.nominalFrameRate)
        XCTAssertLessThanOrEqual(fps, 15.5)
        let audio = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .audio)
        XCTAssertTrue(audio.isEmpty)
    }

    // MARK: Split Video

    private func splitFixture() async throws -> URL {
        try await AVFixtures.movie(in: dir, name: "long.mp4", seconds: 6, width: 640, height: 360, keyFrameInterval: 15)
    }

    func testSplitIntoEqualParts() async throws {
        let input = try await splitFixture()
        let outcomes = try await runTool("split-video", [input], into: dir, set: ["mode=\"count\"", "parts=3"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["long-part-1.mp4", "long-part-2.mp4", "long-part-3.mp4"])
        var total = 0.0
        for url in report.saved {
            let d = try await AVFixtures.duration(url)
            XCTAssertGreaterThan(d, 1.4, url.lastPathComponent)
            XCTAssertLessThan(d, 3.0, url.lastPathComponent)
            total += d
        }
        XCTAssertEqual(total, 6, accuracy: 1.0)
        XCTAssertEqual(report.detail, "Lossless (no re-encode)")
    }

    func testSplitByLengthJoinsShortTail() async throws {
        let input = try await splitFixture()
        // 2.5 s parts of a 6 s video: the 1 s remainder joins the second part.
        let outcomes = try await runTool("split-video", [input], into: dir, set: ["partLength=\"2.5\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.count, 2)
    }

    func testSplitBySizeKeepsPartsUnderCap() async throws {
        let input = try await splitFixture()
        let bytes = ByteSize.of(input)
        let capKB = Int(Double(bytes) / 2.5 / 1000)
        let outcomes = try await runTool("split-video", [input], into: dir, set: ["mode=\"size\"", "maxPartSize=\"\(capKB)KB\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertGreaterThanOrEqual(report.saved.count, 3, "notes: \(report.notes)")
        for url in report.saved {
            XCTAssertLessThanOrEqual(ByteSize.of(url), Int64(capKB * 1000), "\(url.lastPathComponent); notes: \(report.notes)")
        }
    }

    func testSplitShortVideoIsSkipped() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 2, width: 640, height: 360, audio: false)
        let outcomes = try await runTool("split-video", [input], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    // MARK: Rotate & Flip Video

    func testRotateRightIsLosslessAndTurnsThePicture() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "sideways.mov", seconds: 1, width: 320, height: 240, marked: true)
        let outcomes = try await runTool("rotate-flip-video", [input], into: dir, set: ["rotate=\"right\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.detail, "Lossless (no re-encode)")
        let size = try await displaySize(report.saved[0])
        XCTAssertEqual(size, CGSize(width: 240, height: 320))
        // The white left half is now on top.
        let image = try await frame(report.saved[0])
        XCTAssertGreaterThan(image.height, image.width)
        let top = brightness(image, x: 0.1...0.9, y: 0.1...0.4)
        let bottom = brightness(image, x: 0.1...0.9, y: 0.6...0.9)
        XCTAssertGreaterThan(top, bottom + 100, "top \(top), bottom \(bottom)")
    }

    func testFlipHorizontalMirrorsThePixels() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "selfie.mov", seconds: 1, width: 320, height: 240, audio: false, marked: true)
        let outcomes = try await runTool("rotate-flip-video", [input], into: dir, set: ["rotate=\"none\"", "flip=\"horizontal\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let size = try await displaySize(report.saved[0])
        XCTAssertEqual(size, CGSize(width: 320, height: 240))
        // Baked into the pixels, so it shows the same in every player.
        let transform = try await videoTrack(report.saved[0]).load(.preferredTransform)
        XCTAssertTrue(transform.isIdentity)
        let image = try await frame(report.saved[0])
        let left = brightness(image, x: 0.1...0.4, y: 0.1...0.9)
        let right = brightness(image, x: 0.6...0.9, y: 0.1...0.9)
        XCTAssertGreaterThan(right, left + 100, "left \(left), right \(right)")
    }

    func testRotateNothingIsSkipped() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 1, width: 320, height: 240, audio: false)
        let outcomes = try await runTool("rotate-flip-video", [input], into: dir, set: ["rotate=\"none\""])
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    // MARK: Extract Frames

    func testExtractFramesSpreadEvenly() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 3, audio: false)
        let outcomes = try await runTool("extract-frames", [input], into: dir, set: ["mode=\"count\"", "count=4"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent),
                       ["clip-frame-01.jpg", "clip-frame-02.jpg", "clip-frame-03.jpg", "clip-frame-04.jpg"])
        for url in report.saved {
            let size = try XCTUnwrap(ImageIOSupport.pixelSize(url), url.lastPathComponent)
            XCTAssertEqual(size.width, 1280)
            XCTAssertEqual(size.height, 720)
        }
    }

    func testExtractFramesEverySecondAsSmallPNG() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 3, audio: false)
        let outcomes = try await runTool("extract-frames", [input], into: dir, set: ["every=1", "format=\"png\"", "maxWidth=320"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.count, 3, "frames at 0, 1 and 2 s")
        for url in report.saved {
            XCTAssertEqual(url.pathExtension, "png")
            XCTAssertEqual(ImageIOSupport.pixelSize(url)?.width, 320)
        }
    }

    func testExtractFramesAtTimesSkipsPastTheEnd() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 3, audio: false)
        let outcomes = try await runTool("extract-frames", [input], into: dir, set: ["mode=\"times\"", "times=\"0:01, 2.5, 0:09\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.count, 2)
        XCTAssertTrue(report.notes.contains { $0.contains("0:09") }, "\(report.notes)")
    }

    func testExtractFramesBadTimeFails() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 1, width: 320, height: 240, audio: false)
        let outcomes = try await runTool("extract-frames", [input], into: dir, set: ["mode=\"times\"", "times=\"soon\""])
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("soon"), failure.message)
    }

    // MARK: Media Info

    func testMediaInfoDescribesVideoAndLeavesItAlone() async throws {
        let input = try await AVFixtures.movie(in: dir, seconds: 2)
        let before = try Data(contentsOf: input)
        let outcomes = try await runTool("media-info", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let text = try XCTUnwrap(report.text)
        for expected in ["clip.mov", ".mov", "Duration: 0:02", "Overall bitrate:", "H.264", "1280×720 (720p)", "30 fps",
                         "AAC", "Mono", "44.1 kHz", "Location: No", "HDR: No"] {
            XCTAssertTrue(text.contains(expected), "missing “\(expected)” in:\n\(text)")
        }
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["clip-info.txt"])
        XCTAssertEqual(try String(contentsOf: report.saved[0], encoding: .utf8), text)
        XCTAssertEqual(try Data(contentsOf: input), before, "the input must not change")
    }

    func testMediaInfoExplainsUncompressedAudio() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("media-info", [input], into: dir, set: ["saveReport=false"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(report.saved.isEmpty)
        let text = try XCTUnwrap(report.text)
        for expected in ["PCM", "Stereo", "44.1 kHz", "16-bit", "Why it's large:"] {
            XCTAssertTrue(text.contains(expected), "missing “\(expected)” in:\n\(text)")
        }
        XCTAssertFalse(text.contains("\nVideo"))
    }

    // MARK: Images to GIF

    private func gifFrames(_ url: URL) throws -> (count: Int, width: Int, height: Int, delay: Double, loop: Int?) {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let file = (CGImageSourceCopyProperties(source, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        return (CGImageSourceGetCount(source),
                (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0,
                (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0,
                (gif?[kCGImagePropertyGIFDelayTime] as? NSNumber)?.doubleValue ?? 0,
                (file?[kCGImagePropertyGIFLoopCount] as? NSNumber)?.intValue)
    }

    func testImagesToGIFInDropOrder() async throws {
        let images = try ["b.png", "a.png", "c.jpg"].map { try Fixtures.image(in: dir, name: $0, width: 400, height: 300) }
        let outcomes = try await runTool("images-to-gif", images, into: dir, set: ["maxWidth=200", "frameDelay=0.25"])
        XCTAssertEqual(outcomes.count, 1)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["b.gif"], "named after the first image added")
        let gif = try gifFrames(report.saved[0])
        XCTAssertEqual(gif.count, 3)
        XCTAssertEqual(gif.width, 200)
        XCTAssertEqual(gif.height, 150)
        XCTAssertEqual(gif.delay, 0.25, accuracy: 0.011)
        XCTAssertEqual(gif.loop, 0, "loops forever")
    }

    func testImagesToGIFFitsUnderSizeCap() async throws {
        let images = try (1...3).map { try Fixtures.image(in: dir, name: "photo\($0).jpg", width: 1600, height: 1200) }
        let outcomes = try await runTool("images-to-gif", images, into: dir, set: ["fitUnder=\"150KB\"", "loop=false"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThanOrEqual(report.outputBytes, 150_000, "notes: \(report.notes)")
        let gif = try gifFrames(report.saved[0])
        XCTAssertEqual(gif.count, 3)
        XCTAssertEqual(gif.loop, 1, "plays once")
    }

    func testImagesToGIFNeedsTwoImages() async throws {
        let image = try Fixtures.image(in: dir, name: "only.png", width: 200, height: 100)
        let outcomes = try await runTool("images-to-gif", [image], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("two"), failure.message)
    }
}
