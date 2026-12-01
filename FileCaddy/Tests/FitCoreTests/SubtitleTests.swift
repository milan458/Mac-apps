import FitCore
import Foundation
import XCTest

// Launch batch B: subtitle parsing, conversion, retiming and transcript layout.

final class SubtitleParsingTests: XCTestCase {
    static let srt = """
    1
    00:00:01,000 --> 00:00:03,500
    Hello <i>there</i>.
    {\\an8}Second line & more

    2
    00:01:02,250 --> 00:01:04,000
    <font color="#ff0000">Red</font> text

    """

    static let vtt = """
    WEBVTT
    Kind: captions

    STYLE
    ::cue { color: yellow }

    NOTE written by hand

    intro
    00:01.000 --> 00:03.500 align:start position:10%
    <v Bob>Hello</v> &amp; welcome

    00:00:05.000 --> 00:00:06.000
    Second <00:00:05.500>cue

    """

    func testStamps() {
        XCTAssertEqual(Subtitles.parseStamp("00:01:02,500"), 62.5)
        XCTAssertEqual(Subtitles.parseStamp("01:02.5"), 62.5)
        XCTAssertEqual(Subtitles.parseStamp("1:00:00.000"), 3600)
        XCTAssertNil(Subtitles.parseStamp("00:61:00,000"))
        XCTAssertNil(Subtitles.parseStamp("12"))
        XCTAssertNil(Subtitles.parseStamp("aa:bb"))
    }

    func testParseSRT() throws {
        let doc = try SubtitleDocument.parse(Self.srt)
        XCTAssertEqual(doc.format, .srt)
        XCTAssertEqual(doc.cueCount, 2)
        let cues = doc.cues
        XCTAssertEqual(cues[0].start, 1)
        XCTAssertEqual(cues[0].end, 3.5)
        XCTAssertEqual(cues[0].text, "Hello <i>there</i>.\n{\\an8}Second line & more")
        XCTAssertEqual(cues[1].start, 62.25, accuracy: 0.0001)
    }

    func testParseHandlesCRLFBOMAndMissingNumbers() throws {
        let text = "\u{FEFF}00:00:01,000 --> 00:00:02,000\r\nOne\r\n\r\n\r\n7\r\n00:00:03,000 --> 00:00:04,000\r\nTwo\r\n"
        let doc = try SubtitleDocument.parse(text)
        XCTAssertEqual(doc.cues.map(\.text), ["One", "Two"])
        // Rendering renumbers from 1.
        XCTAssertTrue(doc.rendered().hasPrefix("1\n00:00:01,000 --> 00:00:02,000\nOne\n\n2\n"))
    }

    func testParseVTTKeepsEverythingWhenRendered() throws {
        let doc = try SubtitleDocument.parse(Self.vtt)
        XCTAssertEqual(doc.format, .vtt)
        XCTAssertEqual(doc.cueCount, 2)
        XCTAssertEqual(doc.cues[0].start, 1)
        let rendered = doc.rendered()
        XCTAssertTrue(rendered.hasPrefix("WEBVTT\nKind: captions\n\nSTYLE\n::cue { color: yellow }\n\nNOTE written by hand\n\nintro\n00:00:01.000 --> 00:00:03.500 align:start position:10%\n"))
        XCTAssertEqual(try SubtitleDocument.parse(rendered), doc)
    }

    func testVTTWithoutHeaderUsesExtensionHint() throws {
        let doc = try SubtitleDocument.parse("00:01.000 --> 00:02.000\nHi\n", format: .vtt)
        XCTAssertEqual(doc.format, .vtt)
        XCTAssertTrue(doc.rendered().hasPrefix("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi"))
    }

    func testRejectsNonSubtitles() {
        XCTAssertThrowsError(try SubtitleDocument.parse("just some notes\nnothing timed")) { error in
            XCTAssertFalse((error as? ToolFailure)?.message.isEmpty ?? true)
        }
        XCTAssertThrowsError(try SubtitleDocument.parse("1\nsoon --> later\nHi\n"))
    }

    func testSRTToVTTCleansTags() throws {
        let vtt = try SubtitleDocument.parse(Self.srt).converted(to: .vtt)
        XCTAssertTrue(vtt.hasPrefix("WEBVTT\n\n00:00:01.000 --> 00:00:03.500\nHello <i>there</i>.\nSecond line &amp; more\n"), vtt)
        XCTAssertTrue(vtt.contains("Red text"))
        XCTAssertFalse(vtt.contains("font"))
        // And it reads back.
        XCTAssertEqual(try SubtitleDocument.parse(vtt).cueCount, 2)
    }

    func testVTTToSRTDropsVTTOnlyParts() throws {
        let srt = try SubtitleDocument.parse(Self.vtt).converted(to: .srt)
        XCTAssertEqual(srt, "1\n00:00:01,000 --> 00:00:03,500\nHello & welcome\n\n2\n00:00:05,000 --> 00:00:06,000\nSecond cue\n")
    }

