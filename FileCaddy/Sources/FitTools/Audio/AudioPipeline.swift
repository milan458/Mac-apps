import AVFoundation
import CoreMedia
import Foundation
import FitCore
import FitObjC

// Shared by Clean Up Audio, Normalise Loudness, Split Audio and Remove Silences: decoding any
// file's sound to float samples, writing samples back out in a format that suits the input, and
// putting new sound back under a video's untouched picture.

/// Decodes a file's sound (audio files and videos alike) to 32-bit float, one array per channel.
enum PCMDecoder {
    /// Reads the sound mixed to `channels` at `sampleRate`, handing over blocks as they're decoded.
    /// `progress` gets 0…1 through the file (or `timeRange`).
    static func read(_ source: MediaSource, sampleRate: Double, channels: Int, timeRange: CMTimeRange? = nil,
                     progress: ProgressSink? = nil, body: ([[Float]]) throws -> Void) throws {
        let name = source.url.lastPathComponent
        guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(name)” has no sound.") }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: source.asset) } catch { throw ToolFailure.unreadable(source.url) }
        if let timeRange { reader.timeRange = timeRange }
        let output = AVAssetReaderAudioMixOutput(audioTracks: source.audioTracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ToolFailure("Couldn't decode the sound of “\(name)”.") }
        reader.add(output)
        guard reader.startReading() else {
            throw ToolFailure("Couldn't read “\(name)”: \(MediaPump.describe(reader.error)).",
                              suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let start: Double = {
            guard let s = timeRange?.start.seconds, s.isFinite else { return 0 }
            return s
        }()
        let length: Double = {
            guard let d = timeRange?.duration.seconds, d.isFinite, d > 0 else { return max(source.duration, 0.001) }
            return d
        }()
        var interleaved: [Float] = []
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let floats = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
            let frames = floats / channels
            guard frames > 0 else { continue }
            if interleaved.count != frames * channels { interleaved = [Float](repeating: 0, count: frames * channels) }
            let status = interleaved.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: frames * channels * MemoryLayout<Float>.size,
                                           destination: raw.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            var out: [[Float]]
            if channels == 1 {
                out = [interleaved]
            } else {
                out = [[Float]](repeating: [Float](repeating: 0, count: frames), count: channels)
                interleaved.withUnsafeBufferPointer { src in
                    for c in 0..<channels {
                        out[c].withUnsafeMutableBufferPointer { dst in
                            var i = c
                            for f in 0..<frames {
                                dst[f] = src[i]
                                i += channels
                            }
                        }
                    }
                }
            }
            try body(out)
            if let progress {
                let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                if t.isFinite { progress(min(1, max(0, (t - start) / length))) }
            }
        }
        if reader.status == .failed {
            throw ToolFailure("Couldn't read “\(name)”: \(MediaPump.describe(reader.error)).",
                              suggestion: "The file may be damaged or use a format macOS can't decode.")
        }
        progress?(1)
    }
}

/// Writes float samples (one array per channel) to an audio file, encoding as the settings say.
/// Call `close()` before using the file: AAC and FLAC are only complete once it's closed.
final class PCMFileWriter {
    private var file: AVAudioFile?
    private let format: AVAudioFormat
    let url: URL
    private(set) var frames = 0

    init(url: URL, settings: [String: Any]) throws {
        self.url = url
        try? FileManager.default.removeItem(at: url)
        do {
            let f = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            file = f
            format = f.processingFormat
        } catch {
            throw ToolFailure("Couldn't create “\(url.lastPathComponent)”: \(error.localizedDescription)")
        }
    }

    func write(_ channels: [[Float]]) throws {
        guard let file, let count = channels.first?.count, count > 0 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let data = buffer.floatChannelData else {
            throw ToolFailure("Not enough memory to write the sound.")
        }
        buffer.frameLength = AVAudioFrameCount(count)
        for c in 0..<Int(format.channelCount) {
            let source = channels[min(c, channels.count - 1)]
            source.withUnsafeBufferPointer { data[c].update(from: $0.baseAddress!, count: min(count, $0.count)) }
        }
        do {
            try file.write(from: buffer)
        } catch {
            throw ToolFailure("Couldn't write “\(url.lastPathComponent)”: \(error.localizedDescription)",
                              suggestion: "Check there's enough free space on the disk.")
        }
        frames += count
    }

