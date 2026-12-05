import AVFoundation
import Foundation
import FitCore
import FitTools
import XCTest

/// Audio batch A: Clean Up Audio, Normalise Loudness, Split Audio, Remove Silences.
final class AudioBatchATests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    /// A 16-bit WAV whose samples come from `sample(channel, index)`.
    private func wav(_ name: String, seconds: Double, rate: Double = 48_000, channels: Int = 1,
                     _ sample: (Int, Int) -> Float) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let frames = AVAudioFrameCount(seconds * rate)
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
            buffer.frameLength = frames
            let data = try XCTUnwrap(buffer.floatChannelData)
            for c in 0..<channels {
                for i in 0..<Int(frames) { data[c][i] = sample(c, i) }
            }
            try file.write(from: buffer)
        }
        return url
    }

    private func read(_ url: URL) throws -> (rate: Double, channels: [[Float]]) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, file.length))))
        try file.read(into: buffer)
        let data = try XCTUnwrap(buffer.floatChannelData)
        let channels = (0..<Int(format.channelCount)).map { c in
            Array(UnsafeBufferPointer(start: data[c], count: Int(buffer.frameLength)))
        }
        return (format.sampleRate, channels)
    }

    private func seconds(_ url: URL) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        return Double(file.length) / file.fileFormat.sampleRate
    }

    private func loudness(_ url: URL) throws -> (lufs: Double, truePeak: Double) {
        let (rate, data) = try read(url)
        var meter = LoudnessMeter(sampleRate: rate, channels: data.count)
        meter.process(data)
        meter.finish()
        return (try XCTUnwrap(meter.integrated), Decibels.fromLinear(meter.truePeak))
    }

    private func rms(_ x: [Float], from a: Double, to b: Double, rate: Double) -> Double {
        let s = Int(a * rate), e = min(x.count, Int(b * rate))
        guard e > s else { return 0 }
        var sum = 0.0
        for i in s..<e { sum += Double(x[i]) * Double(x[i]) }
        return (sum / Double(e - s)).squareRoot()
    }

    /// Power of one frequency in a stretch of samples.
    private func power(_ x: [Float], at f: Double, from a: Double, to b: Double, rate: Double) -> Double {
        let s = Int(a * rate), e = min(x.count, Int(b * rate))
        let k = 2 * cos(2 * .pi * f / rate)
        var s1 = 0.0, s2 = 0.0
        for i in s..<e {
            let v = Double(x[i]) + k * s1 - s2
            s2 = s1
            s1 = v
        }
        let n = Double(e - s)
        return (s1 * s1 + s2 * s2 - k * s1 * s2) / (n * n)
    }

    private func tone(_ f: Double, _ amplitude: Double, rate: Double) -> (Int) -> Float {
        let step: Double = 2 * Double.pi * f / rate
        return { i in Float(sin(step * Double(i)) * amplitude) }
    }

    /// Repeatable white noise in −amplitude…amplitude.
    private final class Noise {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        let amplitude: Float
        init(_ amplitude: Float) { self.amplitude = amplitude }
        func next() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let unit: Float = Float(state >> 40) / 16_777_216
            return (unit * 2 - 1) * amplitude
        }
    }

    /// Speech-like tone with pauses: `spans` are the (start, end) seconds that have sound.
    private func gappy(_ name: String, seconds: Double, spans: [(Double, Double)], rate: Double = 44_100) throws -> URL {
        let t = tone(440, 0.4, rate: rate)
        return try wav(name, seconds: seconds, rate: rate) { _, i in
            let time = Double(i) / rate
            return spans.contains { time >= $0.0 && time < $0.1 } ? t(i) : 0
        }
    }

    // MARK: Normalise Loudness

    func testNormaliseReachesPodcastTargetAndSkipsTheResult() async throws {
        let rate = 48_000.0
        let t = tone(997, 0.4, rate: rate)
        let input = try wav("loud.wav", seconds: 6, rate: rate, channels: 2) { _, i in t(i) }
        let outcomes = try await runTool("normalise-loudness", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let output = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(output.lastPathComponent, "loud-normalised.wav")
        let (lufs, peak) = try loudness(output)
        XCTAssertEqual(lufs, -16, accuracy: 0.5)
        XCTAssertLessThanOrEqual(peak, -0.8)
        XCTAssertEqual(try seconds(output), 6, accuracy: 0.01)
        XCTAssertTrue(report.notes.first?.contains("LUFS") ?? false, "\(report.notes)")

        let again = try await runTool("normalise-loudness", [output], into: dir)
        XCTAssertTrue(again.first?.isSkipped ?? false, "\(again)")
    }

    func testNormaliseBoostsAQuietFileWithoutClipping() async throws {
        let rate = 44_100.0
        // Mostly quiet, with a few loud clicks that the limiter has to hold down.
        let t = tone(440, 0.02, rate: rate)
        let input = try wav("quiet.wav", seconds: 8, rate: rate) { _, i in
            i % 22_050 < 40 ? 0.5 * Float(sin(Double(i) * 0.7)) : t(i)
        }
        let outcomes = try await runTool("normalise-loudness", [input], into: dir, preset: "Streaming")
        let output = try XCTUnwrap(outcomes.first?.report?.saved.first, "\(outcomes)")
        let (lufs, peak) = try loudness(output)
        XCTAssertEqual(lufs, -14, accuracy: 0.5)
        XCTAssertLessThanOrEqual(peak, -0.8)
    }

    func testNormaliseSkipsSilenceAndRejectsBadSettings() async throws {
        let silent = try wav("silent.wav", seconds: 2) { _, _ in 0 }
        let skipped = try await runTool("normalise-loudness", [silent], into: dir)
        XCTAssertTrue(skipped.first?.isSkipped ?? false, "\(skipped)")

        let t = tone(440, 0.3, rate: 48_000)
        let input = try wav("tone.wav", seconds: 2) { _, i in t(i) }
        let bad = try await runTool("normalise-loudness", [input], into: dir, set: ["target=custom", "loudness=-60"])
        XCTAssertNotNil(bad.first?.failure, "\(bad)")
    }

    // MARK: Clean Up Audio

    func testNoiseReductionLowersTheNoiseAndKeepsTheVoice() async throws {
        let rate = 48_000.0
        let noise = Noise(0.05)
        let t = tone(1000, 0.3, rate: rate)
        // One second of room noise, then the "voice" over the same noise.
        let input = try wav("noisy.wav", seconds: 4, rate: rate) { _, i in
            noise.next() + (Double(i) / rate >= 1 ? t(i) : 0)
        }
        let outcomes = try await runTool("clean-up-audio", [input], into: dir, set: ["method=noiseReduction", "hum=off"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let output = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(output.lastPathComponent, "noisy-clean.wav")
        XCTAssertTrue(report.notes.first?.contains("noise") ?? false, "\(report.notes)")
        let before = try read(input), after = try read(output)
        XCTAssertEqual(after.channels[0].count, before.channels[0].count)
        let noiseBefore = rms(before.channels[0], from: 0.2, to: 0.9, rate: rate)
        let noiseAfter = rms(after.channels[0], from: 0.2, to: 0.9, rate: rate)
        XCTAssertLessThan(Decibels.fromLinear(noiseAfter / noiseBefore), -6, "noise \(noiseBefore) → \(noiseAfter)")
        let voiceBefore = power(before.channels[0], at: 1000, from: 1.5, to: 3.5, rate: rate)
        let voiceAfter = power(after.channels[0], at: 1000, from: 1.5, to: 3.5, rate: rate)
        XCTAssertEqual(10 * log10(voiceAfter / voiceBefore), 0, accuracy: 1.5)
    }

    func testHumIsFoundAndRemoved() async throws {
        let rate = 48_000.0
        let hum = tone(50, 0.1, rate: rate), hum3 = tone(150, 0.03, rate: rate), voice = tone(1000, 0.2, rate: rate)
        let input = try wav("hum.wav", seconds: 4, rate: rate) { _, i in hum(i) + hum3(i) + voice(i) }
        let outcomes = try await runTool("clean-up-audio", [input], into: dir, preset: "Hum and rumble only")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(report.notes.first?.contains("50 Hz") ?? false, "\(report.notes)")
        let before = try read(input), after = try read(firstSaved(report))
        let humDrop = 10 * log10(power(after.channels[0], at: 50, from: 1, to: 4, rate: rate)
            / power(before.channels[0], at: 50, from: 1, to: 4, rate: rate))
        XCTAssertLessThan(humDrop, -20)
        let voiceChange = 10 * log10(power(after.channels[0], at: 1000, from: 1, to: 4, rate: rate)
            / power(before.channels[0], at: 1000, from: 1, to: 4, rate: rate))
        XCTAssertEqual(voiceChange, 0, accuracy: 0.5)
    }

    private func firstSaved(_ report: ItemReport) throws -> URL { try XCTUnwrap(report.saved.first) }

    func testCleanUpSkipsWhenNothingIsTurnedOn() async throws {
        let t = tone(440, 0.3, rate: 48_000)
        let input = try wav("plain.wav", seconds: 2) { _, i in t(i) }
        let outcomes = try await runTool("clean-up-audio", [input], into: dir, set: ["method=off", "hum=off", "removeRumble=false"])
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    func testCleanUpKeepsTheVideoPicture() async throws {
        let movie = try await AVFixtures.movie(in: dir, seconds: 2, width: 320, height: 180)
        let outcomes = try await runTool("clean-up-audio", [movie], into: dir, set: ["method=noiseReduction"])
        let output = try XCTUnwrap(outcomes.first?.report?.saved.first, "\(outcomes)")
        XCTAssertEqual(output.pathExtension, "mov")
        let asset = AVURLAsset(url: output)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(video.count, 1)
        XCTAssertEqual(audio.count, 1)
        let length = try await AVFixtures.duration(output)
        XCTAssertEqual(length, 2, accuracy: 0.15)
    }

    // MARK: Split Audio

    func testSplitByLengthAndIntoEqualParts() async throws {
        let rate = 16_000.0
        let t = tone(440, 0.3, rate: rate)
        let input = try wav("long.wav", seconds: 25, rate: rate) { _, i in t(i) }

        let byLength = try await runTool("split-audio", [input], into: dir, set: ["partLength=10"])
        let parts = try XCTUnwrap(byLength.first?.report?.saved, "\(byLength)")
        XCTAssertEqual(parts.map(\.lastPathComponent).sorted(), ["long-part-1.wav", "long-part-2.wav", "long-part-3.wav"])
        let lengths = try parts.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { try seconds($0) }
        XCTAssertEqual(lengths[0], 10, accuracy: 0.01)
        XCTAssertEqual(lengths[1], 10, accuracy: 0.01)
        XCTAssertEqual(lengths[2], 5, accuracy: 0.01)

        let sub = dir.appendingPathComponent("equal", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let equal = try await runTool("split-audio", [input], into: sub, set: ["mode=count", "parts=4"])
        let quarters = try XCTUnwrap(equal.first?.report?.saved, "\(equal)")
        XCTAssertEqual(quarters.count, 4)
        for q in quarters { XCTAssertEqual(try seconds(q), 6.25, accuracy: 0.01) }
    }

    func testSplitAtPauses() async throws {
        let input = try gappy("talk.wav", seconds: 15.5, spans: [(0, 3), (6, 10), (12.5, 15.5)])
        let outcomes = try await runTool("split-audio", [input], into: dir, set: ["mode=silence", "minPartLength=2"])
        let parts = try XCTUnwrap(outcomes.first?.report?.saved, "\(outcomes)")
        XCTAssertEqual(parts.count, 3)
        let lengths = try parts.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { try seconds($0) }
        XCTAssertEqual(lengths[0], 4.5, accuracy: 0.05)
        XCTAssertEqual(lengths[1], 6.75, accuracy: 0.05)
        XCTAssertEqual(lengths.reduce(0, +), 15.5, accuracy: 0.01)

        let none = try gappy("steady.wav", seconds: 6, spans: [(0, 6)])
        let skipped = try await runTool("split-audio", [none], into: dir, set: ["mode=silence"])
        XCTAssertTrue(skipped.first?.isSkipped ?? false, "\(skipped)")
    }

    func testSplitBySize() async throws {
        let rate = 44_100.0
        let t = tone(440, 0.3, rate: rate)
        let input = try wav("big.wav", seconds: 30, rate: rate) { _, i in t(i) } // about 2.6 MB
        let outcomes = try await runTool("split-audio", [input], into: dir, set: ["mode=size", "maxPartSize=1mb"])
        let parts = try XCTUnwrap(outcomes.first?.report?.saved, "\(outcomes)")
        XCTAssertGreaterThanOrEqual(parts.count, 3)
        for p in parts { XCTAssertLessThanOrEqual(ByteSize.of(p), ByteSize.mb, p.lastPathComponent) }
        XCTAssertEqual(try parts.map { try seconds($0) }.reduce(0, +), 30, accuracy: 0.01)
    }

    func testSplitSkipsShortFiles() async throws {
        let t = tone(440, 0.3, rate: 48_000)
        let input = try wav("short.wav", seconds: 3) { _, i in t(i) }
        let outcomes = try await runTool("split-audio", [input], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    // MARK: Remove Silences

    func testRemoveSilencesCutsThePauses() async throws {
        // Sound, 3.5 s pause, sound, 1.5 s pause, sound: 10 s long.
        let input = try gappy("pauses.wav", seconds: 10, spans: [(0, 2), (5.5, 7.5), (9, 10)])
        let outcomes = try await runTool("remove-silences", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let output = try firstSaved(report)
        XCTAssertEqual(output.lastPathComponent, "pauses-no-pauses.wav")
        // 0.2 s of each pause is kept either side: 3.1 + 1.1 s removed.
        XCTAssertEqual(try seconds(output), 5.8, accuracy: 0.08)
        XCTAssertTrue(report.notes.first?.hasPrefix("Cut") ?? false, "\(report.notes)")

        let sub = dir.appendingPathComponent("long", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let long = try await runTool("remove-silences", [input], into: sub, preset: "Long pauses only")
        let saved = try XCTUnwrap(long.first?.report?.saved.first, "\(long)")
        // Only the 3.5 s pause is cut, leaving 0.5 s either side.
        XCTAssertEqual(try seconds(saved), 7.5, accuracy: 0.08)
    }

    func testRemoveSilencesSkipsWhenThereAreNoPauses() async throws {
        let input = try gappy("steady.wav", seconds: 4, spans: [(0, 4)])
        let outcomes = try await runTool("remove-silences", [input], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    /// A 6 s talking-head video whose sound pauses from 2 s to 4.5 s: a silent picture from the
    /// shared fixture with a gappy WAV put under it (passthrough, so nothing is encoded here).
    private func gappyMovie() async throws -> URL {
        let picture = try await AVFixtures.movie(in: dir, name: "picture.mov", seconds: 6, width: 320, height: 180, audio: false)
        let sound = try gappy("sound.wav", seconds: 6, spans: [(0, 2), (4.5, 6)])
        var step = "reading the fixtures"
        do {
            let precise = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
            let videoTracks = try await AVURLAsset(url: picture, options: precise).loadTracks(withMediaType: .video)
            let audioTracks = try await AVURLAsset(url: sound, options: precise).loadTracks(withMediaType: .audio)
            let videoTrack = try XCTUnwrap(videoTracks.first)
            let audioTrack = try XCTUnwrap(audioTracks.first)
            let videoRange = try await videoTrack.load(.timeRange)
            let audioRange = try await audioTrack.load(.timeRange)
            let length = CMTimeMinimum(videoRange.duration, audioRange.duration)
            step = "building the composition"
            let composition = AVMutableComposition()
            let v = try XCTUnwrap(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
            let a = try XCTUnwrap(composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid))
            try v.insertTimeRange(CMTimeRange(start: videoRange.start, duration: length), of: videoTrack, at: .zero)
            try a.insertTimeRange(CMTimeRange(start: audioRange.start, duration: length), of: audioTrack, at: .zero)
            step = "saving the movie"
            let movie = dir.appendingPathComponent("talk.mov")
            let session = try XCTUnwrap(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
            session.outputURL = movie
            session.outputFileType = .mov
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { done.resume() }
            }
            guard session.status == .completed else { throw session.error ?? ToolFailure("export \(session.status.rawValue)") }
            return movie
        } catch let skip as XCTSkip {
            throw skip
        } catch {
            // Only the test's own sample is affected here; the tool hasn't run yet.
            throw XCTSkip("Couldn't make the sample video on this machine (\(step)): \(error.localizedDescription)")
        }
    }

    func testRemoveSilencesShortensAVideo() async throws {
        let movie = try await gappyMovie()
        let outcomes = try await runTool("remove-silences", [movie], into: dir)
        let output = try XCTUnwrap(outcomes.first?.report?.saved.first, "\(outcomes)")
        XCTAssertEqual(output.lastPathComponent, "talk-no-pauses.mov")
        let tracks = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        // 2.5 s pause, 0.2 s kept either side.
        let length = try await AVFixtures.duration(output)
        XCTAssertEqual(length, 3.9, accuracy: 0.15)
    }

    // MARK: All four

    func testBrokenFilesFailClearly() async throws {
        let broken = try Fixtures.broken(in: dir, name: "broken.wav")
        for id in ["clean-up-audio", "normalise-loudness", "split-audio", "remove-silences"] {
            let outcomes = try await runTool(id, [broken], into: dir)
            XCTAssertNotNil(outcomes.first?.failure, "\(id): \(outcomes)")
        }
    }
}