    func testPlainText() throws {
        let text = try SubtitleDocument.parse(Self.srt).plainText()
        XCTAssertEqual(text, "Hello there. Second line & more\nRed text\n")
        let rolling = try SubtitleDocument.parse("1\n00:00:01,000 --> 00:00:02,000\nSame\n\n2\n00:00:02,000 --> 00:00:03,000\nSame\n")
        XCTAssertEqual(rolling.plainText(), "Same\n")
    }

    func testDecodeLatin1AndUTF16() {
        let latin = Data([0x43, 0x61, 0x66, 0xE9]) // "Café" in Windows-1252
        XCTAssertEqual(SubtitleDocument.decode(latin), "Café")
        let utf16 = Data([0xFF, 0xFE]) + "Café".data(using: .utf16LittleEndian)!
        XCTAssertEqual(SubtitleDocument.decode(utf16), "Café")
    }
}

final class SubtitleTimingTests: XCTestCase {
    func testParseOffset() {
        XCTAssertEqual(SubtitleTiming.parseOffset("+1.5 s"), 1.5)
        XCTAssertEqual(SubtitleTiming.parseOffset("-1.5s"), -1.5)
        XCTAssertEqual(SubtitleTiming.parseOffset("2"), 2)
        XCTAssertEqual(SubtitleTiming.parseOffset("-00:00:02,500"), -2.5)
        XCTAssertEqual(SubtitleTiming.parseOffset("+250ms"), 0.25)
        XCTAssertEqual(SubtitleTiming.parseOffset("−0:01.5"), -1.5)
        XCTAssertEqual(SubtitleTiming.parseOffset("1,5"), 1.5)
        XCTAssertEqual(SubtitleTiming.parseOffset("1m 5s"), 65)
        XCTAssertEqual(SubtitleTiming.parseOffset("3 sec"), 3)
        XCTAssertNil(SubtitleTiming.parseOffset(""))
        XCTAssertNil(SubtitleTiming.parseOffset("later"))
        XCTAssertNil(SubtitleTiming.parseOffset("+"))
    }

    func testShiftLaterAndFromCue() throws {
        let doc = try SubtitleDocument.parse(SubtitleParsingTests.srt)
        let all = SubtitleTiming.apply({ $0 + 1.5 }, to: doc)
        XCTAssertEqual(all.document.cues.map(\.start), [2.5, 63.75])
        let fromSecond = SubtitleTiming.apply({ $0 + 1.5 }, to: doc, fromCue: 2)
        XCTAssertEqual(fromSecond.document.cues.map(\.start), [1, 63.75])
        XCTAssertTrue(all.document.rendered().contains("00:00:02,500 --> 00:00:05,000"))
    }

    func testShiftEarlierClampsAndRemoves() throws {
        let doc = try SubtitleDocument.parse(SubtitleParsingTests.srt)
        let r = SubtitleTiming.apply({ $0 - 2 }, to: doc)
        XCTAssertEqual(r.clamped, 1)
        XCTAssertEqual(r.removed, 0)
        XCTAssertEqual(r.document.cues[0].start, 0)
        XCTAssertEqual(r.document.cues[0].end, 1.5)
        let gone = SubtitleTiming.apply({ $0 - 4 }, to: doc)
        XCTAssertEqual(gone.removed, 1)
        XCTAssertEqual(gone.document.cueCount, 1)
    }

    func testShiftKeepsVTTSettingsAndNotes() throws {
        let doc = try SubtitleDocument.parse(SubtitleParsingTests.vtt)
        let out = SubtitleTiming.apply({ $0 + 10 }, to: doc).document.rendered()
        XCTAssertTrue(out.contains("NOTE written by hand"))
        XCTAssertTrue(out.contains("intro\n00:00:11.000 --> 00:00:13.500 align:start position:10%"))
    }

    func testLinearMapForFrameRateMismatch() throws {
        // Cue 1 at 10 s should be at 10.5 s; cue at 1000 s should be at 1042.7 s.
        let map = try XCTUnwrap(SubtitleTiming.linearMap(fromA: 10, toA: 10.5, fromB: 1000, toB: 1042.7))
        XCTAssertEqual(map(10), 10.5, accuracy: 1e-9)
        XCTAssertEqual(map(1000), 1042.7, accuracy: 1e-9)
        XCTAssertEqual(map(505), 10.5 + 495 * (1032.2 / 990), accuracy: 1e-6)
        XCTAssertNil(SubtitleTiming.linearMap(fromA: 5, toA: 1, fromB: 5, toB: 2))
        XCTAssertNil(SubtitleTiming.linearMap(fromA: 5, toA: 10, fromB: 10, toB: 2))
    }