    func close() { file = nil }
}

/// How a tool that rewrites the sound saves its result: the same kind of file as the input where
/// macOS can write it (WAV, AIFF, CAF, FLAC, Apple Lossless), else M4A (AAC); for a video, the
/// picture is kept as it is and only the sound is replaced (AAC).
struct AudioOutputPlan {
    /// The result is a video with new sound.
    let isVideo: Bool
    /// Extension of the result.
    let ext: String
    /// Rate and channels to process at (what the written audio uses).
    let sampleRate: Double
    let channels: Int
    /// Settings for the audio file written (the result itself, or the sound for a video).
    let settings: [String: Any]
    let detail: String
    let note: String?

    var videoFileType: AVFileType {
        switch ext {
        case "mp4": return .mp4
        case "m4v": return .m4v
        default: return .mov
        }
    }

    static func make(for source: MediaSource) -> AudioOutputPlan {
        let url = source.url
        let inExt = url.pathExtension.lowercased()
        let channels = min(2, max(1, source.audioChannels))
        let rate = source.audioSampleRate > 0 ? source.audioSampleRate : 44_100

        func aac(note: String?, isVideo: Bool, ext: String) -> AudioOutputPlan {
            let aacRate = AudioSettings.aacSampleRate(for: rate)
            let bitrate = AudioSettings.aacBitrate(requested: channels == 1 ? 128_000 : 256_000, sampleRate: aacRate, channels: channels)
            return AudioOutputPlan(isVideo: isVideo, ext: ext, sampleRate: aacRate, channels: channels, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: aacRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: bitrate,
            ], detail: "AAC \(bitrate / 1_000) kbps", note: note)
        }

        if source.video != nil {
            let ext = ["mp4", "m4v"].contains(inExt) ? inExt : "mov"
            let sound = aac(note: nil, isVideo: true, ext: ext)
            return AudioOutputPlan(isVideo: true, ext: ext, sampleRate: sound.sampleRate, channels: channels, settings: sound.settings,
                                   detail: "Picture untouched · sound \(sound.detail)", note: nil)
        }

        // Bit depth of an uncompressed or lossless source.
        var depth = 16
        var isFloat = false
        if let format = try? AVAudioFile(forReading: url).fileFormat {
            if let d = format.settings[AVLinearPCMBitDepthKey] as? Int, d > 0 { depth = d }
            isFloat = (format.settings[AVLinearPCMIsFloatKey] as? Bool) ?? false
        }
        let intDepth = depth > 16 ? 24 : 16

        func pcm(bigEndian: Bool, float: Bool, ext: String) -> AudioOutputPlan {
            AudioOutputPlan(isVideo: false, ext: ext, sampleRate: rate, channels: channels, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: float ? 32 : intDepth,
                AVLinearPCMIsFloatKey: float,
                AVLinearPCMIsBigEndianKey: bigEndian,
                AVLinearPCMIsNonInterleaved: false,
            ], detail: float ? "32-bit float PCM" : "\(intDepth)-bit PCM", note: nil)
        }

        switch inExt {
        case "wav", "wave":
            return pcm(bigEndian: false, float: isFloat, ext: "wav")
        case "aif", "aiff", "aifc":
            return pcm(bigEndian: true, float: false, ext: inExt == "aif" ? "aif" : "aiff")
        case "caf":
            return pcm(bigEndian: false, float: isFloat, ext: "caf")
        case "flac":
            return AudioOutputPlan(isVideo: false, ext: "flac", sampleRate: rate, channels: channels, settings: [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitDepthHintKey: intDepth,
            ], detail: "FLAC lossless", note: nil)
        default:
            if source.audioCodec == kAudioFormatAppleLossless {
                return AudioOutputPlan(isVideo: false, ext: "m4a", sampleRate: rate, channels: channels, settings: [
                    AVFormatIDKey: kAudioFormatAppleLossless,
                    AVSampleRateKey: rate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitDepthHintKey: intDepth,
                ], detail: "Apple Lossless", note: nil)
            }
            let note: String? = ["m4a", "m4b", "aac", "mp4"].contains(inExt) ? nil
                : "Saved as M4A: macOS can't write \(inExt.uppercased()) files."
            return aac(note: note, isVideo: false, ext: "m4a")
        }
    }
}

