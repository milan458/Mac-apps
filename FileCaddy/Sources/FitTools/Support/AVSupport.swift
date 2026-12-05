import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import FitCore
import FitObjC
import VideoToolbox

// MARK: - Codecs and containers

public enum VideoCodec: String, Codable, Sendable, CaseIterable {
    case h264, hevc

    var avCodec: AVVideoCodecType { self == .hevc ? .hevc : .h264 }
    var cmCodec: CMVideoCodecType { self == .hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264 }
    public var title: String { self == .hevc ? "HEVC" : "H.264" }
}

public enum VideoContainer: String, Codable, Sendable, CaseIterable {
    case mp4, mov

    var fileType: AVFileType { self == .mov ? .mov : .mp4 }
    public var fileExtension: String { rawValue }
}

/// Which encoder will do the work, so the result row can say "Hardware" or "Software".
public enum EncoderInfo {
    public static func isHardwareAvailable(_ codec: VideoCodec) -> Bool {
        var list: CFArray?
        guard VTCopyVideoEncoderList(nil, &list) == noErr, let encoders = list as? [[String: Any]] else { return false }
        for encoder in encoders {
            let type = (encoder[kVTVideoEncoderList_CodecType as String] as? NSNumber)?.uint32Value
            let hardware = (encoder[kVTVideoEncoderList_IsHardwareAccelerated as String] as? NSNumber)?.boolValue ?? false
            if type == codec.cmCodec && hardware { return true }
        }
        return false
    }

    /// "HEVC · Hardware (VideoToolbox)" or "H.264 · Software".
    public static func detail(_ codec: VideoCodec) -> String {
        "\(codec.title) · " + (isHardwareAvailable(codec) ? "Hardware (VideoToolbox)" : "Software")
    }
}

// MARK: - Loading media

struct VideoTrackInfo {
    let track: AVAssetTrack
    let naturalSize: CGSize
    let transform: CGAffineTransform
    /// Size as displayed (rotation applied).
    let displaySize: CGSize
    let frameRate: Double
    /// Bits per second, 0 when unknown.
    let dataRate: Double
    let codec: FourCharCode?
    /// True when the file has an ICC colour profile but not the usual video colour labels
    /// (videos made from PNGs often do).
    let hasOnlyColorProfile: Bool
}

/// An opened audio/video file with the properties the tools need, loaded once.
struct MediaSource {
    let url: URL
    let asset: AVURLAsset
    let duration: Double
    let durationTime: CMTime
    let video: VideoTrackInfo?
    let audioTracks: [AVAssetTrack]
    let audioCodec: FourCharCode?
    let audioSampleRate: Double
    let audioChannels: Int
    let metadata: [AVMetadataItem]

    /// Containers AVFoundation can't read; they need the bundled ffmpeg engine (coming).
    static let ffmpegOnlyExtensions: Set<String> = ["mkv", "webm", "avi", "wmv", "flv", "ogg", "oga", "opus", "wma"]

    static func ffmpegFailure(_ url: URL) -> ToolFailure {
        ToolFailure("“\(url.lastPathComponent)” is a \(url.pathExtension.uppercased()) file, which needs the bundled ffmpeg engine.",
                    suggestion: "MKV, WebM, AVI and similar formats are coming in the next build.")
    }

