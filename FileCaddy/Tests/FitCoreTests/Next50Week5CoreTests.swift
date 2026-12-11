import Foundation
import XCTest
@testable import FitCore

// Next 50, week 5: URL Encode & Decode, Regex Tester, Bass Boost & EQ, Change Pitch, Reverse,
// Audiogram's waveform and Photos to Video's timeline. Plain Swift, so these run on Linux too.

final class URLCodingTests: XCTestCase {
    func testEncodeComponentKeepsOnlyUnreservedCharacters() {
        XCTAssertEqual(URLCoding.encodeComponent("a b&c=d/é~_.-"), "a%20b%26c%3Dd%2F%C3%A9~_.-")
        XCTAssertEqual(URLCoding.encodeComponent("a b+c", spaceAsPlus: true), "a+b%2Bc")
        XCTAssertEqual(URLCoding.encodeComponent("😀"), "%F0%9F%98%80")
    }

    func testEncodeURLKeepsItsShapeAndDoesntEncodeTwice() {
        XCTAssertEqual(URLCoding.encodeURL("https://example.com/a path/café?q=a b&x=1#top"),
                       "https://example.com/a%20path/caf%C3%A9?q=a%20b&x=1#top")
        XCTAssertEqual(URLCoding.encodeURL("https://example.com/a%20b"), "https://example.com/a%20b")
        XCTAssertEqual(URLCoding.encodeURL("100% \"sure\""), "100%25%20%22sure%22")
    }

    func testDecodeRoundTripsAndReportsProblems() {
        let original = "Grüße & ciao/ 100% 😀"
        XCTAssertEqual(URLCoding.decode(URLCoding.encodeComponent(original)).text, original)
        XCTAssertEqual(URLCoding.decode("a+b%20c", plusAsSpace: true).text, "a b c")
        XCTAssertEqual(URLCoding.decode("a+b").text, "a+b")

        let bad = URLCoding.decode("100%zz and %4")
        XCTAssertEqual(bad.text, "100%zz and %4")
        XCTAssertEqual(bad.invalidCodes, 2)

        let twice = URLCoding.decode("a%2520b")
        XCTAssertEqual(twice.text, "a%20b")
        XCTAssertTrue(twice.stillEncoded)

        let latin1 = URLCoding.decode("caf%E9")
        XCTAssertEqual(latin1.text, "café")
        XCTAssertTrue(latin1.readAsLatin1)
    }

    func testHTMLEntitiesBothWays() {
        XCTAssertEqual(URLCoding.encodeHTML("<a href=\"x\">Tom & Jerry's</a>"),
                       "&lt;a href=&quot;x&quot;&gt;Tom &amp; Jerry&#39;s&lt;/a&gt;")
        XCTAssertEqual(URLCoding.encodeHTML("café", nonASCII: true), "caf&#xE9;")
        let decoded = URLCoding.decodeHTML("Caf&eacute; &amp; cr&#232;me &#x1F600; &copy; &nbsp;&hellip; &bogus; AT&T")
        XCTAssertEqual(decoded.text, "Café & crème 😀 © \u{00A0}… &bogus; AT&T")
        XCTAssertEqual(decoded.unknownEntities, ["&bogus;"])
        XCTAssertEqual(URLCoding.decodeHTML(URLCoding.encodeHTML("1 < 2 & \"3\" > 'x'")).text, "1 < 2 & \"3\" > 'x'")
    }

    func testEachLineIsDoneOnItsOwn() {
        let r = URLCoding.run(.encodeComponent, on: "a b\r\nc d\n")
        XCTAssertEqual(r.text, "a%20b\r\nc%20d\n")
        let whole = URLCoding.run(.encodeComponent, on: "a b\nc", eachLine: false)
        XCTAssertEqual(whole.text, "a%20b%0Ac")
    }

