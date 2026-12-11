import AVFoundation
import CoreGraphics
import Foundation
import FitCore
@testable import FitTools
import XCTest

/// Video editing (week 2): Burn in Subtitles, Merge Videos, Change Speed and Replace Audio, run end
/// to end on generated videos and sounds.
final class VideoEditToolsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    private func videoSize(_ url: URL) async throws -> CGSize {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first, "no video in \(url.lastPathComponent)")
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let r = CGRect(origin: .zero, size: size).applying(transform)
        return CGSize(width: abs(r.width), height: abs(r.height))
    }

    private func audioLength(_ url: URL) async throws -> Double? {
        guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first else { return nil }
        return try await track.load(.timeRange).duration.seconds
    }

    /// Average brightness (0…255) of the frame at `time`, inside `rect` given as fractions of the
    /// picture with the origin top-left.
    private func brightness(_ url: URL, at time: Double, in rect: CGRect) async throws -> Double {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        let w = image.width, h = image.height
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = try XCTUnwrap(ctx.data).bindMemory(to: UInt8.self, capacity: w * h * 4)
        var total = 0.0, count = 0.0
        for y in Int(rect.minY * Double(h))..<Int(rect.maxY * Double(h)) {
            for x in Int(rect.minX * Double(w))..<Int(rect.maxX * Double(w)) {
                let o = (y * w + x) * 4
                total += (Double(px[o]) + Double(px[o + 1]) + Double(px[o + 2])) / 3
                count += 1
            }
        }
        return total / max(1, count)
    }

    /// The pitch of a steady tone, from how often the first channel crosses zero in the middle of the file.
    private func toneFrequency(_ url: URL) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        file.framePosition = file.length / 3
        let frames = AVAudioFrameCount(min(Double(file.length) / 3, rate * 0.5))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        try file.read(into: buffer, frameCount: frames)
        let samples = try XCTUnwrap(buffer.floatChannelData)[0]
        var crossings = 0
        for i in 1..<Int(buffer.frameLength) where (samples[i - 1] < 0) != (samples[i] < 0) { crossings += 1 }
        return Double(crossings) / 2 / (Double(buffer.frameLength) / rate)
    }

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    // MARK: Burn in Subtitles

    func testBurnsSubtitlesIntoThePicture() async throws {
        // White left half, black right half: any change near the bottom right is the subtitle.
        let video = try await AVFixtures.movie(in: dir, name: "talk.mov", seconds: 2, width: 640, height: 360, audio: false, marked: true)
        let srt = try write("1\n00:00:00,000 --> 00:00:01,200\nMMMM WWWW MMMM WWWW\n\n2\n00:00:09,000 --> 00:00:10,000\nAfter the end\n", "talk.srt")
        let outcomes = try await runTool("burn-subtitles", [video, srt], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["talk-subtitled.mp4"])
        let out = report.saved[0]
        let size = try await videoSize(out)
        XCTAssertEqual(size, CGSize(width: 640, height: 360))
        let length = try await AVFixtures.duration(out)
        XCTAssertEqual(length, 2, accuracy: 0.15)
        XCTAssertTrue(report.notes.contains { $0.contains("1 subtitle") && $0.contains("1 came after the video ends") }, "\(report.notes)")

        let bottomRight = CGRect(x: 0.52, y: 0.78, width: 0.2, height: 0.2)
        let shown = try await brightness(out, at: 0.6, in: bottomRight)
        let gone = try await brightness(out, at: 1.6, in: bottomRight)
        XCTAssertGreaterThan(shown - gone, 6, "white letters on the black half while the subtitle is up (\(shown) vs \(gone))")
        let top = try await brightness(out, at: 0.6, in: CGRect(x: 0.52, y: 0, width: 0.4, height: 0.3))
        XCTAssertLessThan(top, 20, "nothing drawn at the top")
    }

    func testFindsTheSubtitlesNextToTheVideoAndDrawsThemAtTheTop() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "film.mov", seconds: 1.5, width: 640, height: 360, audio: false, marked: true)
        _ = try write("WEBVTT\n\n00:00.000 --> 00:01.500\nMMMM WWWW MMMM WWWW\n", "film.vtt")
        let outcomes = try await runTool("burn-subtitles", [video], into: dir, set: ["position=top", "textSize=large"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(report.notes.contains { $0.contains("film.vtt") }, "\(report.notes)")
        let top = try await brightness(report.saved[0], at: 0.7, in: CGRect(x: 0.52, y: 0.02, width: 0.2, height: 0.2))
        let bottom = try await brightness(report.saved[0], at: 0.7, in: CGRect(x: 0.52, y: 0.78, width: 0.2, height: 0.2))
        XCTAssertGreaterThan(top - bottom, 6, "drawn at the top (\(top) vs \(bottom))")
    }

    func testBurnFailsClearlyWithoutUsableSubtitles() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "nosubs.mov", seconds: 1, width: 320, height: 180, audio: false)
        let none = try await runTool("burn-subtitles", [video], into: dir)
        XCTAssertTrue(none.first?.failure?.message.contains("No subtitles found") ?? false, "\(none)")

        let late = try write("1\n00:05:00,000 --> 00:05:02,000\nToo late\n", "late.srt")
        let outcomes = try await runTool("burn-subtitles", [video, late], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("None of the subtitles"), failure.message)
        XCTAssertNotNil(failure.suggestion)

        let onlySubs = try await runTool("burn-subtitles", [late], into: dir)
        XCTAssertTrue(onlySubs.first?.isSkipped ?? false, "\(onlySubs)")
    }

    // MARK: Merge Videos

    func testMergesMatchingVideosWithoutReencoding() async throws {
        let a = try await AVFixtures.movie(in: dir, name: "a.mov", seconds: 1, width: 320, height: 180, audio: false)
        let b = try await AVFixtures.movie(in: dir, name: "b.mov", seconds: 1.5, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("merge-videos", [a, b], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["a-merged.mov"])
        let length = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(length, 2.5, accuracy: 0.1)
        XCTAssertEqual(report.detail, "Joined without re-encoding")
    }

    func testMergesDifferentSizesIntoTheFirstVideosFrame() async throws {
        let wide = try await AVFixtures.movie(in: dir, name: "wide.mov", seconds: 1, width: 320, height: 180, audio: false)
        let tall = try await AVFixtures.movie(in: dir, name: "tall.mp4", seconds: 1, width: 180, height: 320, fps: 25, audio: false)
        let outcomes = try await runTool("merge-videos", [wide, tall], into: dir, set: ["outputName=Holiday"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["Holiday.mov"])
        let out = report.saved[0]
        let size = try await videoSize(out)
        XCTAssertEqual(size, CGSize(width: 320, height: 180))
        let length = try await AVFixtures.duration(out)
        XCTAssertEqual(length, 2, accuracy: 0.15)
        XCTAssertTrue(report.notes.contains { $0.contains("different size") }, "\(report.notes)")
        // The tall clip sits in the middle with black bars at the sides.
        let bar = try await brightness(out, at: 1.5, in: CGRect(x: 0, y: 0.1, width: 0.15, height: 0.8))
        XCTAssertLessThan(bar, 20, "black bar beside the vertical clip")
    }

    func testMergeNeedsTwoVideos() async throws {
        let a = try await AVFixtures.movie(in: dir, name: "one.mov", seconds: 1, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("merge-videos", [a], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
        let broken = try Fixtures.broken(in: dir, name: "broken.mp4")
        let again = try await runTool("merge-videos", [a, broken], into: dir)
        XCTAssertNotNil(again.first?.failure, "\(again)")
    }

    // MARK: Change Speed

    func testSpeedsUpAVideo() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "walk.mov", seconds: 2, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("change-speed", [video], into: dir, set: ["speed=2"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["walk-2x.mov"])
        let length = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(length, 1, accuracy: 0.12)
        let size = try await videoSize(report.saved[0])
        XCTAssertEqual(size, CGSize(width: 320, height: 180))
        XCTAssertTrue(report.notes.first?.contains("2×") ?? false, "\(report.notes)")
    }

    func testSlowsDownAudioKeepingItsPitch() async throws {
        let tone = try AVFixtures.wav(in: dir, name: "tone.wav", seconds: 2)
        let outcomes = try await runTool("change-speed", [tone], into: dir, set: ["speed=0.5"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["tone-0.5x.m4a"])
        let length = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(length, 4, accuracy: 0.15)
        XCTAssertEqual(try toneFrequency(report.saved[0]), 440, accuracy: 40, "same note, just longer")
    }

    func testSpeedingUpWithoutKeepingPitchRaisesIt() async throws {
        let tone = try AVFixtures.wav(in: dir, name: "tape.wav", seconds: 2)
        let outcomes = try await runTool("change-speed", [tone], into: dir, set: ["speed=2", "keepPitch=false"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let length = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(length, 1, accuracy: 0.1)
        XCTAssertEqual(try toneFrequency(report.saved[0]), 880, accuracy: 60, "an octave higher, like a tape")
    }

    func testRejectsAnOutOfRangeSpeed() async throws {
        let tone = try AVFixtures.wav(in: dir, name: "fast.wav", seconds: 1)
        let outcomes = try await runTool("change-speed", [tone], into: dir, set: ["speed=10"])
        XCTAssertTrue(outcomes.first?.failure?.message.contains("between 0.25× and 4×") ?? false, "\(outcomes)")
    }

    // MARK: Replace Audio

    func testReplacesTheSoundAndRepeatsAShortSong() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "trip.mov", seconds: 2, width: 320, height: 180, audio: false)
        let song = try AVFixtures.wav(in: dir, name: "song.wav", seconds: 0.8)
        let outcomes = try await runTool("replace-audio", [video, song], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["trip-new-audio.mov"])
        let out = report.saved[0]
        let sound = try await audioLength(out)
        XCTAssertEqual(try XCTUnwrap(sound), 2, accuracy: 0.1, "repeated to the end of the video")
        let length = try await AVFixtures.duration(out)
        XCTAssertEqual(length, 2, accuracy: 0.1)
        XCTAssertTrue(report.notes.first?.contains("repeated 3 times") ?? false, "\(report.notes)")
        let size = try await videoSize(out)
        XCTAssertEqual(size, CGSize(width: 320, height: 180), "picture copied as it is")

        let once = try await runTool("replace-audio", [video, song], into: dir, set: ["loop=false"])
        let onceSound = try await audioLength(try XCTUnwrap(once.first?.report?.saved.first, "\(once)"))
        XCTAssertEqual(try XCTUnwrap(onceSound), 0.8, accuracy: 0.1, "played once")
    }

    func testMixesMusicUnderTheSoundAndRemovesIt() async throws {
        let silent = try await AVFixtures.movie(in: dir, name: "talk.mov", seconds: 2, width: 320, height: 180, audio: false)
        let voice = try AVFixtures.wav(in: dir, name: "voice.wav", seconds: 3)
        let first = try await runTool("replace-audio", [silent, voice], into: dir)
        let withSound = try XCTUnwrap(first.first?.report?.saved.first, "\(first)")

        let music = try AVFixtures.wav(in: dir, name: "music.wav", seconds: 1, channels: 1)
        let mixed = try await runTool("replace-audio", [withSound, music], into: dir, set: ["mode=mix", "musicVolume=0.2"])
        let mixReport = try XCTUnwrap(mixed.first?.report, "\(mixed)")
        XCTAssertTrue(mixReport.saved[0].lastPathComponent.hasSuffix("-mixed-audio.mov"), "\(mixReport.saved)")
        let mixSound = try await audioLength(mixReport.saved[0])
        XCTAssertEqual(try XCTUnwrap(mixSound), 2, accuracy: 0.1)

        let removed = try await runTool("replace-audio", [withSound], into: dir, set: ["mode=remove"])
        let removeReport = try XCTUnwrap(removed.first?.report, "\(removed)")
        XCTAssertTrue(removeReport.saved[0].lastPathComponent.hasSuffix("-no-audio.mov"), "\(removeReport.saved)")
        let none = try await audioLength(removeReport.saved[0])
        XCTAssertNil(none)
        let length = try await AVFixtures.duration(removeReport.saved[0])
        XCTAssertEqual(length, 2, accuracy: 0.1)

        let nothingToRemove = try await runTool("replace-audio", [silent], into: dir, set: ["mode=remove"])
        XCTAssertTrue(nothingToRemove.first?.isSkipped ?? false, "\(nothingToRemove)")
    }

    func testReplaceAudioNeedsAnAudioFile() async throws {
        let video = try await AVFixtures.movie(in: dir, name: "quiet.mov", seconds: 1, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("replace-audio", [video], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("No audio file"), failure.message)
        XCTAssertNotNil(failure.suggestion)
    }
}
