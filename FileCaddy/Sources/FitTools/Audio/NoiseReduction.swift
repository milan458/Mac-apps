import Accelerate
import AudioToolbox
import AVFoundation
import Foundation
import FitCore
import FitObjC

/// One channel's short-time Fourier transform with vDSP: real FFT of a windowed frame, then the
/// inverse after the bins have been scaled.
final class STFTChannel {
    let size: Int
    let half: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    /// Undoes vDSP's forward × inverse scaling (measured once, so it never depends on the docs).
    private var scale: Float = 1

    init?(size: Int) {
        guard size >= 16, size & (size - 1) == 0 else { return nil }
        let log2n = vDSP_Length(log2(Double(size)).rounded())
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }
        self.size = size
        half = size / 2
        self.log2n = log2n
        self.setup = setup
        real = .allocate(capacity: size / 2)
        imag = .allocate(capacity: size / 2)
        real.initialize(repeating: 0, count: size / 2)
        imag.initialize(repeating: 0, count: size / 2)
        var probe = [Float](repeating: 0, count: size)
        for i in 0..<size { probe[i] = Float((i * 37) % 11) - 5 }
        _ = forward(probe)
        let back = inverse(gains: [Float](repeating: 1, count: half + 1))
        let i = probe.indices.max { abs(probe[$0]) < abs(probe[$1]) } ?? 0
        if back[i] != 0 { scale = probe[i] / back[i] }
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        real.deallocate()
        imag.deallocate()
    }

    /// Transforms `frame` (`size` samples, already windowed) and returns the power of each of the
    /// `size / 2 + 1` bins. The spectrum is kept for `inverse`.
    func forward(_ frame: [Float]) -> [Float] {
        var split = DSPSplitComplex(realp: real, imagp: imag)
        frame.withUnsafeBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
            }
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
        var power = [Float](repeating: 0, count: half + 1)
        power[0] = real[0] * real[0]
        power[half] = imag[0] * imag[0]
        for k in 1..<half { power[k] = real[k] * real[k] + imag[k] * imag[k] }
        return power
    }

    /// Scales the kept spectrum by `gains` (one per bin) and returns the frame it makes.
    func inverse(gains: [Float]) -> [Float] {
        real[0] *= gains[0]
        imag[0] *= gains[half]
        for k in 1..<half {
            real[k] *= gains[k]
            imag[k] *= gains[k]
        }
        var split = DSPSplitComplex(realp: real, imagp: imag)
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Inverse))
        var out = [Float](repeating: 0, count: size)
        out.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                vDSP_ztoc(&split, 1, complex, 2, vDSP_Length(half))
            }
        }
        let s = scale
        for i in 0..<size { out[i] *= s }
        return out
    }
}

/// Spectral noise reduction for one or two channels: sqrt-Hann windows at 75% overlap, gains from
/// `SpectralGate` (FitCore) worked out on the channels' mean power so the stereo image holds.
/// Feed blocks, then call `finish()`; the output lines up with the input sample for sample.
final class SpectralDenoiser {
    let size: Int
    let hop: Int
    private let channels: [STFTChannel]
    private let window: [Float]
    private var gate: SpectralGate
    private var pending: [[Float]]
    private var overlap: [[Float]]
    private var toDrop: Int
    private var received = 0
    private var emitted = 0

    /// A frame of about 43 ms whatever the sample rate.
    static func frameSize(for sampleRate: Double) -> Int {
        sampleRate <= 16_000 ? 512 : sampleRate <= 32_000 ? 1_024 : sampleRate <= 50_000 ? 2_048 : 4_096
    }

    static func window(size: Int) -> [Float] {
        let step: Double = 2 * Double.pi / Double(size)
        return (0..<size).map { i -> Float in
            let hann: Double = 0.5 - 0.5 * cos(step * Double(i))
            return Float(hann.squareRoot())
        }
    }

    init?(sampleRate: Double, channels count: Int, gate: SpectralGate) {
        size = Self.frameSize(for: sampleRate)
        hop = size / 4
        var made: [STFTChannel] = []
        for _ in 0..<max(1, count) {
            guard let c = STFTChannel(size: size) else { return nil }
            made.append(c)
        }
        guard gate.noise.count == size / 2 + 1 else { return nil }
        channels = made
        window = Self.window(size: size)
        self.gate = gate
        // Leading silence so the first real sample is covered by a full set of frames.
        toDrop = size - hop
        pending = [[Float]](repeating: [Float](repeating: 0, count: size - hop), count: made.count)
        overlap = [[Float]](repeating: [Float](repeating: 0, count: size), count: made.count)
    }

    func process(_ block: [[Float]]) -> [[Float]] {
        guard let n = block.first?.count, n > 0 else { return [[Float]](repeating: [], count: channels.count) }
        for c in 0..<channels.count { pending[c] += block[min(c, block.count - 1)] }
        received += n
        return drain()
    }

    func finish() -> [[Float]] {
        for c in 0..<channels.count { pending[c] += [Float](repeating: 0, count: size) }
        var out = drain()
        let extra = emitted - received
        if extra > 0 {
            for c in 0..<out.count { out[c].removeLast(min(extra, out[c].count)) }
            emitted = received
        }
        return out
    }