    static func load(_ url: URL) async throws -> MediaSource {
        let ext = url.pathExtension.lowercased()
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        do {
            let (durationTime, readable) = try await asset.load(.duration, .isReadable)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            guard readable, !(videoTracks.isEmpty && audioTracks.isEmpty) else {
                if ffmpegOnlyExtensions.contains(ext) { throw ffmpegFailure(url) }
                throw ToolFailure("Couldn't open “\(url.lastPathComponent)” as audio or video.",
                                  suggestion: "Check it plays in QuickTime Player; it may be damaged.")
            }

            var video: VideoTrackInfo?
            if let v = videoTracks.first {
                let (natural, transform, fps, rate, formats) = try await v.load(
                    .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate, .formatDescriptions)
                let rect = CGRect(origin: .zero, size: natural).applying(transform)
                video = VideoTrackInfo(
                    track: v, naturalSize: natural, transform: transform,
                    displaySize: CGSize(width: abs(rect.width), height: abs(rect.height)),
                    frameRate: fps > 0 ? Double(fps) : 30,
                    dataRate: Double(rate),
                    codec: formats.first.map { CMFormatDescriptionGetMediaSubType($0) },
                    hasOnlyColorProfile: formats.first.map { format in
                        func has(_ key: CFString) -> Bool { CMFormatDescriptionGetExtension(format, extensionKey: key) != nil }
                        let labelled = has(kCMFormatDescriptionExtension_ColorPrimaries) && has(kCMFormatDescriptionExtension_TransferFunction)
                            && has(kCMFormatDescriptionExtension_YCbCrMatrix)
                        return has(kCMFormatDescriptionExtension_ICCProfile) && !labelled
                    } ?? false)
            }

            var audioCodec: FourCharCode?
            var sampleRate = 44_100.0
            var channels = 2
            if let a = audioTracks.first {
                let formats = try await a.load(.formatDescriptions)
                if let fd = formats.first {
                    audioCodec = CMFormatDescriptionGetMediaSubType(fd)
                    if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee {
                        if asbd.mSampleRate > 0 { sampleRate = asbd.mSampleRate }
                        if asbd.mChannelsPerFrame > 0 { channels = Int(asbd.mChannelsPerFrame) }
                    }
                }
            }
            let metadata = (try? await asset.load(.metadata)) ?? []
            return MediaSource(url: url, asset: asset, duration: max(0, durationTime.seconds.isFinite ? durationTime.seconds : 0),
                               durationTime: durationTime, video: video, audioTracks: audioTracks, audioCodec: audioCodec,
                               audioSampleRate: sampleRate, audioChannels: channels, metadata: metadata)
        } catch let failure as ToolFailure {
            throw failure
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if ffmpegOnlyExtensions.contains(ext) { throw ffmpegFailure(url) }
            throw ToolFailure("Couldn't open “\(url.lastPathComponent)” as audio or video.",
                              suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
    }

    func requireVideo(_ toolName: String) throws -> VideoTrackInfo {
        guard let video else {
            throw ToolFailure("“\(url.lastPathComponent)” has no video.", suggestion: "\(toolName) works on video files; for audio use Convert Audio.")
        }
        return video
    }

    /// Fails clearly for zero-length media.
    func requireDuration() throws {
        guard duration > 0.05 else { throw ToolFailure("“\(url.lastPathComponent)” has no playable length.") }
    }
}

// MARK: - Sizes and bitrates

enum VideoMath {
    static let shortSides = [2160, 1440, 1080, 720, 540, 480, 360, 240]

    /// Nearest even integer ≥ 2 (encoders need even dimensions for 4:2:0).
    static func even(_ v: Double) -> Int { max(2, Int((v / 2).rounded()) * 2) }

    /// Scales so the short side is at most `maxShortSide` (never upscales). Dimensions made even.
    static func scaled(_ size: CGSize, maxShortSide: Int?) -> CGSize {
        let short = max(1, min(size.width, size.height))
        let s = maxShortSide.map { min(1, Double($0) / Double(short)) } ?? 1
        return CGSize(width: even(Double(size.width) * s), height: even(Double(size.height) * s))
    }

    /// The largest centred rect with aspect `ratio` (width / height) inside `size`.
    static func centreCrop(_ size: CGSize, ratio: Double) -> CGRect {
        let w = Double(size.width), h = Double(size.height)
        if w / h > ratio {
            let cw = h * ratio
            return CGRect(x: (w - cw) / 2, y: 0, width: cw, height: h)
        } else {
            let ch = w / ratio
            return CGRect(x: 0, y: (h - ch) / 2, width: w, height: ch)
        }
    }

    static func bitrate(bitsPerPixel: Double, size: CGSize, fps: Double) -> Double {
        bitsPerPixel * Double(size.width) * Double(size.height) * fps
    }

    static func bitsPerPixel(_ bitrate: Double, size: CGSize, fps: Double) -> Double {
        bitrate / max(1, Double(size.width) * Double(size.height) * fps)
    }
}

// MARK: - Transcoding

struct VideoEncodeSettings {
    var codec: VideoCodec = .h264
    var container: VideoContainer = .mp4
    /// Video bits per second.
    var videoBitrate: Double
    /// Output frame size (even), display orientation.
    var outputSize: CGSize
    /// Source region to keep, in display space (origin top-left). nil = whole frame.
    var crop: CGRect?
    var frameRate: Double
    /// AAC bits per second; nil drops the audio.
    var audioBitrate: Int? = 128_000
    var metadata: [AVMetadataItem] = []
    var timeRange: CMTimeRange?
    /// Caps every second at `videoBitrate` instead of only aiming for it on average.
    var strictRate = false
}

/// AVAssetReader → AVAssetWriter re-encode. The video composition applies the track's rotation,
/// crop and scale, so the output is upright with an identity transform.
enum VideoTranscoder {
    /// Returns false when the metadata couldn't be written and the file was made without it.
    @discardableResult
    static func transcode(_ source: MediaSource, to url: URL, settings: VideoEncodeSettings,
                          progress: @escaping ProgressSink) async throws -> Bool {
        do {
            try await encodeWithFallback(source, to: url, settings: settings, progress: progress)
            return true
        } catch let error where !(error is CancellationError) && !settings.metadata.isEmpty {
            // Some metadata can't go into some containers; retry once without it.
            try? FileManager.default.removeItem(at: url)
            var plain = settings
            plain.metadata = []
            try await encodeWithFallback(source, to: url, settings: plain, progress: progress)
            return false
        }
    }

    /// The composition path handles rotation, crop and frame rate in one go, but some recordings
    /// (meeting recordings that change resolution mid-file, odd edit lists) make it fail partway.
    /// When reading fails and there's no crop, try again reading the track directly and letting
    /// the writer scale each frame; the track's rotation travels as the output's transform.
    private static func encodeWithFallback(_ source: MediaSource, to url: URL, settings: VideoEncodeSettings,
                                           progress: @escaping ProgressSink) async throws {
        do {
            try await encode(source, to: url, settings: settings, progress: progress)
        } catch let failure as ToolFailure where failure.message.hasPrefix("Couldn't read") && canEncodeDirect(source, settings) {
            try? FileManager.default.removeItem(at: url)
            do {
                try await encodeDirect(source, to: url, settings: settings, progress: progress)
            } catch let second as ToolFailure where second.message.hasPrefix("Couldn't read") {
                throw ToolFailure(failure.message, suggestion: (failure.suggestion ?? "") + " A second, simpler way of reading it failed too.")
            }
        }
    }

    private static func canEncodeDirect(_ source: MediaSource, _ settings: VideoEncodeSettings) -> Bool {
        guard let video = source.video else { return false }
        guard let crop = settings.crop else { return true }
        return crop.origin == .zero && abs(crop.width - video.displaySize.width) < 1 && abs(crop.height - video.displaySize.height) < 1
    }

    private static func encodeDirect(_ source: MediaSource, to url: URL, settings: VideoEncodeSettings,
                                     progress: @escaping ProgressSink) async throws {
        guard let video = source.video else { throw ToolFailure("“\(source.url.lastPathComponent)” has no video.") }
        // Frames come out in the track's stored orientation, so a portrait phone video is encoded
        // landscape with its rotation kept in the transform, as the camera wrote it.
        let rotated = abs(video.displaySize.width - video.naturalSize.width) > 0.5
        let width = VideoMath.even(Double(rotated ? settings.outputSize.height : settings.outputSize.width))
        let height = VideoMath.even(Double(rotated ? settings.outputSize.width : settings.outputSize.height))
        let fps = max(1, min(settings.frameRate, 120))

        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: source.asset)
            writer = try AVAssetWriter(outputURL: url, fileType: settings.container.fileType)
        } catch {
            throw ToolFailure("Couldn't start processing “\(source.url.lastPathComponent)”: \(MediaPump.describe(error))")
        }
        if let range = settings.timeRange { reader.timeRange = range }
        let videoOut = AVAssetReaderTrackOutput(track: video.track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { throw ToolFailure("Couldn't read the video track of “\(source.url.lastPathComponent)”.") }
        reader.add(videoOut)

        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: settings.codec.avCodec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: compressionProperties(settings, fps: fps),
        ])
        videoIn.expectsMediaDataInRealTime = false
        videoIn.transform = video.transform
        guard writer.canAdd(videoIn) else { throw ToolFailure("This Mac can't encode \(settings.codec.title) at \(width)×\(height).") }
        writer.add(videoIn)

        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOut, videoIn)]
        addAudio(source, settings: settings, reader: reader, writer: writer, pairs: &pairs)
        writer.shouldOptimizeForNetworkUse = true
        if !settings.metadata.isEmpty { writer.metadata = settings.metadata }
        let start = settings.timeRange?.start ?? .zero
        let length = settings.timeRange.map { $0.duration.seconds } ?? source.duration
        try await MediaPump.run(reader: reader, writer: writer, pairs: pairs, start: start, duration: length,
                                sourceName: source.url.lastPathComponent, progress: progress)
    }

    static func compressionProperties(_ settings: VideoEncodeSettings, fps: Double) -> [String: Any] {
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: max(50_000, Int(settings.videoBitrate)),
            AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
            AVVideoMaxKeyFrameIntervalKey: max(1, Int((fps * 2).rounded())),
        ]
        if settings.strictRate {
            // At most this many bytes in any one second.
            compression[kVTCompressionPropertyKey_DataRateLimits as String] = [max(6_000, Int(settings.videoBitrate / 8)), 1]
        }
        if settings.codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        return compression
    }

    static func addAudio(_ source: MediaSource, settings: VideoEncodeSettings, reader: AVAssetReader, writer: AVAssetWriter,
                                 pairs: inout [(AVAssetReaderOutput, AVAssetWriterInput)]) {
        guard let audioBitrate = settings.audioBitrate, !source.audioTracks.isEmpty else { return }
        let audioOut = AVAssetReaderAudioMixOutput(audioTracks: source.audioTracks, audioSettings: AudioSettings.readerPCM(sampleRate: 44_100, channels: 2))
        audioOut.alwaysCopiesSampleData = false
        let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: audioBitrate,
        ])
        audioIn.expectsMediaDataInRealTime = false
        if reader.canAdd(audioOut) && writer.canAdd(audioIn) {
            reader.add(audioOut)
            writer.add(audioIn)
            pairs.append((audioOut, audioIn))
        }
    }

    private static func encode(_ source: MediaSource, to url: URL, settings: VideoEncodeSettings,
                               progress: @escaping ProgressSink) async throws {
        guard let video = source.video else { throw ToolFailure("“\(source.url.lastPathComponent)” has no video.") }
        try? FileManager.default.removeItem(at: url)

        let width = VideoMath.even(Double(settings.outputSize.width))
        let height = VideoMath.even(Double(settings.outputSize.height))
        let fps = max(1, min(settings.frameRate, 120))

        // Composition: rotation → crop → scale, in AVFoundation's top-left render space.
        let natural = CGRect(origin: .zero, size: video.naturalSize).applying(video.transform)
        var t = video.transform.concatenating(CGAffineTransform(translationX: -natural.minX, y: -natural.minY))
        let crop = settings.crop ?? CGRect(origin: .zero, size: video.displaySize)
        t = t.concatenating(CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        t = t.concatenating(CGAffineTransform(scaleX: CGFloat(width) / crop.width, y: CGFloat(height) / crop.height))

        let composition = AVMutableVideoComposition()
        composition.renderSize = CGSize(width: width, height: height)
        composition.frameDuration = CMTime(value: CMTimeValue((60_000 / fps).rounded()), timescale: 60_000)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: source.durationTime)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: video.track)
        layer.setTransform(t, at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]

        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: source.asset)
            writer = try AVAssetWriter(outputURL: url, fileType: settings.container.fileType)
        } catch {
            throw ToolFailure("Couldn't start processing “\(source.url.lastPathComponent)”: \(MediaPump.describe(error))")
        }
        if let range = settings.timeRange { reader.timeRange = range }

        let videoOut = AVAssetReaderVideoCompositionOutput(
            videoTracks: [video.track],
            // A composition turns frames with only a colour profile green when asked for YCbCr; RGB comes out right.
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: video.hasOnlyColorProfile
                ? kCVPixelFormatType_32BGRA : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        videoOut.videoComposition = composition
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { throw ToolFailure("Couldn't read the video track of “\(source.url.lastPathComponent)”.") }
        reader.add(videoOut)

        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: settings.codec.avCodec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compressionProperties(settings, fps: fps),
        ])
        videoIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoIn) else { throw ToolFailure("This Mac can't encode \(settings.codec.title) at \(width)×\(height).") }
        writer.add(videoIn)

        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOut, videoIn)]
        addAudio(source, settings: settings, reader: reader, writer: writer, pairs: &pairs)
        writer.shouldOptimizeForNetworkUse = true
        if !settings.metadata.isEmpty { writer.metadata = settings.metadata }

        let start = settings.timeRange?.start ?? .zero
        let length = settings.timeRange.map { $0.duration.seconds } ?? source.duration
        try await MediaPump.run(reader: reader, writer: writer, pairs: pairs, start: start, duration: length,
                                sourceName: source.url.lastPathComponent, progress: progress)
    }
}