    func testParseTime() {
        XCTAssertEqual(SubtitleTiming.parseTime("00:01:02,500"), 62.5)
        XCTAssertEqual(SubtitleTiming.parseTime("62.5"), 62.5)
        XCTAssertEqual(SubtitleTiming.parseTime("1m2s"), 62)
        XCTAssertNil(SubtitleTiming.parseTime("noon"))
    }
}

final class TranscriptTests: XCTestCase {
    private func words(_ text: String, start: Double = 0, step: Double = 0.4) -> [TranscriptWord] {
        text.split(separator: " ").enumerated().map { i, w in
            TranscriptWord(text: String(w), start: start + Double(i) * step, duration: step * 0.8)
        }
    }

    func testCuesSplitAtPausesAndSentences() {
        let first = words("Hello and welcome to the show.")
        let second = words("Today we talk about subtitles", start: 5)
        let cues = Transcript.cues(from: first + second)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].text, "Hello and welcome to the show.")
        XCTAssertEqual(cues[0].start, 0)
        XCTAssertEqual(cues[1].start, 5)
        XCTAssertEqual(cues[1].text, "Today we talk about subtitles")
    }

    func testCuesStayShortAndWrapToTwoLines() {
        let long = words(Array(repeating: "word", count: 60).joined(separator: " "), step: 0.3)
        let cues = Transcript.cues(from: long)
        XCTAssertGreaterThan(cues.count, 3)
        for cue in cues {
            XCTAssertLessThanOrEqual(cue.end - cue.start, 6.01)
            XCTAssertLessThanOrEqual(cue.text.count, 80)
            XCTAssertLessThanOrEqual(cue.text.split(separator: "\n").count, 2)
            for line in cue.text.split(separator: "\n") { XCTAssertLessThanOrEqual(line.count, 42) }
        }
        // Times never overlap and stay in order.
        for (a, b) in zip(cues, cues.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start + 1e-9) }
    }

    func testShortCueGetsReadingTimeWithoutOverlap() {
        let cues = Transcript.cues(from: [TranscriptWord(text: "Hi.", start: 1, duration: 0.2),
                                          TranscriptWord(text: "Next", start: 1.5, duration: 0.3)],
                                   layout: { var l = Transcript.Layout(); l.pause = 0.2; return l }())
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].end, 1.5)
    }

    func testNoSpacesForJapanese() {
        XCTAssertEqual(Transcript.separator(forLanguage: "ja-JP"), "")
        XCTAssertEqual(Transcript.separator(forLanguage: "en_US"), " ")
        var layout = Transcript.Layout()
        layout.separator = ""
        let cues = Transcript.cues(from: [TranscriptWord(text: "こんにちは", start: 0, duration: 0.5),
                                          TranscriptWord(text: "世界", start: 0.5, duration: 0.5)], layout: layout)
        XCTAssertEqual(cues.map(\.text), ["こんにちは世界"])
    }

    func testTextWithAndWithoutTimestamps() {
        let cues = [SubtitleCue(start: 0, end: 2, text: "Hello\nthere."), SubtitleCue(start: 2.2, end: 4, text: "Second."),
                    SubtitleCue(start: 65, end: 67, text: "Later.")]
        XCTAssertEqual(Transcript.text(cues, timestamps: false), "Hello there. Second.\n\nLater.\n")
        XCTAssertEqual(Transcript.text(cues, timestamps: true), "[0:00] Hello there.\n[0:02] Second.\n[1:05] Later.\n")
        XCTAssertEqual(Transcript.text([], timestamps: false), "")
    }

    func testTranscriptCuesWriteValidSRT() throws {
        let cues = Transcript.cues(from: words("One two three. Four five six.", start: 3600))
        let srt = Subtitles.srt(cues)
        XCTAssertTrue(srt.hasPrefix("1\n01:00:00,000 --> "))
        XCTAssertEqual(try SubtitleDocument.parse(srt).cueCount, cues.count)
        XCTAssertEqual(try SubtitleDocument.parse(Subtitles.vtt(cues)).cueCount, cues.count)
    }

    func testQuietestPoint() {
        var samples = [Float](repeating: 0.5, count: 1000)
        for i in 600..<640 { samples[i] = 0 }
        let cut = Transcript.quietestPoint(in: samples, lower: 400, upper: 900, window: 20)
        XCTAssertTrue((600...640).contains(cut), "\(cut)")
        // Too small a range: returns its end.
        XCTAssertEqual(Transcript.quietestPoint(in: samples, lower: 990, upper: 995, window: 20), 995)
    }

    func testOffsetWords() {
        let moved = Transcript.offset([TranscriptWord(text: "a", start: 1, duration: 0.5)], by: 60)
        XCTAssertEqual(moved[0].start, 61)
        XCTAssertEqual(moved[0].end, 61.5)
    }
}