    private func drain() -> [[Float]] {
        let count = channels.count
        var out = [[Float]](repeating: [], count: count)
        let w = window, n = size, step = hop
        while pending[0].count >= n {
            var power = [Float](repeating: 0, count: n / 2 + 1)
            for c in 0..<count {
                var frame = [Float](repeating: 0, count: n)
                pending[c].withUnsafeBufferPointer { p in
                    vDSP_vmul(p.baseAddress!, 1, w, 1, &frame, 1, vDSP_Length(n))
                }
                let p = channels[c].forward(frame)
                for k in 0..<power.count { power[k] += p[k] / Float(count) }
            }
            let gains = gate.gains(power: power)
            for c in 0..<count {
                let y = channels[c].inverse(gains: gains)
                // sqrt-Hann in and out sums to 2 at 75% overlap, hence the half.
                overlap[c].withUnsafeMutableBufferPointer { o in
                    for i in 0..<n { o[i] += y[i] * w[i] * 0.5 }
                }
                out[c] += overlap[c][0..<step]
                overlap[c].removeFirst(step)
                overlap[c] += [Float](repeating: 0, count: step)
                pending[c].removeFirst(step)
            }
        }
        if toDrop > 0, let first = out.first, !first.isEmpty {
            let drop = min(toDrop, first.count)
            for c in 0..<count { out[c].removeFirst(drop) }
            toDrop -= drop
        }
        emitted += out.first?.count ?? 0
        return out
    }
}

/// Learns a recording's background noise from its quietest frames, using the same frames and
/// windows as `SpectralDenoiser`.
final class NoiseLearner {
    private let size: Int
    private let step: Int
    private let channels: [STFTChannel]
    private let window: [Float]
    private var pending: [[Float]]
    private(set) var profiler: NoiseProfiler

    init?(sampleRate: Double, channels count: Int, duration: Double) {
        size = SpectralDenoiser.frameSize(for: sampleRate)
        step = size / 2
        var made: [STFTChannel] = []
        for _ in 0..<max(1, count) {
            guard let c = STFTChannel(size: size) else { return nil }
            made.append(c)
        }
        channels = made
        window = SpectralDenoiser.window(size: size)
        pending = [[Float]](repeating: [], count: made.count)
        let frames = duration * sampleRate / Double(step)
        profiler = NoiseProfiler(capacity: Int(min(2_000, max(16, frames / 10))))
    }

    func process(_ block: [[Float]]) {
        guard !block.isEmpty else { return }
        for c in 0..<channels.count { pending[c] += block[min(c, block.count - 1)] }
        while pending[0].count >= size {
            var power = [Float](repeating: 0, count: size / 2 + 1)
            var energy = 0.0
            for c in 0..<channels.count {
                var frame = [Float](repeating: 0, count: size)
                pending[c].withUnsafeBufferPointer { p in
                    vDSP_vmul(p.baseAddress!, 1, window, 1, &frame, 1, vDSP_Length(size))
                }
                var squares: Float = 0
                vDSP_svesq(frame, 1, &squares, vDSP_Length(size))
                energy += Double(squares)
                let p = channels[c].forward(frame)
                for k in 0..<power.count { power[k] += p[k] / Float(channels.count) }
                pending[c].removeFirst(step)
            }
            // Digital silence (below about −100 dBFS) says nothing about the noise.
            if energy / Double(size * channels.count) > 1e-10 {
                profiler.add(power: power, energy: energy)
            }
        }
    }
}