/// Puts new sound under a video's picture without re-encoding the picture.
enum SoundtrackSwap {
    static func replaceAudio(of source: MediaSource, with audio: URL, to output: URL, fileType: AVFileType,
                             progress: @escaping ProgressSink) async throws {
        let composition = AVMutableComposition()
        let videoTracks = try await source.asset.loadTracks(withMediaType: .video)
        for track in videoTracks {
            guard let t = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let (range, transform) = try await track.load(.timeRange, .preferredTransform)
            try t.insertTimeRange(range, of: track, at: range.start)
            t.preferredTransform = transform
        }
        let sound = AVURLAsset(url: audio, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await sound.loadTracks(withMediaType: .audio).first,
              let t = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't put the new sound into the video.")
        }
        let range = try await track.load(.timeRange)
        let length = source.durationTime.isValid && source.durationTime > .zero
            ? CMTimeMinimum(range.duration, source.durationTime) : range.duration
        try t.insertTimeRange(CMTimeRange(start: range.start, duration: length), of: track, at: .zero)
        try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: fileType,
                                  metadata: source.metadata, progress: progress)
    }
}

/// An export session with an optional audio mix (fades at the joins), with progress and cancellation.
enum MixedExport {
    static func run(_ asset: AVAsset, preset: String, audioMix: AVAudioMix?, to url: URL, fileType: AVFileType,
                    metadata: [AVMetadataItem] = [], progress: @escaping ProgressSink) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset),
              session.supportedFileTypes.contains(fileType) else {
            throw ToolFailure("This file can't be saved as .\(url.pathExtension).")
        }
        try? FileManager.default.removeItem(at: url)
        session.outputURL = url
        session.outputFileType = fileType
        session.audioMix = audioMix
        session.shouldOptimizeForNetworkUse = true
        if !metadata.isEmpty { session.metadata = metadata }

        let poller = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { poller.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let raised = FCExceptionCatcher.run {
                    session.exportAsynchronously {
                        switch session.status {
                        case .completed:
                            continuation.resume()
                        case .cancelled:
                            continuation.resume(throwing: CancellationError())
                        default:
                            continuation.resume(throwing: ToolFailure(
                                "Saving failed: \(session.error?.localizedDescription ?? "unknown error").",
                                suggestion: "The file may use a codec that can't be re-saved; try converting it first."))
                        }
                    }
                }
                if let raised {
                    continuation.resume(throwing: ToolFailure("Apple's exporter couldn't take this file (\(raised)).",
                        suggestion: "Please send us this message; it names the exact problem."))
                }
            }
        } onCancel: {
            session.cancelExport()
        }
        progress(1)
    }
}

/// The common shape of the sample-rewriting tools: decode, process block by block, write, and for a
/// video put the new sound back under the picture.
enum SoundRewrite {
    /// Runs `process` over every decoded block (it returns the blocks to write, possibly delayed),
    /// then `finish` for whatever it still holds, and saves the result at `output`.
    static func run(_ source: MediaSource, plan: AudioOutputPlan, output: URL, scratch: URL,
                    progress: @escaping ProgressSink,
                    process: ([[Float]]) throws -> [[Float]], finish: () throws -> [[Float]]) async throws {
        let audioURL = plan.isVideo ? scratch : output
        let writer = try PCMFileWriter(url: audioURL, settings: plan.settings)
        let span = plan.isVideo ? 0.9 : 1.0
        try PCMDecoder.read(source, sampleRate: plan.sampleRate, channels: plan.channels, progress: { progress($0 * span) }) { block in
            try writer.write(process(block))
        }
        try writer.write(finish())
        writer.close()
        guard plan.isVideo else { return }
        try await SoundtrackSwap.replaceAudio(of: source, with: audioURL, to: output, fileType: plan.videoFileType) {
            progress(0.9 + $0 * 0.1)
        }
        try? FileManager.default.removeItem(at: audioURL)
    }
}
