import AVFoundation
import CoreImage
import Foundation
import FitCore
@testable import FitTools
import XCTest

/// Make Clips: the pure rules (ranges, chunks, crop path, caption grouping), the geometry, and
/// clips rendered end to end from a generated video.
final class MakeClipsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Ranges

    func testParsesClipRanges() throws {
        XCTAssertEqual(try ClipPlan.parse("0:12-0:45, 1:30-2:10"),
                       [ClipRange(start: 12, end: 45), ClipRange(start: 90, end: 130)])
        XCTAssertEqual(try ClipPlan.parse(" 75 to 90; 1m–1m30s\n2:00 - 2:05 "),
                       [ClipRange(start: 75, end: 90), ClipRange(start: 60, end: 90), ClipRange(start: 120, end: 125)])
        XCTAssertEqual(try ClipPlan.parse(""), [])
        XCTAssertEqual(try ClipPlan.parse(" , "), [])
        XCTAssertEqual(try ClipPlan.parse("1:02:03-1:02:33"), [ClipRange(start: 3723, end: 3753)])
    }

    func testRejectsBadClipRanges() {
        for bad in ["abc", "0:12", "0:45-0:12", "0:12-0:12.5", "0:12-", "-0:12", "1:70-2:00", "0:10-0:20-0:30"] {
            XCTAssertThrowsError(try ClipPlan.parse(bad), bad) { error in
                XCTAssertFalse((error as? ToolFailure)?.message.isEmpty ?? true, bad)
            }
        }
    }

    func testFormatReadsBack() throws {
        let ranges = [ClipRange(start: 12, end: 45.5), ClipRange(start: 90, end: 3725)]
        XCTAssertEqual(ClipPlan.format(ranges), "0:12-0:45.50, 1:30-1:02:05")
        XCTAssertEqual(try ClipPlan.parse(ClipPlan.format(ranges)), ranges)
    }

    func testChunksCoverTheWholeVideo() {
        XCTAssertEqual(ClipPlan.chunks(duration: 125, length: 60),
                       [ClipRange(start: 0, end: 60), ClipRange(start: 60, end: 120), ClipRange(start: 120, end: 125)])
        // A tail under 3 seconds joins the last clip.
        XCTAssertEqual(ClipPlan.chunks(duration: 122, length: 60),
                       [ClipRange(start: 0, end: 60), ClipRange(start: 60, end: 122)])
        XCTAssertEqual(ClipPlan.chunks(duration: 20, length: 60), [ClipRange(start: 0, end: 20)])
        XCTAssertEqual(ClipPlan.chunks(duration: 0, length: 60), [])
    }

    func testResolveDefaults() throws {
        let long = try ClipPlan.resolve(clips: "", chunkSeconds: 0, duration: 300)
        XCTAssertEqual(long.clips, [ClipRange(start: 0, end: 60)])
        XCTAssertEqual(long.notes.count, 1)
        let short = try ClipPlan.resolve(clips: "", chunkSeconds: 0, duration: 20)
        XCTAssertEqual(short.clips, [ClipRange(start: 0, end: 20)])
        XCTAssertTrue(short.notes.isEmpty)
        let chunked = try ClipPlan.resolve(clips: "", chunkSeconds: 30, duration: 92)
        XCTAssertEqual(chunked.clips.map(\.end), [30, 60, 92])
        // Typed clips win over chunks.
        XCTAssertEqual(try ClipPlan.resolve(clips: "0:05-0:15", chunkSeconds: 30, duration: 92).clips, [ClipRange(start: 5, end: 15)])
        XCTAssertThrowsError(try ClipPlan.resolve(clips: "", chunkSeconds: 1, duration: 3600)) // 3600 clips
    }

    func testResolveShortensAndDropsClipsPastTheEnd() throws {
        let r = try ClipPlan.resolve(clips: "0:10-0:40, 1:50-2:30, 5:00-5:10", chunkSeconds: 0, duration: 120)
        XCTAssertEqual(r.clips, [ClipRange(start: 10, end: 40), ClipRange(start: 110, end: 120)])
        XCTAssertEqual(r.notes.count, 2)
        XCTAssertTrue(r.notes[0].contains("Clip 2"), r.notes[0])
        XCTAssertTrue(r.notes[1].contains("Clip 3"), r.notes[1])
        XCTAssertThrowsError(try ClipPlan.resolve(clips: "5:00-5:10", chunkSeconds: 0, duration: 120))
    }

    // MARK: Geometry and naming

    func testOutputSizeForEachShape() {
        let hd = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(MakeClipsTool.outputSize(display: hd, aspect: .vertical, size: 1080), CGSize(width: 1080, height: 1920))
        XCTAssertEqual(MakeClipsTool.outputSize(display: hd, aspect: .square, size: 1080), CGSize(width: 1080, height: 1080))
        XCTAssertEqual(MakeClipsTool.outputSize(display: hd, aspect: .portrait, size: 1080), CGSize(width: 1080, height: 1350))
        XCTAssertEqual(MakeClipsTool.outputSize(display: hd, aspect: .original, size: 1080), hd)
        XCTAssertEqual(MakeClipsTool.outputSize(display: hd, aspect: .vertical, size: 720), CGSize(width: 720, height: 1280))
        // Original never makes a small video bigger.
        XCTAssertEqual(MakeClipsTool.outputSize(display: CGSize(width: 640, height: 360), aspect: .original, size: 1080),
                       CGSize(width: 640, height: 360))
        XCTAssertEqual(MakeClipsTool.cropSize(display: hd, aspect: .vertical), CGSize(width: 607.5, height: 1080))
        XCTAssertEqual(MakeClipsTool.cropSize(display: CGSize(width: 1080, height: 1920), aspect: .portrait), CGSize(width: 1080, height: 1350))
        XCTAssertEqual(MakeClipsTool.cropSize(display: hd, aspect: .original), hd)
    }

    func testClipNamesAndFrameRate() {
        XCTAssertEqual(MakeClipsTool.clipFileName(for: URL(fileURLWithPath: "/v/My talk.mov"), index: 2), "My talk clip 2.mp4")
        XCTAssertEqual(MakeClipsTool.frameRate(source: 29.97, max: 60), 29.97)
        XCTAssertEqual(MakeClipsTool.frameRate(source: 120, max: 60), 60)
        XCTAssertEqual(MakeClipsTool.frameRate(source: 0, max: 60), 30)
    }

    func testPresetsMatchThePlatforms() throws {
        let presets = MakeClipsTool.Options.presets
        let tiktok = try XCTUnwrap(presets.first { $0.name == "TikTok" }).options
        XCTAssertEqual(tiktok.aspect, .vertical)
        XCTAssertEqual(tiktok.platform.lengthLimit, 600)
        XCTAssertEqual(try XCTUnwrap(presets.first { $0.name == "YouTube Shorts" }).options.platform.lengthLimit, 180)
        XCTAssertEqual(try XCTUnwrap(presets.first { $0.name == "Instagram Reels" }).options.platform.lengthLimit, 180)
        XCTAssertEqual(try XCTUnwrap(presets.first { $0.name == "Portrait post" }).options.aspect, .portrait)
    }

    // MARK: Crop path

    func testSteadyFaceGivesSteadyCrop() {
        let samples = (0..<40).map { ReframePath.Sample(time: Double($0) * 0.25, center: 0.62 + ($0 % 2 == 0 ? 0.015 : -0.015)) }
        let path = ReframePath.smooth(samples, window: 0.3)
        XCTAssertEqual(path.count, samples.count)
        let centres = path.map(\.center)
        XCTAssertLessThan((centres.max() ?? 0) - (centres.min() ?? 0), 0.001, "jitter inside the dead zone must not move the crop")
        XCTAssertEqual(centres[0], 0.635, accuracy: 0.001)
    }

    func testCropPansSmoothlyAndAtLimitedSpeed() {
        var motion = ReframePath.Motion()
        motion.maxSpeed = 0.3
        let samples = (0..<41).map { i -> ReframePath.Sample in
            let t = Double(i) * 0.25
            return ReframePath.Sample(time: t, center: t < 3 ? 0.3 : 0.7)
        }
        let path = ReframePath.smooth(samples, window: 0.3, motion: motion)
        for i in 1..<path.count {
            let step = abs(path[i].center - path[i - 1].center)
            XCTAssertLessThanOrEqual(step, 0.3 * 0.25 + 1e-9, "pans no faster than maxSpeed")
        }
        XCTAssertEqual(path.first!.center, 0.3, accuracy: 0.001)
        XCTAssertEqual(path.last!.center, 0.7, accuracy: 0.001, "arrives at the new position")
        // Moves only in one direction (no overshoot or wobble).
        for i in 1..<path.count { XCTAssertGreaterThanOrEqual(path[i].center, path[i - 1].center - 1e-9) }
    }

    func testCropHoldsWhenNoFaceAndStaysInFrame() {
        let samples = [
            ReframePath.Sample(time: 0, center: nil), ReframePath.Sample(time: 0.25, center: nil),
            ReframePath.Sample(time: 0.5, center: 0.95), ReframePath.Sample(time: 0.75, center: nil),
            ReframePath.Sample(time: 1.0, center: nil),
        ]
        let path = ReframePath.smooth(samples, window: 0.4)
        // Before the first face: start where the face will be; after: hold. Never past the edge (1 - 0.2).
        for k in path { XCTAssertEqual(k.center, 0.8, accuracy: 0.0001) }
        // No faces at all: the middle.
        let none = ReframePath.smooth(samples.map { ReframePath.Sample(time: $0.time, center: nil) }, window: 0.4)
        XCTAssertTrue(none.allSatisfy { $0.center == 0.5 })
        // A crop as wide as the frame can't move.
        XCTAssertTrue(ReframePath.smooth(samples, window: 1).allSatisfy { $0.center == 0.5 })
        XCTAssertTrue(ReframePath.smooth([], window: 0.3).isEmpty)
    }

    func testPathValueInterpolates() {
        let keys = [ReframePath.Keyframe(time: 1, center: 0.2), ReframePath.Keyframe(time: 2, center: 0.6),
                    ReframePath.Keyframe(time: 4, center: 0.6)]
        XCTAssertEqual(ReframePath.value(at: 0, in: keys), 0.2)
        XCTAssertEqual(ReframePath.value(at: 1.5, in: keys), 0.4, accuracy: 1e-9)
        XCTAssertEqual(ReframePath.value(at: 3, in: keys), 0.6, accuracy: 1e-9)
        XCTAssertEqual(ReframePath.value(at: 9, in: keys), 0.6)
        XCTAssertEqual(ReframePath.value(at: 1, in: []), 0.5)
    }

    func testPrimaryFaceIsStickyBetweenSimilarFaces() {
        let left = ReframePath.Box(x: 0.1, y: 0.2, width: 0.2, height: 0.3)
        let right = ReframePath.Box(x: 0.7, y: 0.2, width: 0.21, height: 0.31)
        XCTAssertEqual(ReframePath.primary([left, right], previous: nil), right, "biggest first")
        XCTAssertEqual(ReframePath.primary([left, right], previous: (left.centerX, left.centerY)), left, "keeps following")
        let small = ReframePath.Box(x: 0.1, y: 0.2, width: 0.05, height: 0.07)
        XCTAssertEqual(ReframePath.primary([small, right], previous: (small.centerX, small.centerY)), right, "switches to a much bigger face")
        XCTAssertNil(ReframePath.primary([], previous: nil))
    }

    // MARK: Captions

    private func words(_ text: String, start: Double = 0, step: Double = 0.3) -> [TranscriptWord] {
        text.split(separator: " ").enumerated().map { i, w in
            TranscriptWord(text: String(w), start: start + Double(i) * step, duration: step * 0.8)
        }
    }

    func testCaptionChunksAreShortAndTimed() {
        let spoken = words("Hello everyone and welcome back to the show. Today we are talking about making short clips from long videos")
        let chunks = CaptionLayout.chunks(spoken)
        XCTAssertEqual(chunks.flatMap(\.words).count, spoken.count, "every word is shown once")
        for c in chunks {
            XCTAssertLessThanOrEqual(c.words.count, 6)
            XCTAssertLessThanOrEqual(c.lineWordCounts.count, 2)
            XCTAssertEqual(c.lineWordCounts.reduce(0, +), c.words.count)
            for line in c.lines where line.count > 1 { XCTAssertLessThanOrEqual(line.joined(separator: " ").count, 16) }
            XCTAssertLessThan(c.start, c.end)
            XCTAssertLessThanOrEqual(c.end - c.start, 3.5)
        }
        for i in 1..<chunks.count { XCTAssertLessThanOrEqual(chunks[i - 1].end, chunks[i].start + 1e-9, "captions never overlap") }
        // A sentence ends a caption.
        XCTAssertTrue(chunks.contains { $0.words.last?.text == "show." })
        // Close gaps are bridged so captions don't flicker.
        XCTAssertEqual(chunks[0].end, chunks[1].start, accuracy: 1e-9)
    }

    func testCaptionsBreakAtPausesAndLongWordsGetTheirOwnLine() {
        var spoken = words("one two")
        spoken += words("three four", start: 3)
        let chunks = CaptionLayout.chunks(spoken)
        XCTAssertEqual(chunks.map { $0.words.count }, [2, 2])
        XCTAssertEqual(CaptionLayout.wrap(["a", "supercalifragilistic", "b"], lineLength: 16), [1, 1, 1])
        XCTAssertEqual(CaptionLayout.wrap(["make", "short", "clips", "fast"], lineLength: 16), [3, 1])
        XCTAssertEqual(CaptionLayout.wrap([], lineLength: 16), [])
    }

    func testCaptionWordsMoveOntoTheClipsClock() {
        let spoken = words("a b c d e f", start: 10, step: 1) // a at 10, b at 11, …
        let inClip = CaptionLayout.words(spoken, in: ClipRange(start: 11.5, end: 13.5))
        XCTAssertEqual(inClip.map(\.text), ["b", "c", "d"])
        XCTAssertEqual(inClip[0].start, 0, accuracy: 1e-9)  // b (11–11.8) trimmed to the clip
        XCTAssertEqual(inClip[1].start, 0.5, accuracy: 1e-9)
        let chunk = CaptionChunk(start: 0, end: 2, words: inClip, lineWordCounts: [3])
        XCTAssertNil(CaptionChunk(start: 1, end: 2, words: [TranscriptWord(text: "x", start: 1, duration: 1)], lineWordCounts: [1]).activeWord(at: 0.5))
        XCTAssertEqual(chunk.activeWord(at: 0.6), 1)
        XCTAssertEqual(chunk.text(), "b c d")
    }

    func testCaptionWordsFromSubtitleCues() {
        let cues = [SubtitleCue(start: 1, end: 3, text: "<i>Hello</i> there\nfriend")]
        let w = CaptionLayout.words(fromCues: cues)
        XCTAssertEqual(w.map(\.text), ["Hello", "there", "friend"])
        XCTAssertEqual(w.first?.start, 1)
        XCTAssertEqual(w.last?.end ?? 0, 3, accuracy: 1e-9)
    }

    func testCaptionPainterDrawsInTheLowerThirdClearOfPlatformButtons() throws {
        let frame = CGSize(width: 1080, height: 1920)
        let chunk = CaptionChunk(start: 0, end: 2, words: words("this is a caption test"), lineWordCounts: [3, 2])
        let painter = CaptionPainter(chunks: [chunk], frame: frame, highlight: true, separator: " ")
        let first = try XCTUnwrap(painter.caption(at: 0.1))
        XCTAssertLessThanOrEqual(CGFloat(first.image.width), frame.width)
        XCTAssertGreaterThan(first.origin.y, frame.height * 0.2, "above the platforms' buttons and descriptions")
        XCTAssertLessThan(first.origin.y + CGFloat(first.image.height), frame.height * 0.5, "in the lower half")
        XCTAssertEqual(first.origin.x + CGFloat(first.image.width) / 2, frame.width / 2, accuracy: 1, "centred")
        let again = try XCTUnwrap(painter.caption(at: 0.2))
        XCTAssertTrue(first.image === again.image, "drawn once per word")
        let later = try XCTUnwrap(painter.caption(at: 1.0))
        XCTAssertFalse(first.image === later.image, "the highlight moves with the speech")
        XCTAssertNil(painter.caption(at: 5))
        XCTAssertNotNil(painter.caption(at: 0.1), "seeking back works")
    }

    func testComposerFillsTheOutputFrame() throws {
        for fill in [MakeClipsTool.Options.Fill.crop, .blur] {
            let spec = ClipRenderSpec(outputSize: CGSize(width: 360, height: 640), fill: fill, cropSize: CGSize(width: 405, height: 720),
                                      pathX: [ReframePath.Keyframe(time: 0, center: 0.9)], pathY: [],
                                      captions: [CaptionChunk(start: 0, end: 1, words: words("hi there"), lineWordCounts: [2])],
                                      highlightWords: false, separator: " ", frameRate: 30, videoBitrate: 1_000_000, keepAudio: false)
            let composer = try FrameComposer(spec: spec, renderSize: CGSize(width: 1280, height: 720), readScale: 1,
                                             outputSize: CGSize(width: 360, height: 640), clipStart: 10)
            let source = CIImage(color: CIColor(red: 0.2, green: 0.4, blue: 0.6)).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 720))
            let out = composer.compose(source, time: 10.5)
            XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 360, height: 640), "\(fill)")
        }
    }

    // MARK: End to end

    private func size(of url: URL) async throws -> CGSize {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        return try await track.load(.naturalSize)
    }

    func testRendersEachClipAsItsOwnVerticalFile() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "talk.mov", audio: false)
        let outcomes = try await runTool("make-clips", [input], into: dir,
                                         set: ["clips=0.5-1.5, 1-2.5", "captions=off", "reframe=center", "size=360"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["talk clip 1.mp4", "talk clip 2.mp4"])
        let frame = try await size(of: report.saved[0])
        XCTAssertEqual(frame, CGSize(width: 360, height: 640))
        let first = try await AVFixtures.duration(report.saved[0])
        let second = try await AVFixtures.duration(report.saved[1])
        XCTAssertEqual(first, 1.0, accuracy: 0.15)
        XCTAssertEqual(second, 1.5, accuracy: 0.15)
        XCTAssertTrue(FileManager.default.fileExists(atPath: input.path), "the original is kept")
        XCTAssertTrue(report.notes.first?.contains("2 clips") ?? false, "\(report.notes)")
    }

    func testSquareAndPortraitAndBlurredBackground() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "wide.mov", seconds: 1.5, audio: false)
        let square = try await runTool("make-clips", [input], into: dir, set: ["aspect=1:1", "captions=off", "reframe=center", "size=240"])
        let squareSize = try await size(of: try XCTUnwrap(square.first?.report?.saved.first, "\(square)"))
        XCTAssertEqual(squareSize, CGSize(width: 240, height: 240))
        let portrait = try await runTool("make-clips", [input], into: dir,
                                         set: ["aspect=4:5", "fill=blur", "captions=off", "size=240"])
        let portraitSize = try await size(of: try XCTUnwrap(portrait.first?.report?.saved.first, "\(portrait)"))
        XCTAssertEqual(portraitSize, CGSize(width: 240, height: 300))
    }

    func testFollowFacesWithNoFacesIsCentredWithANote() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "noface.mov", seconds: 1.5, audio: false)
        let outcomes = try await runTool("make-clips", [input], into: dir, set: ["captions=off", "size=240"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.count, 1)
        XCTAssertTrue(report.notes.contains { $0.contains("no faces") }, "\(report.notes)")
    }

    func testCaptionsFromASubtitleFileNextToTheVideo() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "podcast.mov", seconds: 2, audio: false)
        try Data("1\n00:00:00,200 --> 00:00:01,800\nHello and welcome\n".utf8).write(to: dir.appendingPathComponent("podcast.srt"))
        let outcomes = try await runTool("make-clips", [input], into: dir, set: ["reframe=center", "size=240"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(report.notes.contains { $0.contains("podcast.srt") }, "\(report.notes)")
        XCTAssertTrue(report.notes.first?.contains("with captions") ?? false, "\(report.notes)")
    }

    func testCaptionsWithoutSpeechRecognitionStillMakeTheClip() async throws {
        // Test runners (like the command-line tool) can't use speech recognition: a note, not a failure.
        let input = try await AVFixtures.movie(in: dir, name: "speech.mov", seconds: 1.5, audio: true)
        let outcomes = try await runTool("make-clips", [input], into: dir, set: ["reframe=center", "size=240", "useSubtitleFile=false"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.count, 1)
        XCTAssertTrue(report.notes.contains { $0.hasPrefix("No captions") }, "\(report.notes)")
        let audio = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio.count, 1, "keeps the sound")
    }

    func testBadClipsFailWithAReason() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "bad.mov", seconds: 1, audio: false)
        let outcomes = try await runTool("make-clips", [input], into: dir, set: ["clips=0:45-0:12"])
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("ends before it starts"), failure.message)
        let broken = try Fixtures.broken(in: dir, name: "broken.mp4")
        let again = try await runTool("make-clips", [broken], into: dir)
        XCTAssertNotNil(again.first?.failure, "\(again)")
    }
}
