import Foundation
import XCTest
@testable import FitCore

// Clean Up Audio, Normalise Loudness, Split Audio and Remove Silences: the plain-Swift parts,
// tested on Linux too, with signals generated here.

enum TestAudio {
    static func sine(_ frequency: Double, amplitude: Double, seconds: Double, rate: Double, phase: Double = 0) -> [Float] {
        let step: Double = 2 * Double.pi * frequency / rate
        return (0..<Int(seconds * rate)).map { i -> Float in
            let angle: Double = step * Double(i) + phase
            return Float(amplitude * sin(angle))
        }
    }

    /// Repeatable white noise, uniform in ±amplitude.
    static func noise(amplitude: Double, seconds: Double, rate: Double, seed: UInt32 = 7) -> [Float] {
        var state = seed
        return (0..<Int(seconds * rate)).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            let unit: Double = Double(state >> 8) / 16_777_216
            return Float(amplitude * (unit * 2 - 1))
        }
    }

    /// Fades the first and last few milliseconds in and out, as real sounds start and stop.
    static func faded(_ x: [Float], samples: Int = 240) -> [Float] {
        var y = x
        let n = min(samples, x.count / 2)
        for i in 0..<n {
            let angle: Double = Double.pi * Double(i) / Double(n)
            let g = Float(0.5 - 0.5 * cos(angle))
            y[i] *= g
            y[x.count - 1 - i] *= g
        }
        return y
    }

    static func silence(seconds: Double, rate: Double) -> [Float] {
        [Float](repeating: 0, count: Int(seconds * rate))
    }

    static func add(_ a: [Float], _ b: [Float]) -> [Float] {
        zip(a, b).map { $0 + $1 }
    }

    /// Splits each channel into blocks of uneven sizes, as a decoder hands them over.
    static func blocks(_ channels: [[Float]], sizes: [Int] = [1_000, 4_096, 333, 7_919]) -> [[[Float]]] {
        var out: [[[Float]]] = []
        var start = 0, i = 0
        let total = channels[0].count
        while start < total {
            let end = min(total, start + sizes[i % sizes.count])
            out.append(channels.map { Array($0[start..<end]) })
            start = end
            i += 1
        }
        return out
    }
}

final class AudioFilterTests: XCTestCase {
    func testKWeightingMatchesBS1770At48k() {
        let shelf = Biquad.kWeightingShelf(sampleRate: 48_000)
        XCTAssertEqual(shelf.b0, 1.53512485958697, accuracy: 1e-9)
        XCTAssertEqual(shelf.b1, -2.69169618940638, accuracy: 1e-9)
        XCTAssertEqual(shelf.b2, 1.19839281085285, accuracy: 1e-9)
        XCTAssertEqual(shelf.a1, -1.69065929318241, accuracy: 1e-9)
        XCTAssertEqual(shelf.a2, 0.73248077421585, accuracy: 1e-9)
        let hp = Biquad.kWeightingHighPass(sampleRate: 48_000)
        XCTAssertEqual(hp.a1, -1.99004745483398, accuracy: 1e-9)
        XCTAssertEqual(hp.a2, 0.99007225036621, accuracy: 1e-9)
    }

    func testHighPassAndNotchResponses() {
        let rate = 44_100.0
        let hp = Biquad.highPass(frequency: 80, sampleRate: rate)
        XCTAssertLessThan(hp.magnitude(at: 20, sampleRate: rate), 0.1)
        XCTAssertEqual(hp.magnitude(at: 1_000, sampleRate: rate), 1, accuracy: 0.01)
        let notch = Biquad.notch(frequency: 50, q: 30, sampleRate: rate)
        XCTAssertLessThan(notch.magnitude(at: 50, sampleRate: rate), 0.001)
        XCTAssertGreaterThan(notch.magnitude(at: 60, sampleRate: rate), 0.9)
        XCTAssertEqual(notch.magnitude(at: 1_000, sampleRate: rate), 1, accuracy: 0.001)
        let notches = HumFrequency.hz60.notches(sampleRate: 8_000)
        XCTAssertEqual(notches.count, 8)
        XCTAssertEqual(HumFrequency.hz60.notches(sampleRate: 1_000).count, 7, "only harmonics under 450 Hz")
    }