    func testQueryListReadsAddressesAndQueryStrings() {
        let r = URLCoding.run(.queryList, on: "https://example.com/search?q=red+shoes&size=42&tag=a%26b&flag#results\nx=1&y=two%20words")
        XCTAssertEqual(r.parameters, 6)
        XCTAssertEqual(r.text, """
        Address: https://example.com/search
        Parameters (4):
          q = red shoes
          size = 42
          tag = a&b
          flag
        Fragment: results

        Parameters (2):
          x = 1
          y = two words
        """)
        XCTAssertEqual(URLCoding.parameters(inQuery: "?a=&b"), [.init(name: "a", value: ""), .init(name: "b", value: nil)])
        XCTAssertEqual(URLCoding.run(.queryList, on: "https://example.com/page").text, "Address: https://example.com/page\nNo parameters.")
    }
}

final class RegexTesterTests: XCTestCase {
    func testMatchesGroupsAndPlaces() throws {
        let text = "Contact: alice@example.com\nBob <bob@test.org>, née Zoë: zoe@mail.fr"
        let outcome = try RegexTester.run(#"(?<user>\w+)@(\w+)\.(com|org)"#, on: text)
        XCTAssertEqual(outcome.total, 2)
        XCTAssertEqual(outcome.groupCount, 3)
        let first = outcome.matches[0]
        XCTAssertEqual(first.text, "alice@example.com")
        XCTAssertEqual(first.place, RegexTester.Place(line: 1, column: 10, offset: 10, length: 17))
        XCTAssertEqual(first.groups.map(\.text), ["alice", "example", "com"])
        XCTAssertEqual(first.groups.map(\.name), ["user", nil, nil])
        XCTAssertEqual(first.groups[1].place?.column, 16)
        let second = outcome.matches[1]
        XCTAssertEqual(second.text, "bob@test.org")
        XCTAssertEqual(second.place.line, 2)
        XCTAssertEqual(second.place.column, 6)
        XCTAssertEqual(second.place.offset, 33)
    }

    func testColumnsCountCharactersNotBytes() throws {
        // "é" and "😀" are one character each (the emoji is two UTF-16 units); so is a Windows line break.
        let outcome = try RegexTester.run("x", on: "é😀x\r\n😀😀x")
        XCTAssertEqual(outcome.matches.map(\.place.column), [3, 3])
        XCTAssertEqual(outcome.matches.map(\.place.line), [1, 2])
        XCTAssertEqual(outcome.matches.map(\.place.offset), [3, 7])
    }

    func testFlagsAndOptionalGroups() throws {
        XCTAssertEqual(try RegexTester.run("^b", on: "a\nb").total, 0)
        XCTAssertEqual(try RegexTester.run("^b", flags: .init(anchorsMatchLines: true), on: "a\nb").total, 1)
        XCTAssertEqual(try RegexTester.run("HELLO", flags: .init(ignoreCase: true), on: "hello Hello").total, 2)
        XCTAssertEqual(try RegexTester.run("a.b", on: "a\nb").total, 0)
        XCTAssertEqual(try RegexTester.run("a.b", flags: .init(dotMatchesLineBreaks: true), on: "a\nb").total, 1)
        XCTAssertEqual(try RegexTester.run("a b # spaces ignored", flags: .init(allowComments: true), on: "ab").total, 1)
        let optional = try RegexTester.run("(a)|(b)", on: "b")
        XCTAssertNil(optional.matches[0].groups[0].text)
        XCTAssertEqual(optional.matches[0].groups[1].text, "b")
    }

    func testReplaceUsesTemplates() throws {
        let outcome = try RegexTester.run(#"(\w+) (\w+)"#, on: "John Smith, Ada Lovelace", replacement: "$2 $1")
        XCTAssertEqual(outcome.replaced, "Smith John, Lovelace Ada")
        let report = RegexTester.report(pattern: #"(\w+) (\w+)"#, flags: .init(), outcome: outcome, source: "names.txt", replacement: "$2 $1")
        XCTAssertTrue(report.contains("2 matches."), report)
        XCTAssertTrue(report.contains("Match 1 · line 1, column 1 · characters 1–10"), report)
        XCTAssertTrue(report.contains("  Group 2: “Smith” at line 1, column 6"), report)
        XCTAssertTrue(report.contains("Replaced 2 matches"), report)
    }

    func testListIsCutShortButCountIsNot() throws {
        let outcome = try RegexTester.run("a", on: String(repeating: "a", count: 50), limit: 10)
        XCTAssertEqual(outcome.total, 50)
        XCTAssertEqual(outcome.matches.count, 10)
        let report = RegexTester.report(pattern: "a", flags: .init(), outcome: outcome, source: "x", replacement: nil)
        XCTAssertTrue(report.contains("The first 10 are listed below."))
    }

    func testInvalidPatternsSayWhatAndWhere() {
        func problem(_ pattern: String) -> RegexTester.PatternError? {
            do { _ = try RegexTester.compile(pattern); return nil } catch let e as RegexTester.PatternError { return e } catch { return nil }
        }
        // Refused by ICU, then placed by our own reading of the pattern.
        XCTAssertEqual(problem("ab(cd")?.position, 3)
        XCTAssertTrue(problem("ab(cd")?.message.contains("never closed") == true)
        XCTAssertEqual(problem("abc)")?.position, 4)
        XCTAssertEqual(problem("[a-z")?.position, 1)
        XCTAssertEqual(problem("abc\\")?.position, 4)
        XCTAssertEqual(problem("a{5,2}")?.position, 2)
        XCTAssertEqual(problem("ab(cd")?.pointer, "ab(cd\n  ^")
        XCTAssertEqual(problem("")?.message, "Type a pattern to test.")
        // The reading of the pattern on its own.
        XCTAssertEqual(RegexTester.problem(in: "*abc")?.position, 1)
        XCTAssertEqual(RegexTester.problem(in: "a(*b)")?.position, 3)
        XCTAssertEqual(RegexTester.problem(in: "a**")?.position, 3)
        XCTAssertEqual(RegexTester.problem(in: "a\\yb")?.position, 2)
        // Valid ones compile, including the tricky parts the reading must not refuse.
        for ok in ["a*?", "a++", "\\Q(*)\\E", "(?i)abc", "(?<y>\\d{4})-(?:\\d\\d)", "[a-z&&[^aeiou]]", "\\p{L}+", "x{2,}"] {
            XCTAssertNil(problem(ok), ok)
            XCTAssertNil(RegexTester.problem(in: ok), ok)
        }
        for ok in ["[]a]", "[^]a]", "a{2} b", "(?#note)x"] {
            XCTAssertNil(RegexTester.problem(in: ok), ok)
        }
        XCTAssertEqual(RegexTester.groupNames(in: "(a)(?:b)(?<year>c)(?=d)(e)"), [nil, "year", nil])
    }
}

final class EqualizerTests: XCTestCase {
    let rate = 48_000.0

    func testShelvesAndPeaksHaveTheirGains() {
        let low = Biquad.lowShelf(frequency: 120, gainDB: 8, sampleRate: rate)
        XCTAssertEqual(Decibels.fromLinear(low.magnitude(at: 20, sampleRate: rate)), 8, accuracy: 0.3)
        XCTAssertEqual(Decibels.fromLinear(low.magnitude(at: 8_000, sampleRate: rate)), 0, accuracy: 0.1)
        let high = Biquad.highShelf(frequency: 5_000, gainDB: -6, sampleRate: rate)
        XCTAssertEqual(Decibels.fromLinear(high.magnitude(at: 18_000, sampleRate: rate)), -6, accuracy: 0.3)
        XCTAssertEqual(Decibels.fromLinear(high.magnitude(at: 100, sampleRate: rate)), 0, accuracy: 0.1)
        let peak = Biquad.peaking(frequency: 3_000, gainDB: 4, q: 1, sampleRate: rate)
        XCTAssertEqual(Decibels.fromLinear(peak.magnitude(at: 3_000, sampleRate: rate)), 4, accuracy: 0.05)
        XCTAssertEqual(Decibels.fromLinear(peak.magnitude(at: 100, sampleRate: rate)), 0, accuracy: 0.2)
    }

    func testCurvesDoWhatTheirNamesSay() {
        func db(_ curve: Equalizer.Curve, _ f: Double, strength: Double = 1) -> Double {
            Equalizer.responseDB(Equalizer.sections(Equalizer.bands(curve, strength: strength), sampleRate: rate), at: f, sampleRate: rate)
        }
        XCTAssertGreaterThan(db(.bassBoost, 60), 5)
        XCTAssertLessThan(abs(db(.bassBoost, 5_000)), 0.5)
        XCTAssertGreaterThan(db(.bassBoost, 60, strength: 2), db(.bassBoost, 60) + 4)
        XCTAssertGreaterThan(db(.trebleBoost, 12_000), 5)
        XCTAssertLessThan(abs(db(.trebleBoost, 100)), 0.5)
        XCTAssertLessThan(db(.voiceClarity, 30), -6, "rumble is cut")
        XCTAssertGreaterThan(db(.voiceClarity, 3_000), 3)
        XCTAssertLessThan(db(.smallSpeakers, 40), -6, "bass a small speaker can't play is cut")
        XCTAssertGreaterThan(db(.smallSpeakers, 300), 2)
        XCTAssertLessThan(db(.reduceHarshness, 3_500), -3)
        XCTAssertLessThan(abs(db(.reduceHarshness, 200)), 0.5)
        let custom = Equalizer.sections(Equalizer.bands(.custom, bass: 6, mid: 0, treble: -20), sampleRate: rate)
        XCTAssertEqual(custom.count, 2, "a flat middle adds no filter")
        XCTAssertEqual(Equalizer.responseDB(custom, at: 20_000, sampleRate: rate), -12, accuracy: 1, "clamped to −12 dB")
        XCTAssertGreaterThan(Equalizer.maxBoostDB(Equalizer.sections(Equalizer.bands(.bassBoost), sampleRate: rate), sampleRate: rate), 6)
    }

    func testFilteringASineChangesItsLevel() {
        var chain = BiquadChain(Equalizer.sections(Equalizer.bands(.bassBoost), sampleRate: rate))
        var bass = TestAudio.sine(60, amplitude: 0.1, seconds: 1, rate: rate)
        chain.process(&bass)
        let tail = Array(bass[24_000...])
        let peak = tail.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(Decibels.fromLinear(Double(peak) / 0.1), 5)
        XCTAssertEqual(Equalizer.describe(Equalizer.bands(.bassBoost)), "+7.0 dB below 110 Hz, −1.5 dB at 300 Hz")
        XCTAssertEqual(Equalizer.describe(Equalizer.bands(.voiceClarity)), "below 80 Hz cut, −3.0 dB at 250 Hz, +4.0 dB at 3 kHz, +2.0 dB above 10 kHz")
    }
}

final class ReverseAndPitchTests: XCTestCase {
    func testChunksCoverTheWholeLengthFromTheEnd() {
        let chunks = ReversePlan.chunks(duration: 5, chunkSeconds: 2)
        XCTAssertEqual(chunks.map(\.start), [4, 2, 0])
        XCTAssertEqual(chunks.map(\.end), [5, 4, 2])
        XCTAssertEqual(ReversePlan.chunks(duration: 4, chunkSeconds: 2).count, 2)
        XCTAssertTrue(ReversePlan.chunks(duration: 0, chunkSeconds: 2).isEmpty)
        XCTAssertEqual(ReversePlan.framesPerChunk(frameBytes: 1920 * 1080 * 3 / 2), 172)
        XCTAssertEqual(ReversePlan.framesPerChunk(frameBytes: 3840 * 2160 * 4 * 8), ReversePlan.minChunkFrames)
        XCTAssertEqual(ReversePlan.framesPerChunk(frameBytes: 100), ReversePlan.maxChunkFrames)
    }

    func testReversedTimesKeepEachFramesDuration() {
        // Frames at 0, 1, 3 in a 4-second clip: durations 1, 2, 1.
        XCTAssertEqual(ReversePlan.reversedTimes([0, 1, 3], following: 4, total: 4), [0, 1, 3])
        // The last frame comes first; uneven frames keep their lengths in reverse.
        XCTAssertEqual(ReversePlan.reversedTimes([0, 0.5, 2], following: 4, total: 4), [0, 2, 3.5])
        // A later chunk (frames 2 and 3 of 0…4, next chunk starts at 4): the first written lands at 0.
        let later = ReversePlan.reversedTimes([2, 3], following: 4, total: 4)
        let earlier = ReversePlan.reversedTimes([0, 1], following: 2, total: 4)
        XCTAssertEqual(later + earlier, [0, 1, 2, 3])
    }

    func testAudioBlocksAndReversal() {
        XCTAssertEqual(ReversePlan.blocks(total: 10, size: 4), [6..<10, 2..<6, 0..<2])
        XCTAssertEqual(ReversePlan.blocks(total: 0, size: 4), [])
        // Two channels, three frames: (1, 10), (2, 20), (3, 30).
        XCTAssertEqual(ReversePlan.reversedChannels([1, 10, 2, 20, 3, 30], channels: 2), [[3, 2, 1], [30, 20, 10]])
        XCTAssertEqual(ReversePlan.reversedChannels([1, 2, 3], channels: 1), [[3, 2, 1]])
    }

    func testPitchAmounts() {
        XCTAssertEqual(PitchShift.cents(semitones: -2, cents: 30), -170)
        XCTAssertEqual(PitchShift.ratio(cents: 1_200), 2, accuracy: 1e-12)
        XCTAssertEqual(PitchShift.ratio(cents: -1_200), 0.5, accuracy: 1e-12)
        XCTAssertEqual(PitchShift.ratio(cents: 700), 1.4983, accuracy: 1e-4)
        XCTAssertEqual(PitchShift.describe(cents: 200), "up 2 semitones")
        XCTAssertEqual(PitchShift.describe(cents: -1_200), "down an octave")
        XCTAssertEqual(PitchShift.describe(cents: 130), "up 1 semitone and 30 cents")
        XCTAssertEqual(PitchShift.describe(cents: -5), "down 5 cents")
        XCTAssertEqual(PitchShift.describe(cents: 0), "unchanged")
    }
}

final class AudiogramAndSlideshowTests: XCTestCase {
    func testEnvelopeHasOneLevelPerFrameAndFollowsTheSound() {
        let rate = 16_000.0
        var envelope = WaveformEnvelope(sampleRate: rate, frameRate: 30, slices: 8)
        // 1 s of loud tone, 1 s of silence, 0.5 s of a quieter tone, fed in odd-sized blocks.
        let signal = TestAudio.sine(220, amplitude: 0.8, seconds: 1, rate: rate)
            + [Float](repeating: 0, count: Int(rate))
            + TestAudio.sine(220, amplitude: 0.1, seconds: 0.5, rate: rate)
        var i = 0
        while i < signal.count {
            let n = min(777, signal.count - i)
            envelope.process(Array(signal[i..<(i + n)]))
            i += n
        }
        envelope.finish()
        XCTAssertEqual(envelope.frameCount, 75)
        XCTAssertEqual(envelope.level(at: 15), 1, accuracy: 0.02, "the loudest part fills the picture")
        XCTAssertLessThan(envelope.level(at: 55), 0.05, "silence falls away")
        let quiet = envelope.level(at: 70)
        XCTAssertGreaterThan(quiet, 0.4, "a quieter voice still moves it")
        XCTAssertLessThan(quiet, 0.9)
        XCTAssertEqual(envelope.shapes[15].count, 8)
        XCTAssertGreaterThan(envelope.shapes[15].min() ?? 0, 0.8)
        XCTAssertEqual(envelope.level(at: -1), 0)
        XCTAssertEqual(envelope.level(at: 500), 0)
        // Release: one frame after the tone stops it hasn't dropped to nothing yet.
        XCTAssertGreaterThan(envelope.level(at: 30), 0.5)
    }

    func testBarsPulseFromTheMiddle() {
        var envelope = WaveformEnvelope(sampleRate: 300, frameRate: 30, slices: 4, release: 0)
        // Ten frames of silence, then loud.
        envelope.process([Float](repeating: 0, count: 100) + [Float](repeating: 0.9, count: 30))
        envelope.finish()
        let bars = envelope.bars(at: 10, count: 7)
        XCTAssertEqual(bars.count, 7)
        XCTAssertGreaterThan(bars[3], 0.9, "the middle bar is now")
        XCTAssertEqual(bars[0], 0, "the outer bars are the moments before")
        XCTAssertEqual(bars[6], 0)
        XCTAssertEqual(WaveformEnvelope.variation(3, count: 7), 1, accuracy: 0.1)
        XCTAssertGreaterThanOrEqual(WaveformEnvelope.variation(0, count: 7), 0.55)
        XCTAssertEqual(WaveformEnvelope.mapped(1, floorDB: -50), 1)
        XCTAssertEqual(WaveformEnvelope.mapped(0.01, floorDB: -50), 0.2, accuracy: 0.001)
        XCTAssertEqual(WaveformEnvelope.mapped(0.001, floorDB: -50), 0, "below the floor is flat")
        XCTAssertEqual(WaveformEnvelope.mapped(0, floorDB: -50), 0)
    }

    func testSlideshowTimelineFadesAtEachChange() {
        let timeline = SlideshowTimeline(count: 3, secondsPerPhoto: 3, crossfade: 1)
        XCTAssertEqual(timeline.duration, 9)
        XCTAssertEqual(timeline.frameCount(fps: 30), 270)
        XCTAssertEqual(timeline.moment(at: 1), .init(index: 0, next: nil, mix: 0))
        XCTAssertEqual(timeline.moment(at: 2.5), .init(index: 0, next: nil, mix: 0))
        XCTAssertEqual(timeline.moment(at: 2.75), .init(index: 0, next: 1, mix: 0.25))
        XCTAssertEqual(timeline.moment(at: 3), .init(index: 0, next: 1, mix: 0.5))
        XCTAssertEqual(timeline.moment(at: 3.25), .init(index: 0, next: 1, mix: 0.75))
        XCTAssertEqual(timeline.moment(at: 4), .init(index: 1, next: nil, mix: 0))
        XCTAssertEqual(timeline.moment(at: 8.9), .init(index: 2, next: nil, mix: 0), "no fade after the last photo")
        XCTAssertEqual(timeline.moment(at: 99).index, 2)
        // Progress runs through each photo's whole time on screen.
        XCTAssertEqual(timeline.progress(of: 0, at: 0), 0)
        XCTAssertEqual(timeline.progress(of: 0, at: 3.5), 1)
        XCTAssertEqual(timeline.progress(of: 1, at: 2.5), 0)
        XCTAssertEqual(timeline.progress(of: 1, at: 4.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(timeline.progress(of: 2, at: 9), 1)

        let cut = SlideshowTimeline(count: 2, secondsPerPhoto: 2, crossfade: 0)
        XCTAssertNil(cut.moment(at: 1.99).next)
        XCTAssertEqual(cut.moment(at: 2.01).index, 1)
        XCTAssertEqual(SlideshowTimeline(count: 2, secondsPerPhoto: 1, crossfade: 5).fade, 0.9, accuracy: 1e-9, "a fade never takes the whole photo")
        XCTAssertEqual(SlideshowTimeline(count: 1, secondsPerPhoto: 4, crossfade: 1).fade, 0)
    }

    func testKenBurnsZoomsAndDriftsWithinTheFrame() {
        let start = KenBurns.motion(index: 0, progress: 0), end = KenBurns.motion(index: 0, progress: 1)
        XCTAssertEqual(start.scale, 1)
        XCTAssertEqual(end.scale, 1 + KenBurns.amount, accuracy: 1e-9)
        XCTAssertEqual(KenBurns.motion(index: 1, progress: 0).scale, 1 + KenBurns.amount, accuracy: 1e-9, "odd photos zoom out")
        XCTAssertEqual(KenBurns.motion(index: 1, progress: 1).scale, 1)
        for index in 0..<8 {
            for p in stride(from: 0.0, through: 1, by: 0.25) {
                let m = KenBurns.motion(index: index, progress: p)
                XCTAssertLessThanOrEqual(abs(m.dx), 1)
                XCTAssertLessThanOrEqual(abs(m.dy), 1)
                XCTAssertGreaterThanOrEqual(m.scale, 1)
            }
        }
        XCTAssertEqual(KenBurns.motion(index: 2, progress: 0.5).dx, 0, accuracy: 1e-9, "centred halfway")
    }
}
