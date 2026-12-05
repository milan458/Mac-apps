import Foundation
import XCTest
@testable import FitCore

// Next 50, week 2: the plain-Swift parts of Vocal Remover, BPM & Key Finder, Signature Maker,
// Colour Picker & Palette, Lorem Ipsum & Placeholders and Timestamp Converter, with signals,
// pictures and tables generated here.

enum Week2Signals {
    static let rate = 22_050.0

    /// A short decaying 1.5 kHz "tick".
    static func tick(_ rate: Double) -> [Float] {
        let length = Int(0.02 * rate)
        return (0..<length).map { k -> Float in
            let t = Double(k) / rate
            return Float(sin(2 * Double.pi * 1_500 * t) * exp(-t / 0.004))
        }
    }

    /// Ticks on every beat at `bpm`, optionally with quieter ticks half-way between.
    static func clickTrack(bpm: Double, seconds: Double, offbeat: Float = 0, rate: Double = rate) -> [Float] {
        let n = Int(seconds * rate)
        var x = [Float](repeating: 0, count: n)
        let t0 = tick(rate)
        let period = 60 / bpm
        var t = 0.1
        while t < seconds - 0.05 {
            for (i, beat) in [(t, Float(0.8)), (t + period / 2, 0.8 * offbeat)].enumerated() where i == 0 || offbeat > 0 {
                let start = Int((beat.0 * rate).rounded())
                for k in 0..<t0.count where start + k < n { x[start + k] += beat.1 * t0[k] }
            }
            t += period
        }
        return x
    }

    /// Sine tones for MIDI notes with two overtones, one second per chord.
    static func chords(_ list: [[Int]], seconds: Double = 1, rate: Double = rate) -> [Float] {
        var out: [Float] = []
        let n = Int(seconds * rate)
        for notes in list {
            var x = [Float](repeating: 0, count: n)
            for note in notes {
                let f = 440 * pow(2, Double(note - 69) / 12)
                for (harmonic, amplitude) in [(1.0, 1.0), (2.0, 0.5), (3.0, 0.25)] {
                    let step = 2 * Double.pi * f * harmonic / rate
                    for i in 0..<n { x[i] += Float(0.1 * amplitude * sin(step * Double(i))) }
                }
            }
            for i in 0..<n {
                let t = Double(i) / rate
                x[i] *= Float(min(1, min(t / 0.02, (seconds - t) / 0.05)))
            }
            out += x
        }
        return out
    }

    /// Repeatable noise in −1…1.
    static func noise(_ count: Int, seed: UInt32) -> [Float] {
        var state = seed
        return (0..<count).map { _ -> Float in
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: state)) / Float(Int32.max)
        }
    }

    static func rms(_ x: [Float]) -> Double {
        guard !x.isEmpty else { return 0 }
        return (x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(x.count)).squareRoot()
    }
}

final class FFTPlanTests: XCTestCase {
    func testForwardAndInverseRoundTripAndFindASine() throws {
        let plan = try XCTUnwrap(FFTPlan(size: 256))
        XCTAssertNil(FFTPlan(size: 100))
        XCTAssertEqual(FFTPlan.size(atLeast: 257), 512)
        let original = (0..<256).map { Double($0 % 7) - 3 }
        var re = original, im = [Double](repeating: 0, count: 256)
        plan.transform(&re, &im)
        plan.transform(&re, &im, inverse: true)
        for i in 0..<256 { XCTAssertEqual(re[i], original[i], accuracy: 1e-9) }

        // A sine in bin 10 shows up there and nowhere else.
        let frame = (0..<256).map { Float(sin(2 * Double.pi * 10 * Double($0) / 256)) }
        let mags = plan.magnitudes(frame)
        XCTAssertEqual(mags.count, 129)
        XCTAssertEqual(mags.indices.max { mags[$0] < mags[$1] }, 10)
        XCTAssertEqual(mags[10], 128, accuracy: 1e-6)
        XCTAssertLessThan(mags[20], 1e-6)
    }
}

final class TempoAndKeyTests: XCTestCase {
    private func tempo(_ signal: [Float], rate: Double = Week2Signals.rate) -> TempoEstimate? {
        var detector = TempoDetector(sampleRate: rate)
        // In uneven blocks, as a decoder hands them over.
        var i = 0, size = 3_000
        while i < signal.count {
            detector.process(Array(signal[i..<min(signal.count, i + size)]))
            i += size
            size = size == 3_000 ? 4_410 : 3_000
        }
        return detector.estimate()
    }

    func testClickTracksAtCommonTempos() throws {
        for bpm in [90.0, 128, 140] {
            let estimate = try XCTUnwrap(tempo(Week2Signals.clickTrack(bpm: bpm, seconds: 15)), "\(bpm)")
            XCTAssertEqual(estimate.bpm, bpm, accuracy: 1, "\(bpm) BPM")
            XCTAssertEqual(estimate.confidenceLabel, "High", "\(bpm) BPM")
            XCTAssertEqual(estimate.text, String(Int(bpm)))
        }
    }