    func testChainGivesTheSameResultInBlocks() {
        let rate = 16_000.0
        let x = TestAudio.noise(amplitude: 0.5, seconds: 1, rate: rate)
        let sections = [Biquad.highPass(frequency: 80, sampleRate: rate)] + HumFrequency.hz50.notches(sampleRate: rate)
        var whole = BiquadChain(sections)
        var a = x
        whole.process(&a)
        var pieces = BiquadChain(sections)
        var b: [Float] = []
        for block in TestAudio.blocks([x]) {
            var piece = block[0]
            pieces.process(&piece)
            b += piece
        }
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, x)
    }

    func testFilteringRemovesHumAndKeepsSpeechBand() {
        let rate = 16_000.0
        let hum = TestAudio.sine(50, amplitude: 0.3, seconds: 3, rate: rate)
        let tone = TestAudio.sine(1_000, amplitude: 0.3, seconds: 3, rate: rate)
        var chain = BiquadChain(HumFrequency.hz50.notches(sampleRate: rate))
        var mixed = TestAudio.add(hum, tone)
        chain.process(&mixed)
        // Skip the first second while the notches settle.
        let tail = Array(mixed[Int(rate)...]), before = Array(TestAudio.add(hum, tone)[Int(rate)...])
        let humBefore = HumDetector.goertzel(before, frequency: 50, sampleRate: rate)
        let humAfter = HumDetector.goertzel(tail, frequency: 50, sampleRate: rate)
        XCTAssertLessThan(humAfter, humBefore * 1e-3, "hum only \(10 * log10(humBefore / humAfter)) dB down")
        let toneBefore = HumDetector.goertzel(before, frequency: 1_000, sampleRate: rate)
        let toneAfter = HumDetector.goertzel(tail, frequency: 1_000, sampleRate: rate)
        XCTAssertEqual(10 * log10(toneAfter / toneBefore), 0, accuracy: 0.2)
    }

    func testHumDetectorHearsFiftyAndSixtyHertz() {
        let rate = 16_000.0
        let noise = TestAudio.noise(amplitude: 0.05, seconds: 3, rate: rate)
        for (hz, expected) in [(50.0, HumFrequency.hz50), (60.0, HumFrequency.hz60)] {
            var hum = TestAudio.sine(hz, amplitude: 0.04, seconds: 3, rate: rate)
            hum = TestAudio.add(hum, TestAudio.sine(hz * 3, amplitude: 0.02, seconds: 3, rate: rate))
            var detector = HumDetector(sampleRate: rate)
            for block in TestAudio.blocks([TestAudio.add(noise, hum)]) { detector.process(block[0]) }
            XCTAssertEqual(detector.detected, expected, "\(hz) Hz: 50 → \(detector.strength(.hz50)), 60 → \(detector.strength(.hz60))")
        }
        var plain = HumDetector(sampleRate: rate)
        plain.process(TestAudio.add(noise, TestAudio.sine(440, amplitude: 0.3, seconds: 3, rate: rate)))
        XCTAssertNil(plain.detected)
        var silent = HumDetector(sampleRate: rate)
        silent.process(TestAudio.silence(seconds: 3, rate: rate))
        XCTAssertNil(silent.detected)
        var short = HumDetector(sampleRate: rate)
        short.process(TestAudio.sine(50, amplitude: 0.3, seconds: 0.5, rate: rate))
        XCTAssertNil(short.detected, "needs a full second")
    }
}

final class LoudnessTests: XCTestCase {
    private func measure(_ channels: [[Float]], rate: Double) -> LoudnessMeter {
        var meter = LoudnessMeter(sampleRate: rate, channels: channels.count)
        for block in TestAudio.blocks(channels) { meter.process(block) }
        meter.finish()
        return meter
    }