/// Copies samples from reader outputs to writer inputs, concurrently, honouring task cancellation.
enum MediaPump {
    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func set() { lock.lock(); value = true; lock.unlock() }
    }

    /// "The operation could not be completed" on its own tells nobody anything; add the error codes,
    /// including the underlying decoder error, so a report from a user can be traced.
    static func describe(_ error: Error?) -> String {
        guard let error else { return "unknown error" }
        let ns = error as NSError
        var codes = ["\(ns.domain == AVFoundationErrorDomain ? "AVFoundation" : ns.domain) \(ns.code)"]
        var next = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        while let u = next, codes.count < 4 {
            codes.append("\(u.domain == NSOSStatusErrorDomain ? "OSStatus" : u.domain) \(u.code)")
            next = u.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        let text = ns.localizedDescription.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return "\(text) (\(codes.joined(separator: ", ")))"
    }

    /// `transform`, when given, replaces each sample of the first pair (the video) before it's
    /// written, e.g. a re-framed frame with captions drawn on it. Returning nil stops the whole run
    /// as if cancelled; the caller then reports why.
    static func run(reader: AVAssetReader, writer: AVAssetWriter, pairs: [(AVAssetReaderOutput, AVAssetWriterInput)],
                    start: CMTime, duration: Double, sourceName: String, progress: @escaping ProgressSink,
                    transform: (@Sendable (CMSampleBuffer) -> CMSampleBuffer?)? = nil) async throws {
        try Task.checkCancellation()
        guard reader.startReading() else {
            throw ToolFailure("Couldn't read “\(sourceName)”: \(describe(reader.error)).")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw ToolFailure("Couldn't start writing the result: \(describe(writer.error)).")
        }
        writer.startSession(atSourceTime: start)

        let cancelled = Flag()
        let startSeconds = start.seconds.isFinite ? start.seconds : 0
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { group in
                for (index, pair) in pairs.enumerated() {
                    let (output, input) = pair
                    group.addTask {
                        await pump(output: output, input: input, label: "\(index)", cancelled: cancelled,
                                   transform: index == 0 ? transform : nil) { sample in
                            guard index == 0, duration > 0 else { return }
                            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds - startSeconds
                            if t.isFinite { progress(min(0.99, max(0, t / duration))) }
                        }
                    }
                }
            }
        } onCancel: {
            cancelled.set()
        }

        if cancelled.isSet || Task.isCancelled {
            reader.cancelReading()
            writer.cancelWriting()
            throw CancellationError()
        }
        if reader.status == .failed {
            writer.cancelWriting()
            throw ToolFailure("Couldn't read “\(sourceName)”: \(describe(reader.error)).",
                              suggestion: "Check it plays to the end in QuickTime Player. If it does, please send us this message.")
        }
        if writer.status == .failed {
            throw ToolFailure("Encoding failed: \(describe(writer.error)).")
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ToolFailure("Encoding failed: \(writer.error?.localizedDescription ?? "the writer didn't finish").")
        }
        progress(1)
    }

    private static func pump(output: AVAssetReaderOutput, input: AVAssetWriterInput, label: String, cancelled: Flag,
                             transform: (@Sendable (CMSampleBuffer) -> CMSampleBuffer?)? = nil,
                             onSample: @escaping (CMSampleBuffer) -> Void) async {
        let queue = DispatchQueue(label: "app.filecaddy.pump.\(label)")
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let finished = Flag()
            input.requestMediaDataWhenReady(on: queue) {
                if finished.isSet { return }
                while input.isReadyForMoreMediaData {
                    if cancelled.isSet {
                        finished.set()
                        input.markAsFinished()
                        continuation.resume()
                        return
                    }
                    guard let sample = output.copyNextSampleBuffer() else {
                        finished.set()
                        input.markAsFinished()
                        continuation.resume()
                        return
                    }
                    onSample(sample)
                    var written = sample
                    if let transform {
                        guard let replaced = transform(sample) else {
                            cancelled.set()
                            finished.set()
                            input.markAsFinished()
                            continuation.resume()
                            return
                        }
                        written = replaced
                    }
                    if !input.append(written) {
                        finished.set()
                        continuation.resume()
                        return
                    }
                }
            }
        }
    }
}

