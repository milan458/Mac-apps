import AVFoundation
import Foundation
import FitCore
import FitTools
import Speech
import XCTest

/// Launch batch B: Compress Audio, Merge Audio, Transcribe, Convert Subtitles, Shift Subtitle Timing.
final class AudioSubtitleToolsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    static let srt = """
    1
    00:00:01,000 --> 00:00:03,000
    First line

    2
    00:00:10,000 --> 00:00:12,500
    <i>Second</i> line

    3
    00:01:40,000 --> 00:01:42,000
    Third & last

    """

    static let vtt = """
    WEBVTT

    NOTE kept when retimed

    a
    00:00:01.000 --> 00:00:03.000 line:0
    Hello

    00:00:05.000 --> 00:00:06.000
    World

    """

    @discardableResult
    private func file(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func subtitles(_ url: URL) throws -> SubtitleDocument {
        try SubtitleDocument.read(url)
    }

    private func channels(_ url: URL) throws -> Int {
        Int(try AVAudioFile(forReading: url).fileFormat.channelCount)
    }

    // MARK: Convert Subtitles

    func testConvertSRTToVTT() async throws {
        let input = try file("movie.srt", Self.srt)
        let outcomes = try await runTool("convert-subtitles", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["movie.vtt"])
        let text = try String(contentsOf: report.saved[0], encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nFirst line\n"), text)
        XCTAssertTrue(text.contains("Third &amp; last"))
        let doc = try subtitles(report.saved[0])
        XCTAssertEqual(doc.format, .vtt)
        XCTAssertEqual(doc.cues.map(\.start), [1, 10, 100])
    }

    func testConvertVTTToSRTAndPlainText() async throws {
        let input = try file("talk.vtt", Self.vtt)
        let outcomes = try await runTool("convert-subtitles", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "srt")
        XCTAssertEqual(try String(contentsOf: report.saved[0], encoding: .utf8),
                       "1\n00:00:01,000 --> 00:00:03,000\nHello\n\n2\n00:00:05,000 --> 00:00:06,000\nWorld\n")
        XCTAssertTrue(report.notes.contains { $0.contains("SRT can't hold") }, "\(report.notes)")

        let plain = try await runTool("convert-subtitles", [input], into: dir, preset: "Plain text")
        let textReport = try XCTUnwrap(plain.first?.report, "\(plain)")
        XCTAssertEqual(textReport.saved[0].pathExtension, "txt")
        XCTAssertEqual(try String(contentsOf: textReport.saved[0], encoding: .utf8), "Hello\nWorld\n")
    }

    func testConvertSubtitlesSkipsOtherFilesAndSameFormat() async throws {
        let notes = try file("notes.txt", "Just some notes")
        let other = try await runTool("convert-subtitles", [notes], into: dir)
        let reason = try XCTUnwrap(other.first?.skipReason, "\(other)")
        XCTAssertTrue(reason.contains(".srt"), reason)

        let srt = try file("movie.srt", Self.srt)
        let same = try await runTool("convert-subtitles", [srt], into: dir, set: ["format=srt"])
        XCTAssertTrue(same.first?.isSkipped ?? false, "\(same)")

        let broken = try file("broken.srt", "this has no times at all")
        let failed = try await runTool("convert-subtitles", [broken], into: dir)
        let failure = try XCTUnwrap(failed.first?.failure, "\(failed)")
        XCTAssertTrue(failure.message.contains("broken.srt"), failure.message)
    }

    // MARK: Shift Subtitle Timing

    func testShiftLater() async throws {
        let input = try file("movie.srt", Self.srt)
        let outcomes = try await runTool("shift-subtitles", [input], into: dir, set: ["offset=+1.5 s"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].lastPathComponent, "movie-shifted.srt")
        let doc = try subtitles(report.saved[0])
        XCTAssertEqual(doc.cues.map(\.start), [2.5, 11.5, 101.5])
        XCTAssertEqual(doc.cues[1].text, "<i>Second</i> line")
        XCTAssertEqual(report.detail, "Moved 1.5 s later")
    }

    func testShiftEarlierFromCueKeepsVTTExtras() async throws {
        let input = try file("talk.vtt", Self.vtt)
        let outcomes = try await runTool("shift-subtitles", [input], into: dir, set: ["offset=-00:00:02,000", "fromCue=2"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "vtt")
        let text = try String(contentsOf: report.saved[0], encoding: .utf8)
        XCTAssertTrue(text.contains("NOTE kept when retimed"))
        XCTAssertTrue(text.contains("a\n00:00:01.000 --> 00:00:03.000 line:0\nHello"), text)
        XCTAssertTrue(text.contains("00:00:03.000 --> 00:00:04.000\nWorld"), text)
    }

    func testShiftEarlierRemovesCuesBeforeStart() async throws {
        let input = try file("movie.srt", Self.srt)
        let outcomes = try await runTool("shift-subtitles", [input], into: dir, set: ["offset=-5 s"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(try subtitles(report.saved[0]).cues.map(\.start), [5, 95])
        XCTAssertTrue(report.notes.contains { $0.contains("removed") }, "\(report.notes)")
    }

    func testSyncWithTwoPoints() async throws {
        let input = try file("movie.srt", Self.srt)
        // Cue 1 belongs at 2 s and cue 3 (the last) at 200 s: everything stretches ×2 around them.
        let outcomes = try await runTool("shift-subtitles", [input], into: dir,
                                         set: ["mode=sync", "firstCue=1", "firstTime=00:00:02,000", "lastTime=00:03:20,000"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].lastPathComponent, "movie-synced.srt")
        let cues = try subtitles(report.saved[0]).cues
        XCTAssertEqual(cues[0].start, 2, accuracy: 0.001)
        XCTAssertEqual(cues[1].start, 20, accuracy: 0.001)
        XCTAssertEqual(cues[1].end, 25, accuracy: 0.001)
        XCTAssertEqual(cues[2].start, 200, accuracy: 0.001)
    }

    func testFrameRateFix() async throws {
        let input = try file("movie.srt", Self.srt)
        let outcomes = try await runTool("shift-subtitles", [input], into: dir, preset: "25 to 23.976 fps")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let cues = try subtitles(report.saved[0]).cues
        XCTAssertEqual(cues[2].start, 100 * 25 / 23.976, accuracy: 0.001)
    }

    func testShiftExplainsMissingOrBadInput() async throws {
        let input = try file("movie.srt", Self.srt)
        let missing = try await runTool("shift-subtitles", [input], into: dir)
        let failure = try XCTUnwrap(missing.first?.failure, "\(missing)")
        XCTAssertTrue(failure.message.contains("how far"), failure.message)

        let badCue = try await runTool("shift-subtitles", [input], into: dir, set: ["offset=+1 s", "fromCue=9"])
        XCTAssertTrue(try XCTUnwrap(badCue.first?.failure, "\(badCue)").message.contains("has 3"))

        let zero = try await runTool("shift-subtitles", [input], into: dir, set: ["offset=+0 s"])
        XCTAssertTrue(zero.first?.isSkipped ?? false, "\(zero)")
    }

    // MARK: Compress Audio

    func testCompressAudioVoiceIsMonoAndSmaller() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("compress-audio", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].lastPathComponent, "tone-compressed.m4a")
        XCTAssertLessThan(report.outputBytes, report.inputBytes / 5)
        XCTAssertEqual(try channels(report.saved[0]), 1)
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 3, accuracy: 0.15)
        XCTAssertTrue(report.detail?.hasPrefix("AAC") ?? false, "\(String(describing: report.detail))")
    }

    func testCompressAudioMusicKeepsStereo() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("compress-audio", [input], into: dir, preset: "Music")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(try channels(report.saved[0]), 2)
    }

    func testCompressAudioFitsUnderTarget() async throws {
        let input = try AVFixtures.wav(in: dir, name: "long.wav", seconds: 20)
        let outcomes = try await runTool("compress-audio", [input], into: dir, set: ["profile=music", "fitUnder=150KB"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThanOrEqual(report.outputBytes, 150_000, "notes: \(report.notes), \(String(describing: report.detail))")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 20, accuracy: 0.2)
    }

    func testCompressAudioSkipsWhenAlreadyUnderTarget() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("compress-audio", [input], into: dir, set: ["fitUnder=10MB"])
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    // MARK: Merge Audio

    func testMergeAudioBackToBackGapAndCrossfade() async throws {
        let a = try AVFixtures.wav(in: dir, name: "a.wav", seconds: 3)
        let b = try AVFixtures.wav(in: dir, name: "b.wav", seconds: 2)
        let cases: [([String], Double)] = [
            ([], 5),
            (["transition=gap", "seconds=1"], 6),
            (["transition=crossfade", "seconds=1"], 4),
        ]
        for (assignments, expected) in cases {
            let outcomes = try await runTool("merge-audio", [a, b], into: dir, set: assignments)
            let report = try XCTUnwrap(outcomes.first?.report, "\(assignments): \(outcomes)")
            XCTAssertEqual(report.saved.count, 1)
            XCTAssertEqual(report.saved[0].pathExtension, "m4a")
            let d = try await AVFixtures.duration(report.saved[0])
            XCTAssertEqual(d, expected, accuracy: 0.2, "\(assignments)")
        }
    }

    func testMergeAudioNamesAndNeedsTwoFiles() async throws {
        let a = try AVFixtures.wav(in: dir, name: "a.wav", seconds: 1)
        let b = try AVFixtures.wav(in: dir, name: "b.wav", seconds: 1)
        let named = try await runTool("merge-audio", [a, b], into: dir, set: ["outputName=Episode 1"])
        XCTAssertEqual(try XCTUnwrap(named.first?.report, "\(named)").saved[0].lastPathComponent, "Episode 1.m4a")
        let single = try await runTool("merge-audio", [a], into: dir)
        XCTAssertTrue(single.first?.isSkipped ?? false, "\(single)")
    }

    // MARK: Transcribe

    func testTranscribeNeedsAnOutput() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("transcribe", [input], into: dir, set: ["txt=false", "srt=false", "vtt=false"])
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("at least one"), failure.message)
    }

    /// Test runners have no speech-recognition usage description (and CI Macs no speech model), so
    /// Transcribe must fail with a plain reason instead of crashing. Real recognition is checked in the app.
    func testTranscribeFailsClearlyWhereSpeechIsUnavailable() async throws {
        // A runner that declares speech use but isn't authorised would show a permission prompt
        // nobody can answer on CI; don't wait on it.
        if Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil
            && SFSpeechRecognizer.authorizationStatus() != .authorized {
            throw XCTSkip("Speech recognition would ask for permission here (status \(SFSpeechRecognizer.authorizationStatus().rawValue)).")
        }
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("transcribe", [input], into: dir)
        guard let outcome = outcomes.first else { return XCTFail("no outcome") }
        switch outcome {
        case .failed(let failure):
            XCTAssertFalse(failure.message.isEmpty)
            XCTAssertNotNil(failure.suggestion, failure.message)
        case .skipped(let reason):
            XCTAssertTrue(reason.contains("No speech"), reason) // a sine tone has no words
        case .done(let report):
            XCTAssertFalse(report.saved.isEmpty)
        case .cancelled:
            XCTFail("cancelled")
        }
        if case .failed = outcome { throw XCTSkip("Speech recognition isn't available here: \(outcome.failure?.message ?? "")") }
    }
}