    /// EBU Tech 3341, case 1: a stereo 1 kHz sine at −23 dBFS reads −23 LUFS.
    func testStereoSineAtMinus23() throws {
        let rate = 48_000.0
        let s = TestAudio.sine(1_000, amplitude: Decibels.toLinear(-23), seconds: 3, rate: rate)
        let meter = measure([s, s], rate: rate)
        XCTAssertEqual(try XCTUnwrap(meter.integrated), -23, accuracy: 0.1)
        XCTAssertEqual(Decibels.fromLinear(meter.truePeak), -23, accuracy: 0.1)
        // The same tone in mono is 3 dB quieter (one channel instead of two).
        XCTAssertEqual(try XCTUnwrap(measure([s], rate: rate).integrated), -26, accuracy: 0.1)
    }

    func testOtherSampleRatesAgree() throws {
        for rate in [44_100.0, 22_050.0] {
            let s = TestAudio.sine(1_000, amplitude: Decibels.toLinear(-20), seconds: 2, rate: rate)
            XCTAssertEqual(try XCTUnwrap(measure([s, s], rate: rate).integrated), -20, accuracy: 0.15, "\(rate)")
        }
    }

    func testQuietPassagesAreGatedOut() throws {
        let rate = 48_000.0
        let quiet = TestAudio.sine(1_000, amplitude: Decibels.toLinear(-36), seconds: 2, rate: rate)
        let loud = TestAudio.sine(1_000, amplitude: Decibels.toLinear(-23), seconds: 3, rate: rate)
        let both = quiet + loud
        XCTAssertEqual(try XCTUnwrap(measure([both, both], rate: rate).integrated), -23, accuracy: 0.35)
        // Silence around the programme is gated out; only the blocks straddling its edges pull it down a little.
        var padded: [Float] = TestAudio.silence(seconds: 2, rate: rate)
        padded += loud
        padded += TestAudio.silence(seconds: 2, rate: rate)
        XCTAssertEqual(try XCTUnwrap(measure([padded, padded], rate: rate).integrated), -23, accuracy: 0.5)
    }

    func testSilenceHasNoLoudness() {
        let rate = 48_000.0
        XCTAssertNil(measure([TestAudio.silence(seconds: 1, rate: rate)], rate: rate).integrated)
        XCTAssertNil(LoudnessMeter(sampleRate: rate, channels: 2).integrated)
    }

    func testVeryShortFilesAreMeasuredWhole() throws {
        let rate = 48_000.0
        let s = TestAudio.sine(1_000, amplitude: Decibels.toLinear(-20), seconds: 0.3, rate: rate)
        XCTAssertEqual(try XCTUnwrap(measure([s, s], rate: rate).integrated), -20, accuracy: 0.5)
    }

    func testTruePeakFindsPeaksBetweenSamples() {
        // A quarter-rate sine sampled at 45°: every sample is at 0.707 but the wave reaches 1.
        let rate = 48_000.0
        let x = TestAudio.faded(TestAudio.sine(rate / 4, amplitude: 1, seconds: 0.05, rate: rate, phase: Double.pi / 4))
        XCTAssertEqual(Decibels.fromLinear(Double(x.map { abs($0) }.max()!)), -3.01, accuracy: 0.01)
        XCTAssertEqual(Decibels.fromLinear(TruePeak.peak(of: x)), 0, accuracy: 0.15)
        var tracker = TruePeak.Tracker()
        for block in TestAudio.blocks([x], sizes: [7, 100, 1, 13]) { tracker.process(block[0]) }
        XCTAssertEqual(tracker.finish(), TruePeak.peak(of: x), accuracy: 1e-6)
        for f in [1_000.0, 10_000, 17_000] {
            let s = TestAudio.faded(TestAudio.sine(f, amplitude: 0.5, seconds: 0.1, rate: rate, phase: 0.3))
            XCTAssertEqual(Decibels.fromLinear(TruePeak.peak(of: s)), Decibels.fromLinear(0.5), accuracy: 0.12, "\(f) Hz")
        }
    }