// MARK: - Audio

enum AudioSettings {
    /// 16-bit little-endian interleaved PCM, as read from an AVAssetReader.
    static func readerPCM(sampleRate: Double, channels: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
    }

    /// 16-bit interleaved PCM for WAV (little-endian) or AIFF (big-endian) files.
    static func filePCM(sampleRate: Double, channels: Int, bigEndian: Bool) -> [String: Any] {
        var s = readerPCM(sampleRate: sampleRate, channels: channels)
        s[AVLinearPCMIsBigEndianKey] = bigEndian
        return s
    }

    /// Sample rates AAC accepts, closest to the source without going above 48 kHz.
    static func aacSampleRate(for source: Double) -> Double {
        if source >= 48_000 { return 48_000 }
        if source >= 44_100 { return 44_100 }
        for r in [32_000.0, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000] where source >= r { return r }
        return 44_100
    }

    /// The AAC bitrate (bits per second) nearest to `requested` that the encoder accepts at this
    /// sample rate and channel count. A 22 kHz mono voice recording can't take 256 kbps, for example,
    /// and asking for it makes the encoder refuse the whole file.
    static func aacBitrate(requested: Int, sampleRate: Double, channels: Int) -> Int {
        guard let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                      channels: AVAudioChannelCount(max(1, channels)), interleaved: false),
              let aac = AVAudioFormat(settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate,
                                                 AVNumberOfChannelsKey: max(1, channels)]),
              let converter = AVAudioConverter(from: pcm, to: aac),
              let rates = converter.applicableEncodeBitRates?.map(\.intValue).filter({ $0 > 0 }), !rates.isEmpty
        else { return requested }
        return rates.filter { $0 <= requested }.max() ?? rates.min() ?? requested
    }
}

