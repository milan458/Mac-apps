import FitCore
import Foundation
import XCTest

// Video batch B: GIF to Video timing, Loop Video and Fix Audio Sync plans, embedded subtitle
// samples (timed text, WebVTT, CEA-608) and subtitle translation planning.

final class AnimationTimingTests: XCTestCase {
    func testDelaysPlayLikeABrowser() {
        XCTAssertEqual(AnimationTiming.normalised([0, 0.01, 0.05, nil, 0.1, .nan]), [0.1, 0.1, 0.05, 0.1, 0.1, 0.1])
    }

    func testScheduleRepeatsWithoutDrift() {
        let s = AnimationTiming.schedule([0.07, 0.13], loops: 2)
        XCTAssertEqual(s.starts, [0, 70, 200, 270])
        XCTAssertEqual(s.total, 400)
        let long = AnimationTiming.schedule(Array(repeating: 1.0 / 30, count: 300))
        XCTAssertEqual(long.total, 10_000)
        XCTAssertEqual(long.starts[299], 9967)
    }

    func testVideoSizeIsEvenAndSmallOnesGrowByWholeSteps() {
        let tiny = AnimationTiming.videoSize(width: 40, height: 20)
        XCTAssertEqual(tiny.width, 320)
        XCTAssertEqual(tiny.height, 160)
        XCTAssertEqual(tiny.scale, 8)
        let odd = AnimationTiming.videoSize(width: 301, height: 201)
        XCTAssertEqual(odd.scale, 2)
        XCTAssertEqual(odd.width % 2, 0)
        XCTAssertEqual(odd.height % 2, 0)
        let plain = AnimationTiming.videoSize(width: 480, height: 271)
        XCTAssertEqual(plain.width, 480)
        XCTAssertEqual(plain.height, 272)
        let huge = AnimationTiming.videoSize(width: 5000, height: 3000)
        XCTAssertEqual(huge.width, 3840)
        XCTAssertEqual(huge.height, 2304)
    }

    func testAverageRate() {
        XCTAssertEqual(AnimationTiming.averageRate([0.1, 0.1]), 10, accuracy: 0.001)
        XCTAssertEqual(AnimationTiming.averageRate([]), 10)
    }
}

final class VideoEditPlanTests: XCTestCase {
    func testLoopPieces() {
        XCTAssertEqual(LoopPlan.pieces(clipLength: 3, times: 3), [3, 3, 3])
        XCTAssertEqual(LoopPlan.pieces(clipLength: 4, target: 10), [4, 4, 2])
        XCTAssertEqual(LoopPlan.pieces(clipLength: 4, target: 12.02), [4, 4, 4], "a sliver at the end is left off")
        XCTAssertNil(LoopPlan.pieces(clipLength: 4, target: 3), "shorter than the clip")
        XCTAssertNil(LoopPlan.pieces(clipLength: 4, times: 1))
        XCTAssertNil(LoopPlan.pieces(clipLength: 0, times: 3))
    }

    func testAudioSyncPlacement() {
        XCTAssertEqual(AudioSyncPlan.placement(offset: 0.5, audioLength: 10, videoLength: 10),
                       .init(sourceStart: 0, outputStart: 0.5, duration: 9.5))
        XCTAssertEqual(AudioSyncPlan.placement(offset: -0.5, audioLength: 10, videoLength: 10),
                       .init(sourceStart: 0.5, outputStart: 0, duration: 9.5))
        XCTAssertEqual(AudioSyncPlan.placement(offset: -1, audioLength: 4, videoLength: 10),
                       .init(sourceStart: 1, outputStart: 0, duration: 3))
        XCTAssertNil(AudioSyncPlan.placement(offset: 12, audioLength: 10, videoLength: 10))
        XCTAssertNil(AudioSyncPlan.placement(offset: -12, audioLength: 10, videoLength: 10))
    }

