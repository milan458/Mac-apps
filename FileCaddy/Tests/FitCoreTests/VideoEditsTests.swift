import FitCore
import Foundation
import XCTest

// Video editing (week 2): Burn in Subtitles, Merge Videos, Change Speed and Replace Audio rules.

final class VideoEditsTests: XCTestCase {
    // MARK: Burn in Subtitles

    func testSubtitleCuesBecomeWholeCaptionsWithTheirLines() throws {
        let doc = try SubtitleDocument.parse("""
        1
        00:00:01,000 --> 00:00:03,500
        Hello <i>there</i> &amp; welcome.
        {\\an8}Second line

        2
        00:00:04,000 --> 00:00:05,000
        <font color="#ff0000">This one line is far too long to fit across a phone screen in one go</font>

        3
        00:00:06,000 --> 00:00:06,000
        Zero length

        4
        00:00:07,000 --> 00:00:08,000
        \u{20}

        """)
        let chunks = CaptionLayout.subtitleChunks(doc.cues)
        XCTAssertEqual(chunks.count, 2, "empty and zero-length cues are dropped")
        XCTAssertEqual(chunks[0].lines.map { $0.joined() }, ["Hello there & welcome.", "Second line"])
        XCTAssertEqual(chunks[0].start, 1)
        XCTAssertEqual(chunks[0].end, 3.5)
        XCTAssertEqual(chunks[0].lineWordCounts, [1, 1])
        XCTAssertEqual(chunks[0].text(), "Hello there & welcome.\nSecond line")
        XCTAssertNil(chunks[0].activeWord(at: 0.5))

        let long = chunks[1].lines.map { $0.joined() }
        XCTAssertEqual(long.count, 2, "\(long)")
        XCTAssertEqual(long.joined(separator: " "), "This one line is far too long to fit across a phone screen in one go")
        for line in long { XCTAssertLessThanOrEqual(line.count, 42, line) }
        XCTAssertLessThan(abs(long[0].count - long[1].count), 12, "wrapped lines are balanced: \(long)")
    }

    func testAOneWordLineIsNeverSplit() {
        let word = String(repeating: "x", count: 60)
        let chunks = CaptionLayout.subtitleChunks([SubtitleCue(start: 0, end: 1, text: word)])
        XCTAssertEqual(chunks.first?.lines.map { $0.joined() }, [word])
    }

    func testCaptionsOutsideTheVideoAreLeftOut() {
        let chunks = CaptionLayout.subtitleChunks([
            SubtitleCue(start: 5, end: 6, text: "later"),
            SubtitleCue(start: 0.5, end: 1, text: "first"),
            SubtitleCue(start: 12, end: 14, text: "after the end"),
        ])
        XCTAssertEqual(chunks.map { $0.text() }, ["first", "later", "after the end"], "sorted by time")
        XCTAssertEqual(CaptionLayout.visible(chunks, duration: 10).map { $0.text() }, ["first", "later"])
        XCTAssertTrue(CaptionLayout.visible(chunks, duration: 0.2).isEmpty)
    }

    func testCompanionFilesPairByNameOrWhenThereIsOnlyOne() {
        let talk = URL(fileURLWithPath: "/v/Talk.mov")
        let demo = URL(fileURLWithPath: "/v/demo.mp4")
        let talkSrt = URL(fileURLWithPath: "/v/talk.srt")
        let demoEn = URL(fileURLWithPath: "/v/demo.en.vtt")
        let other = URL(fileURLWithPath: "/v/other.srt")
        XCTAssertEqual(CompanionFiles.match(for: talk, among: [other, talkSrt]), talkSrt, "same name, any case")
        XCTAssertEqual(CompanionFiles.match(for: demo, among: [talkSrt, demoEn]), demoEn, "language suffix")
        XCTAssertEqual(CompanionFiles.match(for: demo, among: [other]), other, "the only one")
        XCTAssertNil(CompanionFiles.match(for: demo, among: [other, talkSrt]), "can't tell")
        XCTAssertNil(CompanionFiles.match(for: demo, among: []))
    }

    // MARK: Change Speed

