import AppKit
import AVFoundation
import Foundation
import FitCore
@testable import FitTools
import XCTest

/// Audio batch B: Edit Audio Tags, Ringtone Maker, Text to Speech, Make Audiobook.
final class AudioBatchBTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Fixtures

    /// Silent MPEG-1 Layer III frames (128 kbps, 44.1 kHz), with an ID3v2.3 title.
    func mp3(name: String = "01 - Old Song.mp3", seconds: Double = 3) throws -> URL {
        var frame = Data([0xFF, 0xFB, 0x90, 0x00])
        frame.append(Data(count: 413))
        var tag = ID3Tag()
        var changes = AudioTagChanges()
        changes.title = "Old Title"
        tag.apply(changes)
        var data = tag.encoded(padding: 64)
        for _ in 0..<Int(seconds * 44_100 / 1152) { data.append(frame) }
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    /// An AAC .m4a with a sine tone.
    func m4a(name: String = "tone.m4a", seconds: Double = 3) throws -> URL {
        let url = dir.appendingPathComponent(name)
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            let frames = AVAudioFrameCount(seconds * 44_100)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
            buffer.frameLength = frames
            for i in 0..<Int(frames) { buffer.floatChannelData![0][i] = Float(sin(2 * .pi * 330 * Double(i) / 44_100) * 0.3) }
            try file.write(from: buffer)
        }
        return url
    }

    /// Mostly quiet, with a loud stretch from `loudFrom` to `loudTo` seconds.
    func song(seconds: Double = 60, loudFrom: Double = 30, loudTo: Double = 42) throws -> URL {
        let url = dir.appendingPathComponent("song.wav")
        let rate = 22_050.0
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            ])
            let frames = AVAudioFrameCount(seconds * rate)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
            buffer.frameLength = frames
            for i in 0..<Int(frames) {
                let t = Double(i) / rate
                let level = (t >= loudFrom && t < loudTo) ? 0.8 : 0.03
                buffer.floatChannelData![0][i] = Float(sin(2 * .pi * 440 * t) * level)
            }
            try file.write(from: buffer)
        }
        return url
    }

    func chapters(_ url: URL) async throws -> [(title: String, start: Double)] {
        let asset = AVURLAsset(url: url)
        let locales = try await asset.load(.availableChapterLocales)
        var groups = try await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: locales.map(\.identifier) + ["und"])
        if groups.isEmpty, let locale = locales.first {
            groups = try await asset.loadChapterMetadataGroups(withTitleLocale: locale, containingItemsWithCommonKeys: [])
        }
        var out: [(title: String, start: Double)] = []
        for group in groups {
            let item = group.items.first { $0.commonKey == .commonKeyTitle }
            let title = (try? await item?.load(.stringValue)) ?? nil
            out.append((title: title ?? "", start: group.timeRange.start.seconds))
        }
        return out
    }

    func commonText(_ url: URL, _ key: AVMetadataKey) async throws -> String? {
        let items = try await AVURLAsset(url: url).load(.commonMetadata)
        guard let item = items.first(where: { $0.commonKey == key }) else { return nil }
        return try await item.load(.stringValue)
    }

    func requireVoices() throws {
        if AVSpeechSynthesisVoice.speechVoices().isEmpty { throw XCTSkip("This Mac has no speech voices.") }
    }

    // MARK: Edit Audio Tags

    func testEditMP3TagsKeepsTheAudioAndReadsBack() async throws {
        let input = try mp3()
        let cover = try Fixtures.image(in: dir, name: "cover.png", width: 300, height: 300)
        let outcomes = try await runTool("edit-audio-tags", [input], into: dir,
                                         set: ["artist=\"Ann Example\"", "album=\"Café Songs\"", "year=\"2024\"",
                                               "titleFromFileName=true", "trackFromFileName=true", "artwork=\"\(cover.path)\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let out = report.saved[0]
        XCTAssertEqual(out.pathExtension, "mp3")
        let tags = ID3Tag.tags(ofMP3: try Data(contentsOf: out))
        XCTAssertEqual(tags.title, "Old Song")
        XCTAssertEqual(tags.artist, "Ann Example")
        XCTAssertEqual(tags.album, "Café Songs")
        XCTAssertEqual(tags.year, "2024")
        XCTAssertEqual(tags.track, 1)
        XCTAssertEqual(tags.artwork?.mimeType, "image/png")
        // Apple's reader sees them too, and the audio is the same length.
        let title = try await commonText(out, .commonKeyTitle)
        XCTAssertEqual(title, "Old Song")
        let artist = try await commonText(out, .commonKeyArtist)
        XCTAssertEqual(artist, "Ann Example")
        let before = try await AVFixtures.duration(input), after = try await AVFixtures.duration(out)
        XCTAssertEqual(before, after, accuracy: 0.2)
    }

    func testEditM4ATagsAndRemoveCover() async throws {
        let input = try m4a()
        let outcomes = try await runTool("edit-audio-tags", [input], into: dir, set: ["title=\"New Name\"", "track=\"3/12\"", "genre=\"Jazz\""])
        let out = try XCTUnwrap(outcomes.first?.report, "\(outcomes)").saved[0]
        let tags = try MP4File(contentsOf: out).tags
        XCTAssertEqual(tags.title, "New Name")
        XCTAssertEqual(tags.track, 3)
        XCTAssertEqual(tags.trackTotal, 12)
        XCTAssertEqual(tags.genre, "Jazz")
        let title = try await commonText(out, .commonKeyTitle)
        XCTAssertEqual(title, "New Name")
        let d = try await AVFixtures.duration(out)
        XCTAssertEqual(d, 3, accuracy: 0.2)
    }

    func testEmptyFieldsShowTheTagsAndOtherFormatsAreSkipped() async throws {
        let input = try mp3()
        let shown = try await runTool("edit-audio-tags", [input], into: dir)
        let report = try XCTUnwrap(shown.first?.report, "\(shown)")
        XCTAssertTrue(report.saved.isEmpty)
        XCTAssertTrue(report.text?.contains("Title: Old Title") ?? false, report.text ?? "")
        let wav = try AVFixtures.wav(in: dir)
        let skipped = try await runTool("edit-audio-tags", [wav], into: dir, set: ["title=\"x\""])
        XCTAssertTrue(skipped.first?.isSkipped ?? false, "\(skipped)")
        let bad = try await runTool("edit-audio-tags", [input], into: dir, set: ["year=\"last year\""])
        XCTAssertNotNil(bad.first?.failure, "\(bad)")
    }

    // MARK: Ringtone Maker

    func testRingtoneFindsTheLoudPartAndFades() async throws {
        let input = try song()
        let outcomes = try await runTool("ringtone-maker", [input], into: dir, set: ["seconds=10"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let out = report.saved[0]
        XCTAssertEqual(out.pathExtension, "m4r")
        XCTAssertEqual(try MP4File(contentsOf: out).duration, 10, accuracy: 0.3)
        XCTAssertTrue(report.notes.first?.contains("from 0:3") ?? false, "\(report.notes)")
        XCTAssertEqual(try MP4File(contentsOf: out).tags.title, "song")
    }

    func testRingtoneFromATypedStartIsClampedAndChecked() async throws {
        let input = try song(seconds: 20)
        let outcomes = try await runTool("ringtone-maker", [input], into: dir, set: ["start=\"0:15\"", "seconds=10"])
        let out = try XCTUnwrap(outcomes.first?.report, "\(outcomes)").saved[0]
        // Only 5 seconds are left after 0:15, so the section moves back to fit 10.
        XCTAssertEqual(try MP4File(contentsOf: out).duration, 10, accuracy: 0.3)
        let late = try await runTool("ringtone-maker", [input], into: dir, set: ["start=\"1:00\""])
        XCTAssertNotNil(late.first?.failure, "\(late)")
        let long = try await runTool("ringtone-maker", [input], into: dir, set: ["seconds=45"])
        XCTAssertNotNil(long.first?.failure, "\(long)")
    }

    // MARK: Make Audiobook

    func testAudiobookFromRecordingsHasReadableChapters() async throws {
        let a = try AVFixtures.wav(in: dir, name: "01 Opening.wav", seconds: 3)
        let b = try m4a(name: "02 The Middle.m4a", seconds: 2)
        let outcomes = try await runTool("make-audiobook", [a, b], into: dir, set: ["title=\"My Book\"", "author=\"A. Writer\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let out = report.saved[0]
        XCTAssertEqual(out.lastPathComponent, "My Book.m4b")
        let found = try await chapters(out)
        XCTAssertEqual(found.map { $0.title }, ["Opening", "The Middle"])
        XCTAssertEqual(found.first?.start ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(found.last?.start ?? -1, 3, accuracy: 0.2)
        let file = try MP4File(contentsOf: out)
        XCTAssertEqual(file.majorBrand, "M4B ")
        XCTAssertEqual(file.tags.title, "My Book")
        XCTAssertEqual(file.tags.artist, "A. Writer")
        let d = try await AVFixtures.duration(out)
        XCTAssertEqual(d, 5, accuracy: 0.3)
    }

    func testAudiobookRejectsOtherFiles() async throws {
        let a = try AVFixtures.wav(in: dir, seconds: 1)
        let csv = dir.appendingPathComponent("list.csv")
        try Data("a,b".utf8).write(to: csv)
        let outcomes = try await runTool("make-audiobook", [a, csv], into: dir)
        XCTAssertNotNil(outcomes.first?.failure, "\(outcomes)")
    }

    // MARK: Speech

    static let story = """
    # The Lighthouse

    ## Chapter One

    The keeper climbed the stairs. The lamp was cold, and the sea was loud below.

    ## Chapter Two

    By morning the ships had all come home.
    """

    func testTextToSpeechWritesAnM4AWithChapters() async throws {
        try requireVoices()
        let input = dir.appendingPathComponent("story.md")
        try Data(Self.story.utf8).write(to: input)
        let outcomes = try await runTool("text-to-speech", [input], into: dir, set: ["speed=1.2"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let out = report.saved[0]
        XCTAssertEqual(out.lastPathComponent, "story.m4a")
        let d = try await AVFixtures.duration(out)
        XCTAssertGreaterThan(d, 2)
        let found = try await chapters(out)
        XCTAssertEqual(found.map { $0.title }, ["Chapter One", "Chapter Two"])
        XCTAssertEqual(try MP4File(contentsOf: out).tags.title, "The Lighthouse")
    }

    func testPlainTextBecomesChapters() throws {
        let input = dir.appendingPathComponent("plain.txt")
        try Data("Opening words.\n\nChapter 1\n\nOne.\n\nChapter 2\n\nTwo.".utf8).write(to: input)
        let doc = try DocumentReader.read(input)
        XCTAssertEqual(doc.chapters.map { $0.title }, ["Introduction", "Chapter 1", "Chapter 2"])
    }

    func testRichTextHeadingsComeFromFontSize() throws {
        let text = NSMutableAttributedString()
        func add(_ s: String, _ size: CGFloat) {
            text.append(NSAttributedString(string: s + "\n", attributes: [.font: NSFont.systemFont(ofSize: size)]))
        }
        add("Part One", 24)
        add("Body text that goes on for a while, as body text does.", 12)
        add("Part Two", 24)
        add("Final words, also in the body size.", 12)
        let data = try text.data(from: NSRange(location: 0, length: text.length),
                                 documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let url = dir.appendingPathComponent("notes.rtf")
        try data.write(to: url)
        let doc = try DocumentReader.read(url)
        XCTAssertEqual(doc.chapters.map { $0.title }, ["Part One", "Part Two"])
        XCTAssertEqual(doc.chapters.last?.text, "Final words, also in the body size.")
    }

    func testAudiobookMixesSpeechAndRecordings() async throws {
        try requireVoices()
        let doc = dir.appendingPathComponent("a story.md")
        try Data("# One\n\nHello there.\n\n# Two\n\nGoodbye now.".utf8).write(to: doc)
        let tone = try AVFixtures.wav(in: dir, name: "Interlude.wav", seconds: 2)
        let outcomes = try await runTool("make-audiobook", [doc, tone], into: dir, set: ["title=\"Mixed\""])
        let out = try XCTUnwrap(outcomes.first?.report, "\(outcomes)").saved[0]
        let found = try await chapters(out)
        XCTAssertEqual(found.map { $0.title }, ["One", "Two", "Interlude"])
        XCTAssertTrue(zip(found, found.dropFirst()).allSatisfy { $0.start < $1.start })
    }

    func testSpeechSkipsNonDocumentsAndExplainsUnknownVoices() async throws {
        let csv = dir.appendingPathComponent("data.csv")
        try Data("a,b".utf8).write(to: csv)
        let skipped = try await runTool("text-to-speech", [csv], into: dir)
        XCTAssertTrue(skipped.first?.isSkipped ?? false, "\(skipped)")
        try requireVoices()
        let txt = dir.appendingPathComponent("note.txt")
        try Data("Hello.".utf8).write(to: txt)
        let failed = try await runTool("text-to-speech", [txt], into: dir, set: ["voice=\"No Such Voice 123\""])
        let failure = try XCTUnwrap(failed.first?.failure, "\(failed)")
        XCTAssertTrue(failure.message.contains("No Such Voice 123"), failure.message)
    }
}