    func testDescribeOffset() {
        XCTAssertEqual(AudioSyncPlan.describe(-0.2), "200 ms earlier")
        XCTAssertEqual(AudioSyncPlan.describe(1.5), "1.5 s later")
    }
}

final class EmbeddedSubtitleTests: XCTestCase {
    private func timed(_ s: String) -> [UInt8] {
        let u = Array(s.utf8)
        return [UInt8(u.count >> 8), UInt8(u.count & 0xFF)] + u
    }

    private func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
        let size = payload.count + 8
        return [UInt8(size >> 24), UInt8((size >> 16) & 0xFF), UInt8((size >> 8) & 0xFF), UInt8(size & 0xFF)] + Array(type.utf8) + payload
    }

    func testTimedTextSamples() {
        XCTAssertEqual(EmbeddedSubtitles.timedText(timed("Hello")), "Hello")
        XCTAssertEqual(EmbeddedSubtitles.timedText(timed("Two\r\nlines")), "Two\nlines")
        XCTAssertEqual(EmbeddedSubtitles.timedText([0, 0]), "", "an empty sample clears the screen")
        XCTAssertEqual(EmbeddedSubtitles.timedText(timed("Styled") + box("styl", [0, 0])), "Styled", "style boxes are ignored")
        let utf16: [UInt8] = [0, 6, 0xFE, 0xFF, 0, 0x48, 0, 0x69]
        XCTAssertEqual(EmbeddedSubtitles.timedText(utf16), "Hi")
        XCTAssertNil(EmbeddedSubtitles.timedText([0, 9, 0x41]), "length runs past the sample")
    }

    func testWebVTTSamples() {
        let two = box("vttc", box("sttg", Array("line:0".utf8)) + box("payl", Array("First".utf8)))
            + box("vttc", box("payl", Array("Second".utf8)))
        XCTAssertEqual(EmbeddedSubtitles.webVTTSample(two), "First\nSecond")
        XCTAssertEqual(EmbeddedSubtitles.webVTTSample(box("vtte", [])), "")
    }

    func testCaptionPairs() {
        let sample = box("cdat", [0x94, 0x20, 0xC8, 0x49]) + box("cdt2", [0x15, 0x20])
        let pairs = EmbeddedSubtitles.captionPairs(sample)
        XCTAssertEqual(pairs.count, 2)
        XCTAssertEqual(pairs[1].0, 0xC8)
        XCTAssertEqual(pairs[1].1, 0x49)
    }

    func testTidyJoinsRepeatsAndGrowingLines() {
        let cues = [
            SubtitleCue(start: 0, end: 1, text: " Hello "),
            SubtitleCue(start: 1, end: 2, text: "Hello"),
            SubtitleCue(start: 2, end: 2.1, text: "A"),
            SubtitleCue(start: 2.1, end: 3, text: "A\nB"),
            SubtitleCue(start: 3, end: 4, text: "  "),
        ]
        XCTAssertEqual(EmbeddedSubtitles.tidy(cues), [
            SubtitleCue(start: 0, end: 2, text: "Hello"),
            SubtitleCue(start: 2, end: 3, text: "A\nB"),
        ])
    }
}

final class CEA608DecoderTests: XCTestCase {
    /// Adds the odd parity bit, as broadcast bytes carry it.
    private func parity(_ b: UInt8) -> UInt8 {
        b.nonzeroBitCount % 2 == 0 ? b | 0x80 : b
    }

    private struct Feed {
        var decoder = CEA608Decoder()
        var time = 0.0
        let parity: (UInt8) -> UInt8

        mutating func pair(_ a: UInt8, _ b: UInt8) {
            decoder.feed(parity(a), parity(b), at: time)
            time += 1.0 / 30
        }

        /// Control codes go out twice.
        mutating func control(_ a: UInt8, _ b: UInt8) {
            pair(a, b)
            pair(a, b)
        }