    func testFastTempoIsNotHalved() throws {
        // Drum and bass: counted at 174, not 87.
        let estimate = try XCTUnwrap(tempo(Week2Signals.clickTrack(bpm: 174, seconds: 15)))
        XCTAssertEqual(estimate.bpm, 174, accuracy: 1.5)
        XCTAssertEqual(try XCTUnwrap(estimate.alternative), 87, accuracy: 1)
    }

    func testOffbeatsDontDoubleASlowTempo() throws {
        let estimate = try XCTUnwrap(tempo(Week2Signals.clickTrack(bpm: 90, seconds: 15, offbeat: 0.3)))
        XCTAssertEqual(estimate.bpm, 90, accuracy: 1)
    }

    func testWorksAtCDSampleRateToo() throws {
        let estimate = try XCTUnwrap(tempo(Week2Signals.clickTrack(bpm: 120, seconds: 12, rate: 44_100), rate: 44_100))
        XCTAssertEqual(estimate.bpm, 120, accuracy: 1)
    }

    func testSilenceAndShortClipsHaveNoTempo() {
        XCTAssertNil(tempo([Float](repeating: 0, count: Int(Week2Signals.rate * 10))))
        XCTAssertNil(tempo(Week2Signals.clickTrack(bpm: 120, seconds: 3)))
    }

    private func key(_ signal: [Float]) -> KeyEstimate? {
        var detector = KeyDetector(sampleRate: Week2Signals.rate)
        detector.process(signal)
        return detector.estimate()
    }

    func testChordProgressionsGiveTheirKey() throws {
        let c = [48, 60, 64, 67], f = [53, 60, 65, 69], g = [55, 59, 62, 67]
        let am = [45, 57, 60, 64], dm = [50, 57, 62, 65], e = [52, 56, 59, 64]
        let d = [50, 62, 66, 69], gD = [55, 62, 67, 71], a = [57, 61, 64, 69]

        let cMajor = try XCTUnwrap(key(Week2Signals.chords([c, f, g, c, c, f, g, c])))
        XCTAssertEqual(cMajor.key, MusicalKey(tonic: 0, isMinor: false))
        XCTAssertEqual(cMajor.key.name, "C major")
        XCTAssertEqual(cMajor.key.camelot, "8B")
        XCTAssertGreaterThan(cMajor.correlation, 0.8)

        let aMinor = try XCTUnwrap(key(Week2Signals.chords([am, dm, e, am, am, dm, e, am])))
        XCTAssertEqual(aMinor.key, MusicalKey(tonic: 9, isMinor: true))
        XCTAssertEqual(aMinor.key.name, "A minor")
        XCTAssertEqual(aMinor.key.camelot, "8A")

        let dMajor = try XCTUnwrap(key(Week2Signals.chords([d, gD, a, d, d, gD, a, d])))
        XCTAssertEqual(dMajor.key.shortName, "D")
        XCTAssertEqual(dMajor.key.camelot, "10B")
    }

    func testCamelotWheelAndNames() {
        let expected: [(Int, Bool, String, String)] = [
            (0, false, "C major", "8B"), (7, false, "G major", "9B"), (11, false, "B major", "1B"), (5, false, "F major", "7B"),
            (1, false, "Db major", "3B"), (9, true, "A minor", "8A"), (4, true, "E minor", "9A"), (0, true, "C minor", "5A"),
            (8, true, "G# minor", "1A"), (6, true, "F# minor", "11A"),
        ]
        for (tonic, minor, name, camelot) in expected {
            let k = MusicalKey(tonic: tonic, isMinor: minor)
            XCTAssertEqual(k.name, name)
            XCTAssertEqual(k.camelot, camelot, name)
        }
        XCTAssertEqual(MusicalKey(tonic: 9, isMinor: true).relative, MusicalKey(tonic: 0, isMinor: false))
        XCTAssertEqual(MusicalKey(tonic: 14, isMinor: false).tonic, 2)
        XCTAssertNil(KeyDetector(sampleRate: Week2Signals.rate).estimate(), "nothing heard, no key")
    }