    func testLimiterKeepsTruePeaksUnderTheCeiling() {
        let rate = 48_000.0
        var x = TestAudio.sine(440, amplitude: 0.3, seconds: 0.6, rate: rate)
        for i in Int(rate * 0.3)..<Int(rate * 0.32) { x[i] *= 4 }
        let burst = TestAudio.sine(12_000, amplitude: 1.5, seconds: 200 / rate, rate: rate, phase: 0.7)
        for (k, v) in burst.enumerated() { x[Int(rate * 0.4) + k] = v }
        let ceiling = Decibels.toLinear(-1)
        var limiter = PeakLimiter(ceiling: ceiling, sampleRate: rate, channels: 2)
        var left: [Float] = [], right: [Float] = []
        for block in TestAudio.blocks([x, x.map { $0 * 0.5 }]) {
            let out = limiter.process(block)
            left += out[0]
            right += out[1]
        }
        let rest = limiter.finish()
        left += rest[0]
        right += rest[1]
        XCTAssertEqual(left.count, x.count)
        XCTAssertEqual(right.count, x.count)
        XCTAssertLessThanOrEqual(Decibels.fromLinear(TruePeak.peak(of: left)), -1 + 0.05)
        XCTAssertEqual(limiter.maxReductionDB, 4.7, accuracy: 0.3)
        // Before the first peak nothing changes, and the channels stay in step.
        let early = Int(rate * 0.25)
        XCTAssertEqual(Array(left[..<early]), Array(x[..<early]))
        for i in stride(from: 0, to: x.count, by: 97) { XCTAssertEqual(right[i], left[i] * 0.5, accuracy: 1e-6) }
    }

    func testLimiterLeavesQuietAudioAlone() {
        let rate = 44_100.0
        let x = TestAudio.noise(amplitude: 0.4, seconds: 0.5, rate: rate)
        var limiter = PeakLimiter(ceiling: Decibels.toLinear(-1), sampleRate: rate, channels: 1)
        var y: [Float] = []
        for block in TestAudio.blocks([x]) { y += limiter.process(block)[0] }
        y += limiter.finish()[0]
        XCTAssertEqual(y, x)
        XCTAssertEqual(limiter.lowestGain, 1)
    }

    func testTargets() {
        XCTAssertEqual(LoudnessTarget.podcast.gain(forMeasured: -24), 8)
        XCTAssertEqual(LoudnessTarget.streaming.gain(forMeasured: -10), -4)
        XCTAssertEqual(LoudnessTarget.broadcast.gain(forMeasured: -70), LoudnessTarget.maxBoost)
        XCTAssertTrue(LoudnessTarget.podcast.isMet(measured: -16.3, truePeakDB: -2))
        XCTAssertFalse(LoudnessTarget.podcast.isMet(measured: -16.3, truePeakDB: 0.5))
        XCTAssertFalse(LoudnessTarget.podcast.isMet(measured: -17, truePeakDB: -2))
        XCTAssertEqual(Decibels.format(-14.04), "−14.0")
        XCTAssertEqual(Decibels.format(-0.01), "0.0")
        XCTAssertEqual(Decibels.formatChange(3.42), "+3.4")
    }
}

final class SilenceTests: XCTestCase {
    func testFindsPausesLongEnough() {
        let rate = 16_000.0
        let tone = TestAudio.sine(300, amplitude: 0.3, seconds: 1, rate: rate)
        let hiss = TestAudio.noise(amplitude: 0.001, seconds: 1.5, rate: rate)
        var x: [Float] = tone
        x += hiss
        x += tone
        x += TestAudio.silence(seconds: 0.3, rate: rate)
        x += tone
        x += TestAudio.silence(seconds: 0.8, rate: rate)
        var detector = SilenceDetector(sampleRate: rate, threshold: -40, minimumLength: 0.5)
        for block in TestAudio.blocks([x, x]) { detector.process(block) }
        let found = detector.finish()
        XCTAssertEqual(found.count, 2, "\(found)")
        XCTAssertEqual(found[0].start, 1, accuracy: 0.021)
        XCTAssertEqual(found[0].end, 2.5, accuracy: 0.021)
        XCTAssertEqual(found[1].start, 4.8, accuracy: 0.021)
        XCTAssertEqual(found[1].end, 5.6, accuracy: 0.001)
        // A higher threshold than the tone finds everything silent.
        var all = SilenceDetector(sampleRate: rate, threshold: -3, minimumLength: 0.5)
        all.process([x])
        XCTAssertEqual(all.finish(), [AudioSpan(start: 0, end: Double(x.count) / rate)])
    }