        mutating func text(_ s: String) {
            var bytes = Array(s.utf8)
            if bytes.count % 2 == 1 { bytes.append(0) }
            for i in stride(from: 0, to: bytes.count, by: 2) { pair(bytes[i], bytes[i + 1]) }
        }
    }

    func testPopOnCaptions() {
        var f = Feed(parity: parity)
        f.control(0x14, 0x20) // load
        f.control(0x14, 0x2E) // clear what's loading
        f.control(0x14, 0x50) // row 14
        f.text("WHERE ARE")
        f.control(0x14, 0x70) // row 15
        f.text("YOU")
        f.control(0x11, 0x37) // ♪
        f.time = 1
        f.control(0x14, 0x2F) // show it (the doubled code must not swap it back)
        f.time = 3
        f.control(0x14, 0x2C) // clear the screen
        let cues = f.decoder.finish(at: 10)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues.first?.text, "WHERE ARE\nYOU♪")
        XCTAssertEqual(cues.first?.start ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(cues.first?.end ?? 0, 3, accuracy: 0.001)
    }

    func testRollUpCaptions() {
        var f = Feed(parity: parity)
        f.control(0x14, 0x25) // roll-up, 2 rows
        f.control(0x14, 0x70)
        f.time = 1
        f.text("HELLO")
        f.time = 2
        f.control(0x14, 0x2D) // new line
        f.text("WORLD")
        f.time = 3
        f.control(0x14, 0x2D)
        let cues = f.decoder.finish(at: 4)
        XCTAssertEqual(cues.map(\.text), ["HELLO", "HELLO\nWORLD", "WORLD"])
        XCTAssertEqual(cues[0].start, 1, accuracy: 0.001)
        XCTAssertEqual(cues[1].end, 3, accuracy: 0.001)
        XCTAssertEqual(cues[2].end, 4, accuracy: 0.001)
    }

    func testAccentsReplaceTheirFallbackAndOtherChannelIsIgnored() {
        var f = Feed(parity: parity)
        f.control(0x14, 0x29) // paint-on
        f.control(0x14, 0x70)
        f.text("CAF")
        f.text("E")
        f.control(0x12, 0x21) // É, replacing the E
        f.text(" ")
        f.pair(0x2A, 0x00) // á in the basic set
        f.control(0x1C, 0x2C) // a code for CC2: what follows belongs to it
        f.text("IGNORED")
        f.time = 2
        f.control(0x14, 0x2C)
        let cues = f.decoder.finish(at: 5)
        XCTAssertEqual(cues.map(\.text), ["CAFÉ á"])
        XCTAssertEqual(cues.first?.end ?? 0, 2, accuracy: 0.001)
    }

    func testBackspaceAndNothingShown() {
        var f = Feed(parity: parity)
        f.control(0x14, 0x20)
        f.text("AB")
        f.control(0x14, 0x21) // backspace
        f.control(0x14, 0x2F)
        XCTAssertEqual(f.decoder.finish(at: 3).map(\.text), ["A"])
        var empty = CEA608Decoder()
        empty.feed(0x80, 0x80, at: 0)
        XCTAssertTrue(empty.finish(at: 1).isEmpty)
    }
}

final class SubtitleTranslationTests: XCTestCase {
    static let srt = """
    1
    00:00:01,000 --> 00:00:03,000
    {\\an8}<i>Where are you
    going tonight?</i>

    2
    00:00:04,000 --> 00:00:05,000
    - Home.
    - Me too.

    3
    00:00:06,000 --> 00:00:07,000
    ♪ ♪

    4
    00:00:08,000 --> 00:00:09,000
    Home.

    """

    func testPlanSendsEachDistinctPieceOnce() throws {
        let doc = try SubtitleDocument.parse(Self.srt)
        let plan = SubtitleTranslation.plan(doc)
        XCTAssertEqual(plan.texts, ["Where are you going tonight?", "Home.", "Me too."])
        XCTAssertEqual(plan.untouchedCount, 1, "music notes stay")
    }