    func testReportAndCSV() {
        let rows = [
            MusicAnalysisRow(file: "song.mp3", duration: 185,
                             tempo: TempoEstimate(bpm: 127.96, confidence: 0.9, alternative: 63.98),
                             key: KeyDetector.match([1, 0, 0.3, 0, 0.8, 0.4, 0, 0.9, 0, 0.3, 0, 0.2])),
            MusicAnalysisRow(file: "speech, quiet.m4a", duration: 30, tempo: nil, key: nil),
        ]
        let csv = MusicAnalysisRow.csv(rows, notation: "both")
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}File,BPM,"))
        XCTAssertTrue(csv.contains("song.mp3,128,High,64,C major,8B,"), csv)
        XCTAssertTrue(csv.contains("\"speech, quiet.m4a\",,,,,,,0:30"), csv)
        let text = MusicAnalysisRow.text(rows, notation: "camelot")
        XCTAssertTrue(text.contains("Tempo: 128 BPM (high confidence)"), text)
        XCTAssertTrue(text.contains("Key: 8B"), text)
        XCTAssertTrue(text.contains("no steady beat found"))
        XCTAssertEqual(TempoEstimate.format(127.5), "127.5")
        XCTAssertEqual(TempoEstimate.format(128.04), "128")
    }

    func testBPMTagRoundTripsInMP3AndM4A() throws {
        var changes = AudioTagChanges()
        changes.bpm = 128
        XCTAssertFalse(changes.isEmpty)
        XCTAssertEqual(changes.changedNames, ["BPM"])
        let (mp3, tags) = try ID3Tag.rewrite(mp3: ID3TagTests.silentMP3(), changes: changes)
        XCTAssertEqual(tags.bpm, 128)
        XCTAssertEqual(ID3Tag.read(mp3).tag?.text("TBPM"), "128")
        XCTAssertTrue(tags.summary.contains("BPM: 128"))

        var file = try MP4File(data: MP4FileTests.m4a(moovFirst: true))
        file.apply(changes)
        let reread = try MP4File(data: try file.encoded())
        XCTAssertEqual(reread.tags.bpm, 128)
        XCTAssertEqual(MP4File.dataValue(reread.moov.find("udta.meta.ilst.tmpo"))?.value, Data([0, 128]))

        var clear = AudioTagChanges()
        clear.bpm = 0
        XCTAssertNil(try ID3Tag.rewrite(mp3: mp3, changes: clear).tags.bpm)
    }
}

final class StemSeparationTests: XCTestCase {
    func testCentreCancellationRemovesTheCentreAndKeepsBassAndSides() {
        let rate = 44_100.0
        let n = Int(rate)
        let voice = (0..<n).map { Float(0.4 * sin(2 * Double.pi * 440 * Double($0) / rate)) }
        let bass = (0..<n).map { Float(0.4 * sin(2 * Double.pi * 55 * Double($0) / rate)) }
        let guitar = Week2Signals.noise(n, seed: 7).map { $0 * 0.2 }
        // Voice and bass dead centre; the guitar only on the left.
        let left = (0..<n).map { voice[$0] + bass[$0] + guitar[$0] }
        let right = (0..<n).map { voice[$0] + bass[$0] }
        XCTAssertGreaterThan(CentreCanceller.stereoWidth(left: left, right: right), 0.01)
        XCTAssertEqual(CentreCanceller.stereoWidth(left: voice, right: voice), 0)

        var canceller = CentreCanceller(sampleRate: rate, bassCutoff: 150)
        var out: [[Float]] = [[], []]
        var i = 0
        while i < n {
            let block = canceller.process([Array(left[i..<min(n, i + 4_096)]), Array(right[i..<min(n, i + 4_096)])])
            out[0] += block[0]
            out[1] += block[1]
            i += 4_096
        }
        XCTAssertEqual(out[0].count, n)
        // Skip the filter's first moments, then measure each part: what's left at 440 Hz, at 55 Hz.
        let settled = Array(out[0][Int(rate * 0.2)...])
        func level(_ x: [Float], at frequency: Double) -> Double {
            var re = 0.0, im = 0.0
            for (k, v) in x.enumerated() {
                let a = 2 * Double.pi * frequency * Double(k) / rate
                re += Double(v) * cos(a)
                im -= Double(v) * sin(a)
            }
            return 2 * (re * re + im * im).squareRoot() / Double(x.count)
        }
        XCTAssertLessThan(level(settled, at: 440), 0.02, "the centred voice is gone (it was 0.4)")
        XCTAssertGreaterThan(level(settled, at: 55), 0.3, "the bass is kept")
        // The guitar (side) is all still there: left minus right gives it back exactly.
        let difference = (0..<n).map { out[0][$0] - out[1][$0] - guitar[$0] }
        XCTAssertLessThan(Week2Signals.rms(difference), 1e-5)

        // Bass cut-off 0 takes the whole centre.
        var all = CentreCanceller(sampleRate: rate, bassCutoff: 0)
        let none = all.process([right, right])
        XCTAssertEqual(Week2Signals.rms(none[0]), 0, accuracy: 1e-7)
    }