/// Decodes the audio of any AVFoundation-readable file (including video) into a WAV or AIFF.
enum PCMExtractor {
    static func extract(_ source: MediaSource, to url: URL, fileType: AVFileType, timeRange: CMTimeRange? = nil,
                        progress: @escaping ProgressSink) async throws {
        guard !source.audioTracks.isEmpty else {
            throw ToolFailure("“\(source.url.lastPathComponent)” has no audio track.")
        }
        try? FileManager.default.removeItem(at: url)
        let rate = source.audioSampleRate >= 48_000 ? 48_000.0 : 44_100.0
        let channels = source.audioChannels == 1 ? 1 : 2
        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: source.asset)
            writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        } catch {
            throw ToolFailure("Couldn't start processing “\(source.url.lastPathComponent)”: \(error.localizedDescription)")
        }
        if let timeRange { reader.timeRange = timeRange }
        let output = AVAssetReaderAudioMixOutput(audioTracks: source.audioTracks, audioSettings: AudioSettings.readerPCM(sampleRate: rate, channels: channels))
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: AudioSettings.filePCM(sampleRate: rate, channels: channels, bigEndian: fileType == .aiff))
        input.expectsMediaDataInRealTime = false
        guard reader.canAdd(output), writer.canAdd(input) else {
            throw ToolFailure("Couldn't decode the audio of “\(source.url.lastPathComponent)”.")
        }
        reader.add(output)
        writer.add(input)
        let length = timeRange.map { $0.duration.seconds } ?? source.duration
        try await MediaPump.run(reader: reader, writer: writer, pairs: [(output, input)], start: timeRange?.start ?? .zero,
                                duration: length, sourceName: source.url.lastPathComponent, progress: progress)
    }
}