    func testApplyKeepsTimesTagsAndShape() throws {
        let doc = try SubtitleDocument.parse(Self.srt)
        let plan = SubtitleTranslation.plan(doc)
        let out = SubtitleTranslation.apply(["Où vas-tu ce soir ?", "Maison.", "Moi aussi."], to: plan)
        let cues = out.cues
        XCTAssertEqual(cues.map(\.start), doc.cues.map(\.start))
        XCTAssertEqual(cues.map(\.end), doc.cues.map(\.end))
        XCTAssertEqual(cues[0].text, "{\\an8}<i>Où vas-tu\nce soir ?</i>")
        XCTAssertEqual(cues[1].text, "- Maison.\n- Moi aussi.")
        XCTAssertEqual(cues[2].text, "♪ ♪")
        XCTAssertEqual(cues[3].text, "Maison.")
        XCTAssertTrue(out.rendered().hasPrefix("1\n00:00:01,000 --> 00:00:03,000\n"))
    }

    func testVTTKeepsHeaderAndEscapes() throws {
        let vtt = "WEBVTT\n\nNOTE keep me\n\nintro\n00:01.000 --> 00:02.000 align:start\nFish and chips\n"
        let doc = try SubtitleDocument.parse(vtt, format: .vtt)
        let plan = SubtitleTranslation.plan(doc)
        XCTAssertEqual(plan.texts, ["Fish and chips"])
        let text = SubtitleTranslation.apply(["Fish & chips < 3"], to: plan).rendered()
        XCTAssertTrue(text.contains("NOTE keep me"))
        XCTAssertTrue(text.contains("intro\n00:00:01.000 --> 00:00:02.000 align:start\nFish &amp; chips &lt; 3"), text)
    }

    func testLongTranslationIsSplit() {
        let lines = SubtitleTranslation.balancedLines("Das ist eine ziemlich lange Übersetzung eines kurzen Satzes", lines: 1, lineLength: 42)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.allSatisfy { $0.count <= 42 })
        XCTAssertEqual(SubtitleTranslation.balancedLines("Ja.", lines: 2, lineLength: 42), ["Ja."])
    }

    func testOutputNames() {
        XCTAssertEqual(SubtitleTranslation.outputName(for: "Film.en.srt", target: "fr"), "Film.fr.srt")
        XCTAssertEqual(SubtitleTranslation.outputName(for: "Film.pt-BR.vtt", target: "de"), "Film.de.vtt")
        XCTAssertEqual(SubtitleTranslation.outputName(for: "Holiday.final.srt", target: "es"), "Holiday.final.es.srt")
        XCTAssertEqual(SubtitleTranslation.outputName(for: "Talk.srt", target: "zh-Hans"), "Talk.zh-Hans.srt")
    }

    func testLanguageIDs() {
        XCTAssertEqual(SubtitleTranslation.languageID("French"), "fr")
        XCTAssertEqual(SubtitleTranslation.languageID("FR"), "fr")
        XCTAssertEqual(SubtitleTranslation.languageID("pt_br"), "pt-BR")
        XCTAssertEqual(SubtitleTranslation.languageID("zh-hant"), "zh-Hant")
        XCTAssertNil(SubtitleTranslation.languageID("Klingon please"))
        XCTAssertEqual(SubtitleTranslation.languageName("es"), "Spanish")
        XCTAssertEqual(SubtitleTranslation.languageName("en-GB"), "English")
        XCTAssertTrue(SubtitleTranslation.sameLanguage("en", "en-GB"))
        XCTAssertFalse(SubtitleTranslation.sameLanguage("en-US", "en-GB"))
        XCTAssertFalse(SubtitleTranslation.sameLanguage("zh-Hans", "zh-Hant"))
        XCTAssertTrue(SubtitleTranslation.sameLanguage("zh", "zh-Hans"))
    }
}