    func testAlignmentFindsTheDelay() {
        let signal = Week2Signals.noise(20_000, seed: 3)
        for delay in [0, 37, -12, 300] {
            var delayed = [Float](repeating: 0, count: signal.count)
            for i in 0..<signal.count {
                let j = i - delay
                if j >= 0 && j < signal.count { delayed[i] = signal[j] * 0.7 }
            }
            let (lag, correlation) = SignalAlignment.bestLag(reference: signal, delayed: delayed, maxLag: 512)
            XCTAssertEqual(lag, delay)
            XCTAssertGreaterThan(correlation, 0.9)
        }
        XCTAssertEqual(SignalAlignment.bestLag(reference: [0, 0, 0], delayed: [1, 2, 3], maxLag: 2).lag, 0)
    }

    func testSubtractingTheVoiceLeavesTheBackingTrack() {
        let n = 44_100
        let music = Week2Signals.noise(n, seed: 11).map { $0 * 0.3 }
        let voice = (0..<n).map { Float(0.5 * sin(2 * Double.pi * 330 * Double($0) / 44_100) * sin(Double($0) / 3_000)) }
        let mix = (0..<n).map { music[$0] + voice[$0] }
        // The isolated voice comes back quieter (80%), as a model's estimate might.
        let estimate = voice.map { $0 * 0.8 }
        var subtractor = VocalSubtractor(channels: 1)
        var out: [Float] = []
        var i = 0
        while i < n {
            let end = min(n, i + 2_048)
            out += subtractor.process(original: [Array(mix[i..<end])], vocal: [Array(estimate[i..<end])])[0]
            i = end
        }
        let residual = (0..<n).map { out[$0] - music[$0] }
        // After the first block's ramp the voice is essentially gone.
        XCTAssertLessThan(Week2Signals.rms(Array(residual[4_096...])), Week2Signals.rms(voice) * 0.1)
        XCTAssertEqual(VocalSubtractor.gain(original: [1, 2], vocal: [0, 0]), nil)
        XCTAssertEqual(try XCTUnwrap(VocalSubtractor.gain(original: [2, 4], vocal: [1, 2])), 2, accuracy: 1e-6)
        XCTAssertTrue(StemChoice.both.wantsVocals && StemChoice.both.wantsInstrumental)
        XCTAssertFalse(StemChoice.vocals.wantsInstrumental)
    }

    func testLowPassSectionPassesBassAndCutsTreble() {
        let lp = Biquad.lowPassSection(frequency: 150, sampleRate: 44_100)
        XCTAssertEqual(lp.magnitude(at: 20, sampleRate: 44_100), 1, accuracy: 0.02)
        XCTAssertEqual(lp.magnitude(at: 150, sampleRate: 44_100), 0.7071, accuracy: 0.01)
        XCTAssertLessThan(lp.magnitude(at: 1_500, sampleRate: 44_100), 0.02)
    }
}

final class ColourPaletteTests: XCTestCase {
    func testConversions() throws {
        let c = try XCTUnwrap(RGBColour(parsing: "#1E90FF"))
        XCTAssertEqual(c, RGBColour(r: 30, g: 144, b: 255))
        XCTAssertEqual(c.hex, "#1E90FF")
        XCTAssertEqual(c.cssRGB, "rgb(30, 144, 255)")
        XCTAssertEqual(c.cssHSL, "hsl(210, 100%, 56%)")
        XCTAssertEqual(c.hsb.s, 88)
        XCTAssertEqual(c.hsb.b, 100)
        XCTAssertEqual(c.cmyk.c, 88)
        XCTAssertEqual(c.cmyk.k, 0)
        XCTAssertEqual(RGBColour(parsing: "1e90ff"), c)
        XCTAssertEqual(RGBColour(parsing: "rgb(30, 144, 255)"), c)
        XCTAssertEqual(RGBColour(parsing: "30, 144, 255"), c)
        XCTAssertEqual(RGBColour(parsing: "#fff"), RGBColour(r: 255, g: 255, b: 255))
        XCTAssertEqual(RGBColour(parsing: "hsl(0, 100%, 50%)"), RGBColour(r: 255, g: 0, b: 0))
        XCTAssertEqual(RGBColour(parsing: "white")?.hex, "#FFFFFF")
        XCTAssertNil(RGBColour(parsing: "nonsense"))
        XCTAssertNil(RGBColour(parsing: "rgb(300, 0, 0)"))
        // HSL round trip for a few colours.
        for hex in ["#336699", "#FF8800", "#808080", "#00FF7F"] {
            let colour = try XCTUnwrap(RGBColour(parsing: hex))
            let (h, s, l) = colour.hslExact
            let back = RGBColour(hue: h, saturation: s, lightness: l)
            XCTAssertEqual(back, colour, hex)
        }
        XCTAssertEqual(RGBColour(r: 0, g: 0, b: 0).contrast(with: RGBColour(r: 255, g: 255, b: 255)), 21, accuracy: 0.01)
        XCTAssertEqual(RGBColour(r: 255, g: 255, b: 0).readableText, RGBColour(r: 0, g: 0, b: 0))
        XCTAssertEqual(RGBColour(r: 0, g: 0, b: 128).readableText, RGBColour(r: 255, g: 255, b: 255))
        XCTAssertTrue(c.describe().contains("SwiftUI: Color(red: 0.118, green: 0.565, blue: 1.000)"))
    }