    func testKeptRangesLeavePaddingAroundEachCut() {
        let silences = [AudioSpan(start: 0, end: 1), AudioSpan(start: 4, end: 6), AudioSpan(start: 9.5, end: 10)]
        let kept = SilencePlan.keptRanges(duration: 10, silences: silences, padding: 0.2)
        XCTAssertEqual(kept.count, 2)
        XCTAssertEqual(kept[0].start, 0.8, accuracy: 1e-9)
        XCTAssertEqual(kept[0].end, 4.2, accuracy: 1e-9)
        XCTAssertEqual(kept[1].start, 5.8, accuracy: 1e-9)
        XCTAssertEqual(kept[1].end, 9.7, accuracy: 1e-9)
        // Padding wider than a pause leaves it alone.
        XCTAssertEqual(SilencePlan.keptRanges(duration: 10, silences: [AudioSpan(start: 4, end: 4.3)], padding: 0.2),
                       [AudioSpan(start: 0, end: 10)])
        XCTAssertEqual(SilencePlan.keptRanges(duration: 5, silences: [AudioSpan(start: 0, end: 5)], padding: 0.2), [])
    }

    func testCutsSitInPausesAndKeepPartsLongEnough() {
        let silences = [AudioSpan(start: 0, end: 0.5), AudioSpan(start: 2, end: 3), AudioSpan(start: 5, end: 5.4),
                        AudioSpan(start: 9, end: 9.2)]
        XCTAssertEqual(SilencePlan.cuts(duration: 10, silences: silences, minimumPart: 3), [5.2])
        XCTAssertEqual(SilencePlan.cuts(duration: 10, silences: silences, minimumPart: 0.5), [2.5, 5.2, 9.1])
    }

    func testSplitPlans() {
        XCTAssertEqual(SplitPlan.byLength(duration: 25, partLength: 10),
                       [AudioSpan(start: 0, end: 10), AudioSpan(start: 10, end: 20), AudioSpan(start: 20, end: 25)])
        XCTAssertEqual(SplitPlan.byLength(duration: 21, partLength: 10),
                       [AudioSpan(start: 0, end: 10), AudioSpan(start: 10, end: 21)])
        let thirds = SplitPlan.equal(duration: 10, parts: 3)
        XCTAssertEqual(thirds.count, 3)
        XCTAssertEqual(thirds[2].end, 10)
        XCTAssertEqual(thirds[1].start, thirds[0].end)
        XCTAssertEqual(SplitPlan.between(cuts: [7, 3, 12], duration: 10),
                       [AudioSpan(start: 0, end: 3), AudioSpan(start: 3, end: 7), AudioSpan(start: 7, end: 10)])
    }
}

final class SpectralGateTests: XCTestCase {
    func testProfileUsesTheQuietestFrames() throws {
        var profiler = NoiseProfiler(capacity: 2)
        for e in [5.0, 1, 4, 2, 3] { profiler.add(power: [Float(e), Float(e * 10)], energy: e) }
        XCTAssertEqual(profiler.count, 2)
        XCTAssertEqual(profiler.framesSeen, 5)
        XCTAssertEqual(try XCTUnwrap(profiler.profile), [1.5, 15])
        XCTAssertNil(NoiseProfiler(capacity: 4).profile)
    }

    func testGateLowersNoiseAndKeepsLoudBins() {
        let strength = SpectralGate.strength(1)
        var gate = SpectralGate(noise: [Float](repeating: 1, count: 16), reductionDB: strength.reductionDB,
                                overSubtraction: strength.overSubtraction)
        var power = [Float](repeating: 1, count: 16)
        power[8] = 1_000
        var g: [Float] = []
        for _ in 0..<20 { g = gate.gains(power: power) }
        XCTAssertEqual(g[2], Float(Decibels.toLinear(-16)), accuracy: 0.01)
        XCTAssertGreaterThan(g[8], 0.5)
        XCTAssertGreaterThan(g[8], g[2] * 3)
        XCTAssertEqual(SpectralGate(noise: [0, 0], reductionDB: 20, overSubtraction: 2).floor, 0.1, accuracy: 1e-6)
    }
}
