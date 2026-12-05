import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import XCTest

/// 1.1 video batch B: GIF to Video, Fix Audio Sync, Loop Video, Extract Subtitles and Translate
/// Subtitles. Every input is generated here; tests that need the video encoder skip on machines
/// without one.
final class VideoBatchBTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        TranslationHosting.translator = nil
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    /// An animated GIF of flat-coloured frames with these delays (seconds).
    private func gif(named name: String = "anim.gif", width: Int = 40, height: Int = 30, delays: [Double]) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, delays.count, nil))
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for (i, delay) in delays.enumerated() {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.setFillColor(CGColor(red: CGFloat(i % 2), green: 0.4, blue: CGFloat((i + 1) % 2), alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let image = try XCTUnwrap(ctx.makeImage())
            CGImageDestinationAddImage(dest, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    /// The report of a single-file run, or a skip when this machine can't encode video.
    private func encoded(_ outcomes: [ItemOutcome]) throws -> ItemReport {
        if let failure = outcomes.first?.failure,
           failure.message.contains("Encoding failed") || failure.message.contains("encoder") || failure.message.contains("Couldn't start writing") {
            throw XCTSkip("Video encoding isn't available on this machine: \(failure.message)")
        }
        return try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
    }

    private func track(_ url: URL, _ type: AVMediaType) async throws -> AVAssetTrack {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: type)
        return try XCTUnwrap(tracks.first, "no \(type.rawValue) track in \(url.lastPathComponent)")
    }

    // MARK: GIF to Video

    func testGIFToVideoKeepsEachFrameDelay() async throws {
        let input = try gif(delays: [0.1, 0.2, 0.1, 0.3])
        let report = try encoded(try await runTool("gif-to-video", [input], into: dir))
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["anim.mp4"])
        let seconds = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(seconds, 0.7, accuracy: 0.05, "notes: \(report.notes)")
        let video = try await track(report.saved[0], .video)
        let size = try await video.load(.naturalSize)
        XCTAssertEqual(size.width, 320, "a 40 px GIF is enlarged 8×")
        XCTAssertEqual(size.height, 240)
        XCTAssertTrue(report.notes.contains { $0.hasPrefix("4 frames") }, "\(report.notes)")
    }

    func testGIFToVideoRepeatsInsideTheVideo() async throws {
        let input = try gif(delays: [0.1, 0.1, 0.1, 0.1, 0.1])
        let report = try encoded(try await runTool("gif-to-video", [input], into: dir, set: ["loops=3", "container=\"mov\""]))
        XCTAssertEqual(report.saved.first?.pathExtension, "mov")
        let seconds = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(seconds, 1.5, accuracy: 0.05)
    }

    func testGIFToVideoSkipsStillImages() async throws {
        let still = try gif(named: "still.gif", delays: [0.1])
        let outcomes = try await runTool("gif-to-video", [still], into: dir)
        XCTAssertNotNil(outcomes.first?.skipReason, "\(outcomes)")
        let jpeg = try Fixtures.image(in: dir, name: "photo.jpg", width: 64, height: 48)
        let other = try await runTool("gif-to-video", [jpeg], into: dir)
        XCTAssertNotNil(other.first?.skipReason, "\(other)")
    }

    // MARK: Loop Video

    func testLoopVideoRepeatsTheClip() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "clip.mp4", seconds: 1, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("loop-video", [input], into: dir, set: ["times=3"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["clip-loop.mp4"])
        let seconds = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(seconds, 3, accuracy: 0.1)
        XCTAssertEqual(report.detail, "Lossless (no re-encode)")
    }

    func testLoopVideoToALength() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "clip.mov", seconds: 1, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("loop-video", [input], into: dir, set: ["mode=\"length\"", "length=\"0:02.5\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let seconds = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(seconds, 2.5, accuracy: 0.1)
        XCTAssertTrue(report.notes.first?.contains("then part of once more") == true, "\(report.notes)")

        let short = try await runTool("loop-video", [input], into: dir, set: ["mode=\"length\"", "length=\"0:00.5\""])
        XCTAssertNotNil(short.first?.skipReason, "already longer than that")
    }

    // MARK: Fix Audio Sync

    private func audioDurations(_ url: URL) async throws -> (end: Double, sound: Double) {
        let audio = try await track(url, .audio)
        let (range, segments) = try await audio.load(.timeRange, .segments)
        let sound = segments.filter { !$0.isEmpty }.reduce(0) { $0 + $1.timeMapping.target.duration.seconds }
        return (range.end.seconds, sound)
    }

    func testFixAudioSyncPlaysSoundEarlier() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "talk.mov", seconds: 2, width: 320, height: 180, audio: true)
        let outcomes = try await runTool("fix-audio-sync", [input], into: dir, set: ["offset=\"-0.5 s\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["talk-synced.mov"])
        XCTAssertEqual(report.notes, ["Sound moved 500 ms earlier"])
        let audio = try await audioDurations(report.saved[0])
        XCTAssertEqual(audio.sound, 1.5, accuracy: 0.1, "the first half second of sound is cut")
        let video = try await track(report.saved[0], .video)
        let videoRange = try await video.load(.timeRange)
        XCTAssertEqual(videoRange.duration.seconds, 2, accuracy: 0.1, "the picture is untouched")
    }

    func testFixAudioSyncPlaysSoundLater() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "talk.mp4", seconds: 2, width: 320, height: 180, audio: true)
        let outcomes = try await runTool("fix-audio-sync", [input], into: dir, set: ["offset=\"+500ms\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let audio = try await audioDurations(report.saved[0])
        XCTAssertEqual(audio.end, 2, accuracy: 0.1, "the sound starts later and stops with the picture")
        XCTAssertEqual(audio.sound, 1.5, accuracy: 0.1)
    }

    func testFixAudioSyncNeedsAnAmount() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "quiet.mov", seconds: 1, width: 320, height: 180, audio: false)
        let empty = try await runTool("fix-audio-sync", [input], into: dir)
        XCTAssertEqual(empty.first?.failure?.message, "Enter how far to move the sound.")
        let silent = try await runTool("fix-audio-sync", [input], into: dir, set: ["offset=\"0.2\""])
        XCTAssertTrue(silent.first?.failure?.message.contains("no sound") == true, "\(silent)")
    }

    // MARK: Extract Subtitles

    /// A 3GPP timed-text sample description ('tx3g'), as MP4 and MOV files store it.
    private static func timedTextDescription() -> [UInt8] {
        func be16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
        func be32(_ v: Int) -> [UInt8] { [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
        let font = Array("Sans-Serif".utf8)
        let ftab = be32(8 + 2 + 2 + 1 + font.count) + Array("ftab".utf8) + be16(1) + be16(1) + [UInt8(font.count)] + font
        var body: [UInt8] = [0, 0, 0, 0, 0, 0] + be16(1)       // reserved, data reference index
        body += be32(0)                                           // display flags
        body += [1, 0xFF]                                         // centred, bottom
        body += [0, 0, 0, 0]                                      // background colour
        body += be16(0) + be16(0) + be16(0) + be16(0)             // text box
        body += be16(0) + be16(0) + be16(1) + [0, 18] + [0xFF, 0xFF, 0xFF, 0xFF] // default style
        body += ftab
        return be32(8 + body.count) + Array("tx3g".utf8) + body
    }

    private static func sampleBuffer(_ bytes: [UInt8], format: CMFormatDescription, start: CMTime, duration: CMTime) throws -> CMSampleBuffer {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes.count,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: bytes.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
              let block else { throw ToolFailure("block buffer") }
        let copied = bytes.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes.count)
        }
        guard copied == noErr else { throw ToolFailure("block buffer copy") }
        var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: start, decodeTimeStamp: .invalid)
        var size = bytes.count
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                        sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
                                        sampleSizeArray: &size, sampleBufferOut: &sample) == noErr,
              let sample else { throw ToolFailure("sample buffer") }
        return sample
    }

    /// A movie holding one subtitle or caption track and nothing else. Skips when this Mac's
    /// AVAssetWriter won't write that kind of track.
    private func captionMovie(named name: String, mediaType: AVMediaType, format: CMFormatDescription,
                              samples: [(bytes: [UInt8], start: CMTime, duration: CMTime)]) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: name.hasSuffix(".mp4") ? .mp4 : .mov)
        let input = AVAssetWriterInput(mediaType: mediaType, outputSettings: nil, sourceFormatHint: format)
        input.expectsMediaDataInRealTime = false
        input.languageCode = "eng"
        input.extendedLanguageTag = "en"
        guard writer.canAdd(input) else { throw XCTSkip("AVAssetWriter can't add a \(mediaType.rawValue) track here") }
        writer.add(input)
        guard writer.startWriting() else { throw XCTSkip("AVAssetWriter won't write \(mediaType.rawValue): \(String(describing: writer.error))") }
        writer.startSession(atSourceTime: .zero)
        let deadline = Date().addingTimeInterval(20)
        for sample in samples {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed || Date() > deadline {
                    throw XCTSkip("Writing a \(mediaType.rawValue) track stalled: \(String(describing: writer.error))")
                }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            let buffer = try Self.sampleBuffer(sample.bytes, format: format, start: sample.start, duration: sample.duration)
            guard input.append(buffer) else { throw XCTSkip("AVAssetWriter refused a \(mediaType.rawValue) sample: \(String(describing: writer.error))") }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw XCTSkip("Writing a \(mediaType.rawValue) track failed: \(String(describing: writer.error))") }
        return url
    }

    private func timedText(_ text: String) -> [UInt8] {
        let utf8 = Array(text.utf8)
        return [UInt8(utf8.count >> 8), UInt8(utf8.count & 0xFF)] + utf8
    }

    func testExtractSubtitlesReadsTimedText() async throws {
        let description = Self.timedTextDescription()
        var format: CMFormatDescription?
        let status = description.withUnsafeBufferPointer { bytes in
            CMTextFormatDescriptionCreateFromBigEndianTextDescriptionData(allocator: nil, bigEndianTextDescriptionData: bytes.baseAddress!,
                                                                          size: bytes.count, flavor: nil, mediaType: kCMMediaType_Subtitle,
                                                                          formatDescriptionOut: &format)
        }
        XCTAssertEqual(status, noErr)
        let t = { (s: Double) in CMTime(seconds: s, preferredTimescale: 600) }
        let input = try await captionMovie(named: "film.mp4", mediaType: .subtitle, format: try XCTUnwrap(format), samples: [
            (timedText(""), t(0), t(0.5)),
            (timedText("Hello there."), t(0.5), t(1)),
            (timedText(""), t(1.5), t(0.5)),
            (timedText("Where are\nwe going?"), t(2), t(1)),
        ])
        let outcomes = try await runTool("extract-subtitles", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["film.en.srt"])
        let srt = try String(contentsOf: report.saved[0], encoding: .utf8)
        XCTAssertEqual(srt, "1\n00:00:00,500 --> 00:00:01,500\nHello there.\n\n2\n00:00:02,000 --> 00:00:03,000\nWhere are\nwe going?\n")

        let vtt = try await runTool("extract-subtitles", [input], into: dir, preset: "WebVTT")
        let vttFile = try XCTUnwrap(vtt.first?.report?.saved.first, "\(vtt)")
        XCTAssertEqual(vttFile.pathExtension, "vtt")
        XCTAssertTrue(try String(contentsOf: vttFile, encoding: .utf8).hasPrefix("WEBVTT\n\n00:00:00.500 --> 00:00:01.500\nHello there."))
    }

    /// Odd parity, as CEA-608 bytes carry it.
    private static func parity(_ byte: UInt8) -> UInt8 {
        byte.nonzeroBitCount % 2 == 0 ? byte | 0x80 : byte
    }

    func testExtractSubtitlesDecodesClosedCaptions() async throws {
        var format: CMFormatDescription?
        XCTAssertEqual(CMFormatDescriptionCreate(allocator: nil, mediaType: kCMMediaType_ClosedCaption,
                                                 mediaSubType: kCMClosedCaptionFormatType_CEA608, extensions: nil,
                                                 formatDescriptionOut: &format), noErr)
        // Pop-on: load "HI THERE" off screen at 1 s, show it at 1.1 s, clear it at 2 s.
        let pairs: [Int: (UInt8, UInt8)] = [
            30: (0x14, 0x20),            // resume caption loading
            31: (0x14, 0x70),            // row 15, column 0
            32: (0x48, 0x49), 33: (0x20, 0x54), 34: (0x48, 0x45), 35: (0x52, 0x45), // "HI THERE"
            36: (0x14, 0x2F),            // end of caption: show it
            60: (0x14, 0x2C),            // erase what's shown
        ]
        let frame = CMTime(value: 1, timescale: 30)
        let samples = (0..<75).map { i -> (bytes: [UInt8], start: CMTime, duration: CMTime) in
            let pair = pairs[i] ?? (0, 0)
            let bytes: [UInt8] = [0, 0, 0, 10] + Array("cdat".utf8) + [Self.parity(pair.0), Self.parity(pair.1)]
            return (bytes, CMTimeMultiply(frame, multiplier: Int32(i)), frame)
        }
        let input = try await captionMovie(named: "news.mov", mediaType: .closedCaption, format: try XCTUnwrap(format), samples: samples)
        let outcomes = try await runTool("extract-subtitles", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["news.en.cc.srt"])
        let cues = try XCTUnwrap(try? SubtitleDocument.read(report.saved[0]).cues, "unreadable SRT")
        XCTAssertEqual(cues.map(\.text), ["HI THERE"])
        XCTAssertEqual(cues.first?.start ?? 0, 1.2, accuracy: 0.1)
        XCTAssertEqual(cues.first?.end ?? 0, 2, accuracy: 0.1)

        let subtitlesOnly = try await runTool("extract-subtitles", [input], into: dir, preset: "Subtitles only")
        XCTAssertNotNil(subtitlesOnly.first?.skipReason, "captions left out, so there's nothing to save")
    }

    func testExtractSubtitlesSkipsVideosWithoutTracks() async throws {
        let input = try await AVFixtures.movie(in: dir, name: "plain.mov", seconds: 1, width: 320, height: 180, audio: false)
        let outcomes = try await runTool("extract-subtitles", [input], into: dir)
        XCTAssertTrue(outcomes.first?.skipReason?.contains("no subtitle tracks") == true, "\(outcomes)")
    }

    // MARK: Translate Subtitles

    private struct Shouting: SubtitleTranslating {
        func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
            texts.map { $0.uppercased() }
        }
    }

    private struct NotDownloaded: SubtitleTranslating {
        func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
            throw TranslationMessages.notDownloaded(source, target)
        }
    }

    private func srt(_ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data("""
        1
        00:00:01,000 --> 00:00:02,500
        Hello there.

        2
        00:00:03,000 --> 00:00:04,000
        - Coming?
        - In a minute.

        3
        00:00:05,000 --> 00:00:06,000
        ♪ ♪

        """.utf8).write(to: url)
        return url
    }

    func testTranslateSubtitlesKeepsTimings() async throws {
        TranslationHosting.translator = Shouting()
        let input = try srt("film.en.srt")
        let outcomes = try await runTool("translate-subtitles", [input], into: dir, set: ["source=\"en\"", "target=\"fr\""])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved.map(\.lastPathComponent), ["film.fr.srt"])
        let cues = try SubtitleDocument.read(report.saved[0]).cues
        XCTAssertEqual(cues.map(\.text), ["HELLO THERE.", "- COMING?\n- IN A MINUTE.", "♪ ♪"])
        XCTAssertEqual(cues.map(\.start), [1, 3, 5])
        XCTAssertEqual(cues.map(\.end), [2.5, 4, 6])
        XCTAssertEqual(report.notes.first, "English → French · 3 subtitles")
    }

    func testTranslateSubtitlesSkipsSameLanguageAndExplainsDownloads() async throws {
        TranslationHosting.translator = Shouting()
        let input = try srt("talk.srt")
        let same = try await runTool("translate-subtitles", [input], into: dir, set: ["source=\"en\"", "target=\"English\""])
        XCTAssertNotNil(same.first?.skipReason, "\(same)")

        TranslationHosting.translator = NotDownloaded()
        let missing = try await runTool("translate-subtitles", [input], into: dir, set: ["source=\"en\"", "target=\"de\""])
        let failure = try XCTUnwrap(missing.first?.failure, "\(missing)")
        XCTAssertEqual(failure.message, "English to German translation isn't downloaded on this Mac.")
        XCTAssertTrue(failure.suggestion?.contains("Translation Languages") == true)

        let text = dir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: text)
        let other = try await runTool("translate-subtitles", [text], into: dir, set: ["target=\"fr\""])
        XCTAssertNotNil(other.first?.skipReason, "only .srt and .vtt")
    }
}