    func testKMeansFindsTheBlocksAndTheirShares() {
        // 60% red, 30% blue, 10% white, with a little noise in each.
        var pixels: [RGBColour] = []
        let noise = Week2Signals.noise(1_000, seed: 5)
        for i in 0..<1_000 {
            let d = Int(noise[i] * 6)
            if i < 600 { pixels.append(RGBColour(r: 220 + d, g: 30, b: 40)) } else if i < 900 { pixels.append(RGBColour(r: 20, g: 60 + d, b: 200)) } else { pixels.append(RGBColour(r: 250, g: 250, b: 250 + d)) }
        }
        let palette = ColourPalette.dominant(pixels, count: 3)
        XCTAssertEqual(palette.count, 3)
        XCTAssertEqual(palette[0].share, 0.6, accuracy: 0.001)
        XCTAssertEqual(palette[1].share, 0.3, accuracy: 0.001)
        XCTAssertEqual(palette[2].share, 0.1, accuracy: 0.001)
        XCTAssertEqual(Double(palette[0].colour.r), 220, accuracy: 3)
        XCTAssertEqual(Double(palette[1].colour.b), 200, accuracy: 3)
        XCTAssertGreaterThan(palette[2].colour.g, 240)
        // The same picture always gives the same palette.
        XCTAssertEqual(ColourPalette.dominant(pixels, count: 3), palette)
        // Asking for more colours than there are gives what there is.
        XCTAssertEqual(ColourPalette.dominant([RGBColour](repeating: RGBColour(r: 1, g: 2, b: 3), count: 50), count: 5).count, 1)
        XCTAssertTrue(ColourPalette.dominant([], count: 4).isEmpty)
    }

    func testCSSJSONAndReport() throws {
        let entries = [PaletteEntry(colour: RGBColour(r: 255, g: 0, b: 0), share: 0.75), PaletteEntry(colour: RGBColour(r: 0, g: 0, b: 255), share: 0.25)]
        let css = ColourPalette.css(entries)
        XCTAssertTrue(css.hasPrefix(":root {\n  --colour-1: #ff0000; /* 75% · rgb(255, 0, 0) */"), css)
        struct Item: Decodable {
            let hex: String
            let rgb: [Int]
            let hsl: [Int]
            let share: Double
        }
        let parsed = try JSONDecoder().decode([Item].self, from: Data(ColourPalette.json(entries).utf8))
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].hex, "#FF0000")
        XCTAssertEqual(parsed[1].rgb, [0, 0, 255])
        XCTAssertEqual(parsed[1].hsl, [240, 100, 50])
        XCTAssertEqual(parsed[0].share, 0.75, accuracy: 1e-9)
        let report = ColourPalette.report(entries, title: "photo.jpg")
        XCTAssertTrue(report.contains("1. #FF0000 · 75% of the picture"), report)
        XCTAssertTrue(report.contains("HSL: hsl(240, 100%, 50%)"), report)
    }
}

final class SignatureInkTests: XCTestCase {
    /// A 120×60 "photo": paper at 230 with grain, a dark stroke, and a few dust specks.
    private func page() -> (pixels: [UInt8], width: Int, height: Int) {
        let w = 120, h = 60
        let grain = Week2Signals.noise(w * h, seed: 9)
        var p = (0..<(w * h)).map { UInt8(225 + Int(grain[$0] * 8)) }
        for x in 20..<100 {
            let y = 30 + Int(10 * sin(Double(x) / 8))
            for dy in -2...2 { p[(y + dy) * w + x] = 40 }
        }
        p[5 * w + 5] = 60          // dust
        p[50 * w + 110] = 50
        for y in 10...12 { for x in 60...62 { p[y * w + x] = 45 } } // an i-dot, 9 pixels
        return (p, w, h)
    }

    func testThresholdSoftEdgesSpecksAndBounds() throws {
        let (pixels, w, h) = page()
        let t = SignatureInk.threshold(for: pixels, strength: 0.5)
        XCTAssertGreaterThan(t, 60)
        XCTAssertLessThan(t, 215)
        var alpha = SignatureInk.alpha(brightness: pixels, threshold: t)
        XCTAssertEqual(alpha[0], 0, "paper is clear")
        XCTAssertEqual(alpha[5 * w + 5], 255, "dust is ink until specks are removed")
        let removed = SignatureInk.removeSpecks(&alpha, width: w, height: h, minArea: 6)
        XCTAssertEqual(removed, 2)
        XCTAssertEqual(alpha[5 * w + 5], 0)
        XCTAssertEqual(alpha[11 * w + 61], 255, "the i-dot stays")
        let box = try XCTUnwrap(SignatureInk.bounds(alpha, width: w, height: h))
        XCTAssertEqual(box.x, 20)
        XCTAssertEqual(box.x + box.width, 100)
        XCTAssertEqual(box.y, 10)
        XCTAssertLessThanOrEqual(box.y + box.height, 43)
        XCTAssertNil(SignatureInk.bounds([UInt8](repeating: 0, count: 100), width: 10, height: 10))
    }