/// Audio-file → audio-file conversion with AVAudioFile + AVAudioConverter (handles rate/channel changes).
enum AudioTranscoder {
    static func convert(_ input: URL, to output: URL, settings: [String: Any], progress: ProgressSink) throws {
        let inFile: AVAudioFile
        do {
            inFile = try AVAudioFile(forReading: input)
        } catch {
            if MediaSource.ffmpegOnlyExtensions.contains(input.pathExtension.lowercased()) { throw MediaSource.ffmpegFailure(input) }
            throw ToolFailure("Couldn't open “\(input.lastPathComponent)” as audio.", suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
        try? FileManager.default.removeItem(at: output)
        let outFile: AVAudioFile
        do {
            outFile = try AVAudioFile(forWriting: output, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            throw ToolFailure("Couldn't create “\(output.lastPathComponent)”: \(error.localizedDescription)")
        }
        let inFormat = inFile.processingFormat
        let outFormat = outFile.processingFormat
        let total = Double(max(1, inFile.length))
        let chunk: AVAudioFrameCount = 32_768
        guard let inBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: chunk) else {
            throw ToolFailure("Not enough memory to convert this audio.")
        }

        if inFormat.sampleRate == outFormat.sampleRate && inFormat.channelCount == outFormat.channelCount
            && inFormat.commonFormat == outFormat.commonFormat && inFormat.isInterleaved == outFormat.isInterleaved {
            while inFile.framePosition < inFile.length {
                try Task.checkCancellation()
                do { try inFile.read(into: inBuffer, frameCount: chunk) } catch { break }
                if inBuffer.frameLength == 0 { break }
                try outFile.write(from: inBuffer)
                progress(Double(inFile.framePosition) / total)
            }
            return
        }

        guard let converter = AVAudioConverter(from: inFormat, to: outFormat) else {
            throw ToolFailure("Can't convert this audio's format.")
        }
        converter.downmix = true
        let outCapacity = AVAudioFrameCount(Double(chunk) * outFormat.sampleRate / inFormat.sampleRate) + 4_096
        let reachedEnd = MediaPump.Flag()
        while true {
            try Task.checkCancellation()
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: outCapacity) else {
                throw ToolFailure("Not enough memory to convert this audio.")
            }
            var conversionError: NSError?
            let status = converter.convert(to: outBuffer, error: &conversionError) { packets, inputStatus in
                if reachedEnd.isSet {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try inFile.read(into: inBuffer, frameCount: min(packets, chunk))
                } catch {
                    reachedEnd.set()
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                if inBuffer.frameLength == 0 {
                    reachedEnd.set()
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                inputStatus.pointee = .haveData
                return inBuffer
            }
            if status == .error {
                throw ToolFailure("Audio conversion failed: \(conversionError?.localizedDescription ?? "unknown error").")
            }
            if outBuffer.frameLength > 0 { try outFile.write(from: outBuffer) }
            progress(Double(inFile.framePosition) / total)
            if status == .endOfStream || (status == .inputRanDry && reachedEnd.isSet) { break }
        }
    }

    /// Frame-exact copy of a section of an uncompressed/lossless file (WAV, AIFF, CAF, FLAC), same format.
    static func copySection(_ input: URL, to output: URL, start: Double, end: Double, progress: ProgressSink) throws {
        let inFile: AVAudioFile
        do { inFile = try AVAudioFile(forReading: input) } catch { throw ToolFailure.unreadable(input) }
        let rate = inFile.fileFormat.sampleRate
        let first = AVAudioFramePosition((start * rate).rounded())
        let last = min(inFile.length, AVAudioFramePosition((end * rate).rounded()))
        guard last > first else { throw ToolFailure("The selected section is empty.") }
        try? FileManager.default.removeItem(at: output)
        let format = inFile.processingFormat
        let outFile = try AVAudioFile(forWriting: output, settings: inFile.fileFormat.settings,
                                      commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        let chunk: AVAudioFrameCount = 32_768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw ToolFailure("Not enough memory to trim this audio.")
        }
        inFile.framePosition = first
        while inFile.framePosition < last {
            try Task.checkCancellation()
            let want = AVAudioFrameCount(min(Int64(chunk), last - inFile.framePosition))
            try inFile.read(into: buffer, frameCount: want)
            if buffer.frameLength == 0 { break }
            try outFile.write(from: buffer)
            progress(Double(inFile.framePosition - first) / Double(last - first))
        }
    }
}

// MARK: - Export sessions

enum Exporter {
    /// Runs an AVAssetExportSession (macOS 14-compatible), with progress and cancellation.
    static func export(_ asset: AVAsset, preset: String, to url: URL, fileType: AVFileType,
                       timeRange: CMTimeRange? = nil, metadata: [AVMetadataItem]? = nil,
                       progress: @escaping ProgressSink) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ToolFailure("This file can't be exported that way.")
        }
        guard session.supportedFileTypes.contains(fileType) else {
            throw ToolFailure("This file can't be saved as .\(url.pathExtension) without re-encoding.")
        }
        try? FileManager.default.removeItem(at: url)
        session.outputURL = url
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true
        if let timeRange { session.timeRange = timeRange }
        if let metadata, !metadata.isEmpty { session.metadata = metadata }

        let poller = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { poller.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                // Some files make AVFoundation raise an Objective-C exception here instead of failing,
                // which would end the app. Turn it into an error so the tool can fall back or explain.
                let raised = FCExceptionCatcher.run {
                    session.exportAsynchronously {
                        switch session.status {
                        case .completed:
                            continuation.resume()
                        case .cancelled:
                            continuation.resume(throwing: CancellationError())
                        default:
                            continuation.resume(throwing: ToolFailure(
                                "Export failed: \(session.error?.localizedDescription ?? "unknown error").",
                                suggestion: "The file may use a codec that can't be copied into this format."))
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

    /// A composition holding only the source's audio tracks (for passthrough audio export).
    static func audioOnlyComposition(_ source: MediaSource) throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        let range = CMTimeRange(start: .zero, duration: source.durationTime)
        for track in source.audioTracks {
            guard let t = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try t.insertTimeRange(range, of: track, at: .zero)
        }
        return composition
    }

    /// A composition with the source's video track only (for "remove audio" passthrough).
    static func videoOnlyComposition(_ source: MediaSource) throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        guard let video = source.video,
              let t = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("“\(source.url.lastPathComponent)” has no video.")
        }
        try t.insertTimeRange(CMTimeRange(start: .zero, duration: source.durationTime), of: video.track, at: .zero)
        t.preferredTransform = video.transform
        return composition
    }
}

/// Progress across several sequential passes (fit-under attempts): pass i of n maps into its slice.
final class PassProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var pass = 0
    private let passes: Int
    private let sink: ProgressSink

    init(passes: Int, sink: @escaping ProgressSink) {
        self.passes = max(1, passes)
        self.sink = sink
    }

    func nextPass() { lock.lock(); pass += 1; lock.unlock() }

    var sinkForCurrentPass: ProgressSink {
        lock.lock(); let p = min(pass, passes - 1); lock.unlock()
        let n = Double(passes), sink = self.sink
        return { f in sink(min(0.99, (Double(p) + f) / n)) }
    }
}