    func testSpeedLabelsAndLimits() throws {
        XCTAssertEqual(SpeedChange.label(2), "2×")
        XCTAssertEqual(SpeedChange.label(0.5), "0.5×")
        XCTAssertEqual(SpeedChange.label(1.25), "1.25×")
        XCTAssertEqual(SpeedChange.suffix(2), "-2x")
        XCTAssertEqual(SpeedChange.suffix(0.75), "-0.75x")
        XCTAssertEqual(SpeedChange.newDuration(60, speed: 2), 30)
        XCTAssertNoThrow(try SpeedChange.validate(0.25))
        XCTAssertNoThrow(try SpeedChange.validate(4))
        for bad in [0, 0.2, 4.5, 1, -2, .nan, .infinity] {
            XCTAssertThrowsError(try SpeedChange.validate(bad), "\(bad)")
        }
    }

    func testFasterVideoKeepsMoreFramesUpToSixty() {
        XCTAssertEqual(SpeedChange.frameRate(source: 30, speed: 2), 60)
        XCTAssertEqual(SpeedChange.frameRate(source: 30, speed: 4), 60)
        XCTAssertEqual(SpeedChange.frameRate(source: 24, speed: 1.5), 36)
        XCTAssertEqual(SpeedChange.frameRate(source: 30, speed: 0.5), 30, "slow motion keeps the source rate")
        XCTAssertEqual(SpeedChange.frameRate(source: 120, speed: 2), 120, "never lower than the source")
        XCTAssertEqual(SpeedChange.frameRate(source: 0, speed: 0.5), 30)
    }

    // MARK: Replace Audio

    func testAudioIsRepeatedToFillTheVideoAndCutAtItsEnd() {
        let pieces = AudioBed.pieces(audio: 4, video: 10, loop: true)
        XCTAssertEqual(pieces, [AudioBed.Piece(at: 0, length: 4), AudioBed.Piece(at: 4, length: 4), AudioBed.Piece(at: 8, length: 2)])
        XCTAssertEqual(pieces.map(\.length).reduce(0, +), 10, accuracy: 1e-9)
        XCTAssertEqual(AudioBed.pieces(audio: 5, video: 10, loop: true).count, 2, "exact fit, no sliver at the end")
    }

    func testAudioPlaysOnceWhenNotRepeated() {
        XCTAssertEqual(AudioBed.pieces(audio: 4, video: 10, loop: false), [AudioBed.Piece(at: 0, length: 4)])
        XCTAssertEqual(AudioBed.pieces(audio: 30, video: 10, loop: true), [AudioBed.Piece(at: 0, length: 10)], "longer audio is cut")
        XCTAssertEqual(AudioBed.pieces(audio: 0.2, video: 10, loop: true), [AudioBed.Piece(at: 0, length: 0.2)],
                       "a tiny sound isn't repeated thousands of times")
        XCTAssertTrue(AudioBed.pieces(audio: 0, video: 10, loop: true).isEmpty)
        XCTAssertTrue(AudioBed.pieces(audio: 3, video: 0, loop: true).isEmpty)
        XCTAssertEqual(AudioBed.fadeOut(video: 60), 2)
        XCTAssertEqual(AudioBed.fadeOut(video: 4), 1)
    }

    // MARK: Merge Videos

    func testClipsAreFittedIntoTheFirstVideosFrame() {
        // A 1280×720 clip in a 1920×1080 frame: scaled up to fill it exactly.
        XCTAssertEqual(FrameFit.place(width: 1280, height: 720, inWidth: 1920, height: 1080, fill: false),
                       FrameFit.Placement(scale: 1.5, x: 0, y: 0))
        // A vertical 1080×1920 clip: whole picture with bars left and right…
        let fit = FrameFit.place(width: 1080, height: 1920, inWidth: 1920, height: 1080, fill: false)
        XCTAssertEqual(fit.scale, 0.5625, accuracy: 1e-9)
        XCTAssertEqual(fit.x, (1920 - 1080 * 0.5625) / 2, accuracy: 1e-9)
        XCTAssertEqual(fit.y, 0, accuracy: 1e-9)
        // …or filling the frame with the top and bottom cut off.
        let fill = FrameFit.place(width: 1080, height: 1920, inWidth: 1920, height: 1080, fill: true)
        XCTAssertEqual(fill.scale, 1920.0 / 1080, accuracy: 1e-9)
        XCTAssertEqual(fill.x, 0, accuracy: 1e-9)
        XCTAssertLessThan(fill.y, 0)
        XCTAssertEqual(FrameFit.place(width: 0, height: 0, inWidth: 100, height: 100, fill: false), FrameFit.Placement(scale: 1, x: 0, y: 0))
    }
}