    func testEvenLightingLiftsAShadowButNotTheInk() {
        // Paper from 140 (in shadow, left) to 240 (lit, right), with a dark stroke across the middle.
        let w = 240, h = 120
        var p = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w { p[y * w + x] = UInt8(140 + 100 * x / (w - 1)) }
        }
        for x in 10..<230 { for y in 58...61 { p[y * w + x] = UInt8(Double(p[y * w + x]) * 0.25) } }
        let even = SignatureInk.evenLighting(p, width: w, height: h)
        XCTAssertGreaterThan(even[5 * w + 5], 225, "shadowed paper becomes white")
        XCTAssertGreaterThan(even[5 * w + 230], 225)
        XCTAssertLessThan(even[60 * w + 20], 90, "ink in the shadow stays dark")
        XCTAssertLessThan(even[60 * w + 220], 90)
        // Without evening out, Otsu would call the shadow ink.
        let alpha = SignatureInk.alpha(brightness: even, threshold: SignatureInk.threshold(for: even, strength: 0.5))
        XCTAssertEqual(alpha[5 * w + 5], 0)
        XCTAssertEqual(alpha[60 * w + 120], 255)
    }

    func testOtsuSplitsTwoGroupsAndBlankPagesFindNoInk() {
        var h = [Int](repeating: 0, count: 256)
        h[50] = 100
        h[200] = 900
        let t = SignatureInk.otsuThreshold(h)
        XCTAssertGreaterThanOrEqual(t, 50)
        XCTAssertLessThan(t, 200)
        // Plain paper with grain: the fallback threshold keeps it all clear.
        let blank = Week2Signals.noise(10_000, seed: 2).map { UInt8(230 + Int($0 * 10)) }
        let alpha = SignatureInk.alpha(brightness: blank, threshold: SignatureInk.threshold(for: blank, strength: 0.5))
        XCTAssertNil(SignatureInk.bounds(alpha, width: 100, height: 100))
    }

    func testFittingIntoAFormSize() throws {
        let r = SignatureInk.fit(width: 800, height: 200, canvasWidth: 140, canvasHeight: 60, margin: 4)
        XCTAssertEqual(r.width, 132)
        XCTAssertEqual(r.height, 33)
        XCTAssertEqual(r.x, 4)
        XCTAssertEqual(r.y, 13)
        let tall = SignatureInk.fit(width: 100, height: 100, canvasWidth: 300, canvasHeight: 100, margin: 0)
        XCTAssertEqual(tall.width, 100)
        XCTAssertEqual(tall.x, 100)
        let size = try XCTUnwrap(SignatureInk.size("140 × 60 px"))
        XCTAssertEqual(size.width, 140)
        XCTAssertEqual(size.height, 60)
        XCTAssertNil(SignatureInk.size("big"))
    }
}

final class PlaceholderTextTests: XCTestCase {
    func testParagraphsSentencesAndWords() {
        let paragraphs = LoremIpsum.make(.paragraphs, count: 3, startWithLorem: true, seed: 42)
        XCTAssertEqual(paragraphs.count, 3)
        XCTAssertTrue(paragraphs[0].hasPrefix("Lorem ipsum dolor sit amet, consectetur adipiscing elit."))
        XCTAssertTrue(paragraphs.allSatisfy { $0.hasSuffix(".") && $0.first?.isUppercase == true })
        XCTAssertEqual(LoremIpsum.make(.paragraphs, count: 3, startWithLorem: true, seed: 42), paragraphs, "same seed, same text")
        XCTAssertNotEqual(LoremIpsum.make(.paragraphs, count: 3, startWithLorem: true, seed: 43), paragraphs)

        let words = LoremIpsum.make(.words, count: 50, startWithLorem: true, seed: 1)
        XCTAssertEqual(words.count, 1)
        XCTAssertEqual(LoremIpsum.wordCount(words), 50)
        XCTAssertTrue(words[0].hasPrefix("Lorem ipsum dolor sit amet consectetur"))
        XCTAssertEqual(LoremIpsum.wordCount(LoremIpsum.make(.words, count: 3, startWithLorem: true, seed: 1)), 3)

        let sentences = LoremIpsum.make(.sentences, count: 12, startWithLorem: false, seed: 7)
        XCTAssertEqual(sentences.count, 3, "five sentences to a paragraph")
        XCTAssertFalse(sentences[0].hasPrefix("Lorem ipsum dolor"))
        let count = sentences.joined(separator: " ").filter { $0 == "." }.count
        XCTAssertEqual(count, 12)

        let html = LoremIpsum.html(["a < b & c"], title: "Test")
        XCTAssertTrue(html.contains("<p>a &lt; b &amp; c</p>"))
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"))
    }