/// Apple's voice isolation audio unit (AUSoundIsolation, the engine behind Voice Isolation in
/// FaceTime), run offline through AVAudioEngine, one mono engine per channel. Not every Mac or macOS
/// version has it, so callers check `isAvailable` and fall back to `SpectralDenoiser`.
final class VoiceIsolation {
    /// kAudioUnitSubType_AUSoundIsolation ('vois'), written out so the SDK version doesn't matter.
    static let componentDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: 0x766F_6973,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)

    static var isAvailable: Bool {
        var description = componentDescription
        return AudioComponentFindNext(nil, &description) != nil
    }

    /// Samples waiting to go into one engine, read by its source node while it renders.
    final class Feed {
        var samples: [Float] = []
        var offset = 0
        var available: Int { samples.count - offset }

        func take(_ count: Int, into pointer: UnsafeMutablePointer<Float>) {
            let n = min(count, available)
            if n > 0 {
                samples.withUnsafeBufferPointer { pointer.update(from: $0.baseAddress! + offset, count: n) }
                offset += n
            }
            if n < count { (pointer + n).update(repeating: 0, count: count - n) }
            if offset > 1 << 16 {
                samples.removeFirst(offset)
                offset = 0
            }
        }
    }

    final class Lane {
        let engine = AVAudioEngine()
        let feed = Feed()
        let buffer: AVAudioPCMBuffer
        var toDrop = 0

        init(sampleRate: Double, mix: Float, maxFrames: AVAudioFrameCount) throws {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maxFrames) else {
                throw ToolFailure("Voice isolation can't run at this sample rate.")
            }
            self.buffer = buffer
            let feed = self.feed
            let source = AVAudioSourceNode(format: format) { _, _, frameCount, list -> OSStatus in
                let buffers = UnsafeMutableAudioBufferListPointer(list)
                for b in buffers {
                    guard let data = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    feed.take(Int(frameCount), into: data)
                }
                return noErr
            }
            let effect = AVAudioUnitEffect(audioComponentDescription: VoiceIsolation.componentDescription)
            var setupError: Error?
            let raised = FCExceptionCatcher.run {
                do {
                    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxFrames)
                    engine.attach(source)
                    engine.attach(effect)
                    engine.connect(source, to: effect, format: format)
                    engine.connect(effect, to: engine.mainMixerNode, format: format)
                    // Wet/dry mix in percent (kAUSoundIsolationParam_WetDryMixPercent).
                    _ = AudioUnitSetParameter(effect.audioUnit, 0, kAudioUnitScope_Global, 0, mix * 100, 0)
                    try engine.start()
                } catch {
                    setupError = error
                }
            }
            if let raised { throw ToolFailure("Voice isolation couldn't start (\(raised)).") }
            if let setupError { throw ToolFailure("Voice isolation couldn't start: \(setupError.localizedDescription)") }
            let latency = max(effect.latency, effect.auAudioUnit.latency)
            toDrop = latency.isFinite && latency > 0 ? Int((latency * sampleRate).rounded()) : 0
        }

        /// Renders `count` frames (≤ the buffer's capacity) from the feed.
        func render(_ count: Int) throws -> [Float] {
            let status: AVAudioEngineManualRenderingStatus
            do {
                status = try engine.renderOffline(AVAudioFrameCount(count), to: buffer)
            } catch {
                throw ToolFailure("Voice isolation stopped: \(error.localizedDescription)")
            }
            guard status == .success, let data = buffer.floatChannelData else {
                throw ToolFailure("Voice isolation stopped (status \(status.rawValue)).")
            }
            var out = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
            if toDrop > 0 {
                let drop = min(toDrop, out.count)
                out.removeFirst(drop)
                toDrop -= drop
            }
            return out
        }

        func stop() { engine.stop() }
    }

    private let lanes: [Lane]
    private let chunk: Int
    private var received = 0
    private var emitted = 0
    private let latency: Int

    /// `mix` 0…1: how much of the isolated voice replaces the original.
    init(sampleRate: Double, channels: Int, mix: Float) throws {
        let maxFrames: AVAudioFrameCount = 4_096
        chunk = Int(maxFrames)
        lanes = try (0..<max(1, channels)).map { _ in try Lane(sampleRate: sampleRate, mix: mix, maxFrames: maxFrames) }
        latency = lanes[0].toDrop
    }

    deinit { lanes.forEach { $0.stop() } }

    func process(_ block: [[Float]]) throws -> [[Float]] {
        guard let n = block.first?.count, n > 0 else { return [[Float]](repeating: [], count: lanes.count) }
        for (c, lane) in lanes.enumerated() { lane.feed.samples += block[min(c, block.count - 1)] }
        received += n
        return try drain(final: false)
    }

    func finish() throws -> [[Float]] {
        // Push silence through so the delayed end comes out too.
        for lane in lanes { lane.feed.samples += [Float](repeating: 0, count: latency + chunk) }
        var out = try drain(final: true)
        let extra = emitted - received
        if extra > 0 {
            for c in 0..<out.count { out[c].removeLast(min(extra, out[c].count)) }
            emitted = received
        }
        return out
    }

    private func drain(final: Bool) throws -> [[Float]] {
        var out = [[Float]](repeating: [], count: lanes.count)
        while true {
            let available = lanes[0].feed.available
            let count = final ? min(chunk, available) : (available >= chunk ? chunk : 0)
            guard count > 0, !final || emitted + (out.first?.count ?? 0) < received else { break }
            for (c, lane) in lanes.enumerated() { out[c] += try lane.render(count) }
        }
        emitted += out.first?.count ?? 0
        return out
    }

    /// Runs a few seconds through voice isolation to check it works on this Mac: it must start,
    /// render, and return real sound (not silence or garbage) when given sound.
    static func works(on probe: [[Float]], sampleRate: Double, mix: Float) -> Bool {
        guard isAvailable, let length = probe.first?.count, length > 0 else { return false }
        do {
            let isolation = try VoiceIsolation(sampleRate: sampleRate, channels: probe.count, mix: mix)
            var out = try isolation.process(probe)
            let rest = try isolation.finish()
            for c in 0..<out.count { out[c] += rest[c] }
            guard out.first?.count == length else { return false }
            let inputLevel = probe.flatMap { $0 }.reduce(Float(0)) { max($0, abs($1)) }
            var outputLevel: Float = 0
            for channel in out {
                for v in channel {
                    guard v.isFinite else { return false }
                    outputLevel = max(outputLevel, abs(v))
                }
            }
            if inputLevel > 0.01 && outputLevel == 0 { return false }
            return outputLevel < 8
        } catch {
            return false
        }
    }
}