    func testSizes() throws {
        let sizes = try PlaceholderSizes.parse("1200x630, 1080 × 1080; 64\n300*250px, 1200x630")
        XCTAssertEqual(sizes.map(\.label), ["1200 × 630", "1080 × 1080", "64 × 64", "300 × 250"])
        XCTAssertTrue(try PlaceholderSizes.parse("  ").isEmpty)
        XCTAssertThrowsError(try PlaceholderSizes.parse("big"))
        XCTAssertThrowsError(try PlaceholderSizes.parse("20000x10"))
    }
}

final class TimestampTests: XCTestCase {
    let utc = TimeZone(secondsFromGMT: 0)!
    let plusOne = TimeZone(secondsFromGMT: 3_600)!
    let now = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00:00 UTC

    func testNumbersInEveryUnit() throws {
        let cases: [(String, TimestampUnit, Double)] = [
            ("1767225600", .seconds, 1_767_225_600),
            ("1,767,225,600,000", .milliseconds, 1_767_225_600),
            ("1767225600123456", .microseconds, 1_767_225_600.123),
            ("1767225600123456789", .nanoseconds, 1_767_225_600.123),
            ("-86400", .seconds, -86_400),
            ("1767225600.5", .seconds, 1_767_225_600.5),
        ]
        for (text, unit, seconds) in cases {
            let p = try XCTUnwrap(Timestamps.parse(text, timeZone: utc), text)
            XCTAssertEqual(p.source, .number(unit), text)
            XCTAssertEqual(p.date.timeIntervalSince1970, seconds, accuracy: 0.0005, text)
        }
        // A chosen unit wins over the guess.
        let ms = try XCTUnwrap(Timestamps.parse("1767225600", unit: .milliseconds, timeZone: utc))
        XCTAssertEqual(ms.date.timeIntervalSince1970, 1_767_225.6, accuracy: 0.0001)
        XCTAssertNil(Timestamps.parse("hello", timeZone: utc))
        XCTAssertNil(Timestamps.parse("", timeZone: utc))
        XCTAssertEqual(Timestamps.parse("now", timeZone: utc, now: now)?.date, now)
    }

    func testDatesInISOAndRFC2822() throws {
        let cases: [(String, Double, Bool)] = [
            ("2026-12-04T14:30:00Z", 1_796_394_600, true),
            ("2026-12-04T15:30:00+01:00", 1_796_394_600, true),
            ("2026-12-04T15:30:00+0100", 1_796_394_600, true),
            ("2026-12-04 14:30", 1_796_394_600, false),
            ("2026-12-04T14:30:00.250Z", 1_796_394_600.25, true),
            ("2026-12-04", 1_796_342_400, false),
            ("Fri, 04 Dec 2026 14:30:00 +0000", 1_796_394_600, true),
            ("4 Dec 2026 09:30:00 EST", 1_796_394_600, true),
            ("Fri, 04 Dec 2026 14:30:00 GMT", 1_796_394_600, true),
        ]
        for (text, seconds, zoneGiven) in cases {
            let p = try XCTUnwrap(Timestamps.parse(text, timeZone: utc), text)
            XCTAssertEqual(p.date.timeIntervalSince1970, seconds, accuracy: 0.0005, text)
            XCTAssertEqual(p.source, .date(zoneGiven: zoneGiven), text)
        }
        // No zone: read in the chosen one.
        let local = try XCTUnwrap(Timestamps.parse("2026-12-04 15:30", timeZone: plusOne))
        XCTAssertEqual(local.date.timeIntervalSince1970, 1_796_394_600)
        XCTAssertNil(Timestamps.parse("2026-02-31", timeZone: utc), "no 31 February")
        XCTAssertNil(Timestamps.parse("2026-13-01", timeZone: utc))
    }

    func testFormats() {
        let date = Date(timeIntervalSince1970: 1_796_394_600.25)
        XCTAssertEqual(Timestamps.format(date, .unixSeconds, timeZone: utc), "1796394600.25")
        XCTAssertEqual(Timestamps.format(Date(timeIntervalSince1970: 1_796_394_600), .unixSeconds, timeZone: utc), "1796394600")
        XCTAssertEqual(Timestamps.format(date, .unixMilliseconds, timeZone: utc), "1796394600250")
        XCTAssertEqual(Timestamps.format(date, .isoUTC, timeZone: plusOne), "2026-12-04T14:30:00.250Z")
        XCTAssertEqual(Timestamps.format(date, .iso, timeZone: plusOne), "2026-12-04T15:30:00.250+01:00")
        XCTAssertEqual(Timestamps.format(date, .rfc2822, timeZone: plusOne), "Fri, 04 Dec 2026 15:30:00 +0100")
        XCTAssertEqual(Timestamps.format(date, .readable, timeZone: utc), "Friday 4 December 2026, 14:30:00 (UTC)")
        XCTAssertEqual(Timestamps.format(Date(timeIntervalSince1970: -1), .isoUTC, timeZone: utc), "1969-12-31T23:59:59Z")
        XCTAssertEqual(Timestamps.relative(Date(timeIntervalSince1970: 1_767_225_600 - 3 * 86_400), now: now), "3 days ago")
        XCTAssertEqual(Timestamps.relative(Date(timeIntervalSince1970: 1_767_225_600 + 7_200), now: now), "in 2 hours")
        XCTAssertEqual(Timestamps.relative(now, now: now), "just now")
    }

    func testTimeZonesAsTyped() {
        XCTAssertEqual(Timestamps.timeZone(named: "", fallback: plusOne), plusOne)
        XCTAssertEqual(Timestamps.timeZone(named: "UTC")?.secondsFromGMT(), 0)
        XCTAssertEqual(Timestamps.timeZone(named: "+05:30")?.secondsFromGMT(), 19_800)
        XCTAssertEqual(Timestamps.timeZone(named: "UTC-3")?.secondsFromGMT(), -10_800)
        XCTAssertEqual(Timestamps.timeZone(named: "GMT+0100")?.secondsFromGMT(), 3_600)
        XCTAssertNil(Timestamps.timeZone(named: "Middle of Nowhere"))
        if let tokyo = Timestamps.timeZone(named: "Asia/Tokyo") {
            XCTAssertEqual(tokyo.secondsFromGMT(), 32_400)
            XCTAssertEqual(Timestamps.format(now, .iso, timeZone: tokyo), "2026-01-01T09:00:00+09:00")
        }
    }

    func testReport() {
        let r = Timestamps.report(["1767225600", "", "not a date"], unit: .auto, timeZone: utc, now: now)
        XCTAssertEqual(r.converted, 1)
        XCTAssertEqual(r.unreadable, ["not a date"])
        XCTAssertTrue(r.text.contains("Read as seconds (10 digits)."), r.text)
        XCTAssertTrue(r.text.contains("ISO 8601 (UTC):     2026-01-01T00:00:00Z"), r.text)
        XCTAssertTrue(r.text.contains("Relative:           just now"), r.text)
        XCTAssertTrue(r.text.contains("not a date\n  Not a timestamp"), r.text)
    }

    func testCSVColumnIsFoundAndConverted() throws {
        let table = CSV.parse("id,created,amount\n1001,1767225600,19.99\n1002,1767229200000,5\n1003,,7\n1004,soon,1\n1005,1767232800,3\n1006,1767236400,4\n")
        let column = try Timestamps.column(in: table, spec: "", unit: .auto, timeZone: utc)
        XCTAssertEqual(column, 1, "ids and amounts aren't mistaken for times")
        XCTAssertEqual(try Timestamps.column(in: table, spec: "CREATED", unit: .auto, timeZone: utc), 1)
        XCTAssertEqual(try Timestamps.column(in: table, spec: "3", unit: .auto, timeZone: utc), 2)
        XCTAssertThrowsError(try Timestamps.column(in: table, spec: "missing", unit: .auto, timeZone: utc))

        let result = Timestamps.convert(table, column: 1, to: .auto, unit: .auto, timeZone: plusOne)
        XCTAssertEqual(result.header, "created (ISO 8601)")
        XCTAssertEqual(result.table.header, ["id", "created", "created (ISO 8601)", "amount"])
        XCTAssertEqual(result.table.rows[0], ["1001", "1767225600", "2026-01-01T01:00:00+01:00", "19.99"])
        XCTAssertEqual(result.table.rows[1][2], "2026-01-01T02:00:00+01:00")
        XCTAssertEqual(result.table.rows[2][2], "")
        XCTAssertEqual(result.table.rows[4][2], "2026-01-01T03:00:00+01:00")
        XCTAssertEqual(result.converted, 4)
        XCTAssertEqual(result.unreadable, 1)

        let dates = CSV.parse("when\n2026-12-04T14:30:00Z\n2026-01-01\n")
        let back = Timestamps.convert(dates, column: 0, to: .auto, unit: .auto, timeZone: utc)
        XCTAssertEqual(back.header, "when (Unix seconds)")
        XCTAssertEqual(back.table.rows.map { $0[1] }, ["1796394600", "1767225600"])

        XCTAssertThrowsError(try Timestamps.column(in: CSV.parse("a,b\n1,2\n3,4\n"), spec: "", unit: .auto, timeZone: utc))
    }
}
