import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import FitCore

/// Reverse Video & Audio: plays a clip or a sound backwards, or forwards then backwards
/// (boomerang). Memory stays flat however long the file is:
///
/// - Picture: decoded a chunk at a time from the end (`ReversePlan` in FitCore sizes the chunks;
///   each reader starts at the keyframe before its chunk). A chunk's frames go to a temporary file
///   on disk as raw 4:2:0 planes, then come back out last to first into the encoder, each keeping
///   its own duration. At most one chunk (about 512 MB) is on disk at a time.
/// - Sound: decoded once to a temporary file of samples, then read back in blocks from the end,
///   each block reversed (`ReversePlan.reversedChannels`), and encoded.
///
/// Loop Video is separate and unchanged: it repeats a clip forwards without re-encoding.
public struct ReverseMediaTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// Backwards from the end to the start.
            case reverse
            /// Forwards, then backwards: twice as long, ends where it starts.
            case boomerang
        }

        public var mode: Mode = .reverse
        /// Keep the sound, played backwards too. Off makes a silent video.
        public var keepSound: Bool = true
        public var codec: VideoCodec = .h264

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var silent = Options(); silent.keepSound = false
            var boomerang = Options(); boomerang.mode = .boomerang
            var silentBoomerang = boomerang; silentBoomerang.keepSound = false
            return [
                ToolPreset("Reverse", detail: "Picture and sound backwards", Options()),
                ToolPreset("Reverse without sound", detail: "A silent, backwards video", silent),
                ToolPreset("Boomerang", detail: "Forwards, then backwards", boomerang),
                ToolPreset("Silent boomerang", detail: "Forwards then backwards, no sound", silentBoomerang),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "reverse-media",
        name: "Reverse Video & Audio",
        summary: "Play a video or a sound backwards, or forwards then backwards like a boomerang.",
        categories: [.video, .audio],
        accepts: [.video, .audio],
        keywords: ["reverse video", "reverse audio", "backwards", "play backwards", "rewind", "boomerang", "reverse song",
                   "reverse clip", "reverse mp4", "reverse sound"],
        pickerRank: 62,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let source = try await MediaSource.load(input)
        try source.requireDuration()
        let boomerang = o.mode == .boomerang
        let suffix = boomerang ? "-boomerang" : "-reversed"

        guard let video = source.video else {
            // An audio file.
            guard !source.audioTracks.isEmpty else { throw ToolFailure("“\(input.lastPathComponent)” has no sound to reverse.") }
            guard o.keepSound else {
                throw ToolFailure("“\(input.lastPathComponent)” is a sound file, so without its sound there'd be nothing left.",
                                  suggestion: "Turn on Keep the sound.")
            }
            let plan = AudioOutputPlan.make(for: source)
            let output = job.output(for: input, suffix: suffix, ext: plan.ext)
            job.status(boomerang ? "Playing it forwards, then backwards…" : "Reversing the sound…")
            try AudioReverser.write(source, sampleRate: plan.sampleRate, channels: plan.channels, settings: plan.settings, to: output,
                                    boomerang: boomerang, scratch: job.scratchFile(ext: "raw"), progress: job.progress)
            var notes = [boomerang ? "Forwards, then backwards: \(TimeCode.format((source.duration * 2).rounded()))." : "Reversed."]
            if let note = plan.note { notes.append(note) }
            return ToolProduct(file: output, notes: notes, detail: plan.detail)
        }

        let withSound = o.keepSound && !source.audioTracks.isEmpty
        let (fileType, ext) = CompositionExport.container(for: input)
        let output = job.output(for: input, suffix: suffix, ext: ext)
        let pictureURL = withSound ? job.scratchFile(ext: ext) : output
        let pictureShare = withSound ? 0.88 : 1.0

        job.status(boomerang ? "Playing it forwards, then backwards…" : "Reversing the picture…")
        let picture = try await VideoReverser(source: source, video: video, codec: o.codec, fileType: fileType, to: pictureURL,
                                              cache: job.scratchFile(ext: "frames"))
        try await picture.run(boomerang: boomerang) { job.progress($0 * pictureShare) }

        var notes = [boomerang ? "Forwards, then backwards: \(picture.frames) frames, \(TimeCode.format((picture.length * 2).rounded()))."
                               : "Reversed \(picture.frames) frames."]
        if withSound {
            job.status("Reversing the sound…")
            let plan = AudioOutputPlan.make(for: source)
            let sound = job.scratchFile(ext: "m4a")
            defer { try? FileManager.default.removeItem(at: sound) }
            try AudioReverser.write(source, sampleRate: plan.sampleRate, channels: plan.channels, settings: plan.settings, to: sound,
                                    boomerang: boomerang, scratch: job.scratchFile(ext: "raw")) { job.progress(pictureShare + $0 * 0.08) }
            let reversed = try await MediaSource.load(pictureURL)
            try await SoundtrackSwap.replaceAudio(of: reversed, with: sound, to: output, fileType: fileType) { job.progress(0.96 + $0 * 0.04) }
            try? FileManager.default.removeItem(at: pictureURL)
        } else if o.keepSound {
            notes.append("“\(input.lastPathComponent)” has no sound, so the result is silent.")
        }
        job.progress(1)
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(o.codec) + (withSound ? " · AAC sound" : ""))
    }
}

// MARK: - Sound

enum AudioReverser {
    /// Frames per block read back from the end.
    static let blockFrames = 65_536

    /// Decodes the sound once to `scratch` (interleaved 32-bit floats), then writes it backwards
    /// to `url` (forwards first, for a boomerang). Returns the frames in one direction.
    @discardableResult
    static func write(_ source: MediaSource, sampleRate: Double, channels: Int, settings: [String: Any], to url: URL,
                      boomerang: Bool, scratch: URL, progress: @escaping ProgressSink) throws -> Int {
        let ch = max(1, channels)
        let writer = try PCMFileWriter(url: url, settings: settings)
        defer { try? FileManager.default.removeItem(at: scratch) }
        guard FileManager.default.createFile(atPath: scratch.path, contents: nil),
              let out = try? FileHandle(forWritingTo: scratch) else {
            throw ToolFailure("Couldn't make a temporary file for the sound.", suggestion: "Check there's free space on the disk.")
        }
        var frames = 0
        do {
            try PCMDecoder.read(source, sampleRate: sampleRate, channels: ch, progress: { progress($0 * 0.5) }) { block in
                guard let n = block.first?.count, n > 0 else { return }
                if boomerang { try writer.write(block) }
                var interleaved = [Float](repeating: 0, count: n * ch)
                interleaved.withUnsafeMutableBufferPointer { dst in
                    for c in 0..<ch {
                        let src = block[min(c, block.count - 1)]
                        src.withUnsafeBufferPointer { s in
                            var i = c
                            for f in 0..<min(n, s.count) {
                                dst[i] = s[f]
                                i += ch
                            }
                        }
                    }
                }
                try out.write(contentsOf: interleaved.withUnsafeBufferPointer { Data(buffer: $0) })
                frames += n
            }
            try out.close()
        } catch let error as ToolFailure {
            try? out.close()
            throw error
        } catch is CancellationError {
            try? out.close()
            throw CancellationError()
        } catch {
            try? out.close()
            throw ToolFailure("Couldn't write the temporary sound file: \(error.localizedDescription)",
                              suggestion: "Check there's free space on the disk.")
        }

        guard let input = try? FileHandle(forReadingFrom: scratch) else { throw ToolFailure("Couldn't read the temporary sound file back.") }
        defer { try? input.close() }
        let blocks = ReversePlan.blocks(total: frames, size: blockFrames)
        let frameBytes = ch * MemoryLayout<Float>.size
        for (k, range) in blocks.enumerated() {
            try Task.checkCancellation()
            let byteCount = range.count * frameBytes
            let data: Data
            do {
                try input.seek(toOffset: UInt64(range.lowerBound * frameBytes))
                guard let read = try input.read(upToCount: byteCount), read.count == byteCount else {
                    throw ToolFailure("The temporary sound file was cut short.")
                }
                data = read
            } catch let failure as ToolFailure {
                throw failure
            } catch {
                throw ToolFailure("Couldn't read the temporary sound file back: \(error.localizedDescription)")
            }
            var floats = [Float](repeating: 0, count: range.count * ch)
            _ = floats.withUnsafeMutableBytes { data.copyBytes(to: $0) }
            try writer.write(ReversePlan.reversedChannels(floats, channels: ch))
            progress(0.5 + 0.5 * Double(k + 1) / Double(max(1, blocks.count)))
        }
        writer.close()
        return frames
    }
}

// MARK: - Picture

/// Writes a video's frames backwards (after its frames forwards, for a boomerang).
final class VideoReverser {
    let source: MediaSource
    let video: VideoTrackInfo
    let codec: VideoCodec
    let fileType: AVFileType
    let url: URL
    let cacheURL: URL
    /// Where the track's media starts, and how long it is.
    let start: CMTime
    let length: Double
    private(set) var frames = 0

    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var frameLayout: FrameLayout?
    /// Where the written video ends: the clip, twice over for a boomerang.
    private var sessionEnd = 0.0

    init(source: MediaSource, video: VideoTrackInfo, codec: VideoCodec, fileType: AVFileType, to url: URL, cache: URL) async throws {
        self.source = source
        self.video = video
        self.codec = codec
        self.fileType = fileType
        self.url = url
        self.cacheURL = cache
        let range = try await video.track.load(.timeRange)
        let duration = range.duration.isNumeric && range.duration.seconds > 0 ? range.duration : source.durationTime
        start = range.start.isNumeric ? range.start : .zero
        length = duration.seconds
        guard length.isFinite, length > 0.01 else {
            throw ToolFailure("“\(source.url.lastPathComponent)” has no playable picture.")
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: cacheURL)
    }

    /// How a decoded frame's planes are laid out, so it can be stored as plain bytes.
    struct FrameLayout: Equatable {
        let width: Int
        let height: Int
        /// Bytes per row and rows of each plane, as stored (no padding).
        let rowBytes: [Int]
        let rows: [Int]
        var bytes: Int { zip(rowBytes, rows).reduce(0) { $0 + $1.0 * $1.1 } }

        init(_ pb: CVPixelBuffer) {
            width = CVPixelBufferGetWidth(pb)
            height = CVPixelBufferGetHeight(pb)
            let planes = max(1, CVPixelBufferGetPlaneCount(pb))
            var rb: [Int] = [], r: [Int] = []
            for p in 0..<planes {
                if CVPixelBufferIsPlanar(pb) {
                    // Biplanar 4:2:0: plane 0 is one byte a pixel, plane 1 two bytes (Cb, Cr) per pair.
                    rb.append(CVPixelBufferGetWidthOfPlane(pb, p) * (p == 0 ? 1 : 2))
                    r.append(CVPixelBufferGetHeightOfPlane(pb, p))
                } else {
                    rb.append(CVPixelBufferGetBytesPerRow(pb))
                    r.append(CVPixelBufferGetHeight(pb))
                }
            }
            rowBytes = rb
            rows = r
        }
    }

    static let pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    /// Decoded picture held on disk per chunk. Tests make it small to cross many chunk boundaries.
    static var chunkBudgetBytes = ReversePlan.chunkBudgetBytes

    func run(boomerang: Bool, progress: @escaping ProgressSink) async throws {
        sessionEnd = boomerang ? length * 2 : length
        do {
            let reverseShare = boomerang ? 0.65 : 1.0
            if boomerang {
                try await forwards { progress($0 * 0.35) }
            }
            try await backwards(offset: boomerang ? length : 0) { progress((1 - reverseShare) + $0 * reverseShare) }
            try await finish()
        } catch {
            writer?.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    // MARK: Reading

    private func openReader(from: Double, to: Double?) throws -> (AVAssetReader, AVAssetReaderTrackOutput) {
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: source.asset) } catch { throw ToolFailure.unreadable(source.url) }
        let begin = CMTimeAdd(start, CMTime(seconds: from, preferredTimescale: 90_000))
        if let to {
            reader.timeRange = CMTimeRange(start: begin, end: CMTimeAdd(start, CMTime(seconds: to, preferredTimescale: 90_000)))
        }
        let output = AVAssetReaderTrackOutput(track: video.track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: Self.pixelFormat,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ToolFailure("Couldn't read the picture of “\(source.url.lastPathComponent)”.") }
        reader.add(output)
        guard reader.startReading() else {
            throw ToolFailure("Couldn't read “\(source.url.lastPathComponent)”: \(MediaPump.describe(reader.error)).",
                              suggestion: "Check it plays in QuickTime Player; it may be damaged.")
        }
        return (reader, output)
    }

    private func checkFinished(_ reader: AVAssetReader) throws {
        if reader.status == .failed {
            throw ToolFailure("Couldn't read “\(source.url.lastPathComponent)”: \(MediaPump.describe(reader.error)).",
                              suggestion: "Check it plays to the end in QuickTime Player; it may be damaged.")
        }
    }

    private func seconds(_ sample: CMSampleBuffer) -> Double {
        CMTimeSubtract(CMSampleBufferGetPresentationTimeStamp(sample), start).seconds
    }

    /// The whole picture as it is, for the first half of a boomerang.
    private func forwards(progress: ProgressSink) async throws {
        let (reader, output) = try openReader(from: 0, to: nil)
        defer { if reader.status == .reading { reader.cancelReading() } }
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
            let t = seconds(sample)
            guard t.isFinite, t >= -0.0001, t < length - 0.0001 else { continue }
            try await append(pb, at: max(0, t))
            progress(min(1, t / length))
        }
        try checkFinished(reader)
    }

    /// The picture backwards, a chunk at a time from the end, placed from `offset` seconds.
    private func backwards(offset: Double, progress: ProgressSink) async throws {
        let estimate = FrameLayoutEstimate.bytes(width: Int(video.naturalSize.width), height: Int(video.naturalSize.height))
        let perChunk = ReversePlan.framesPerChunk(frameBytes: estimate, budget: Self.chunkBudgetBytes)
        let chunkSeconds = Double(perChunk) / max(1, video.frameRate)
        let chunks = ReversePlan.chunks(duration: length, chunkSeconds: chunkSeconds)
        var following = length
        for (k, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            let (reader, output) = try openReader(from: chunk.start, to: chunk.end)
            let cache = try FrameCache(url: cacheURL)
            var times: [Double] = []
            do {
                defer { if reader.status == .reading { reader.cancelReading() } }
                while let sample = output.copyNextSampleBuffer() {
                    try Task.checkCancellation()
                    guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
                    let t = seconds(sample)
                    // A frame belongs to the chunk its start falls in (a reader also hands over the frame
                    // that overlaps its start, which the chunk before has already taken).
                    guard t.isFinite, t >= chunk.start - 0.0001, t < chunk.end - 0.0001 else { continue }
                    try cache.store(pb, layout: try checkedLayout(for: pb))
                    times.append(t)
                }
                try checkFinished(reader)
            }
            // Frames come in playing order; make sure, then hand them over last to first.
            let order = times.indices.sorted { times[$0] < times[$1] }
            let sortedTimes = order.map { times[$0] }
            let placed = ReversePlan.reversedTimes(sortedTimes, following: following, total: length)
            if let layout = frameLayout, !order.isEmpty {
                let target = try makeBuffer(layout)
                for (j, index) in order.reversed().enumerated() {
                    try Task.checkCancellation()
                    let pb = try cache.load(index, layout: layout, into: target.next())
                    try await append(pb, at: offset + placed[j])
                }
            }
            cache.close()
            if let first = sortedTimes.first { following = first }
            progress(Double(k + 1) / Double(chunks.count))
        }
    }

    // MARK: Writing

    private func checkedLayout(for pb: CVPixelBuffer) throws -> FrameLayout {
        let here = FrameLayout(pb)
        if let known = frameLayout {
            guard here == known else {
                throw ToolFailure("“\(source.url.lastPathComponent)” changes size partway, so it can't be reversed here.",
                                  suggestion: "Convert it with Convert Video first, then reverse that.")
            }
            return known
        }
        frameLayout = here
        return here
    }

    /// Fresh pixel buffers for frames read back from the cache (from the writer's pool when it has one).
    private func makeBuffer(_ layout: FrameLayout) throws -> BufferSource {
        try startWriter(width: layout.width, height: layout.height)
        return BufferSource(pool: adaptor?.pixelBufferPool, width: layout.width, height: layout.height)
    }

    private func startWriter(width: Int, height: Int) throws {
        guard writer == nil else { return }
        try? FileManager.default.removeItem(at: url)
        let w: AVAssetWriter
        do { w = try AVAssetWriter(outputURL: url, fileType: fileType) } catch {
            throw ToolFailure("Couldn't start writing the video: \(MediaPump.describe(error)).")
        }
        let fps = max(1, min(video.frameRate, 120))
        let size = CGSize(width: width, height: height)
        let floor = VideoMath.bitrate(bitsPerPixel: 0.08, size: size, fps: fps)
        let ceiling = VideoMath.bitrate(bitsPerPixel: 0.6, size: size, fps: fps)
        let bitrate = video.dataRate > 0 ? min(max(video.dataRate, floor), ceiling) : VideoMath.bitrate(bitsPerPixel: 0.15, size: size, fps: fps)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: Int(bitrate),
            AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
            AVVideoMaxKeyFrameIntervalKey: max(1, Int((fps * 2).rounded())),
        ]
        if codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec.avCodec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        input.transform = video.transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Self.pixelFormat,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard w.canAdd(input) else {
            throw ToolFailure("This Mac can't encode \(codec.title) at \(width)×\(height).", suggestion: "Choose H.264.")
        }
        w.add(input)
        if !source.metadata.isEmpty { w.metadata = source.metadata.filter { $0.commonKey != .commonKeyLocation } }
        guard w.startWriting() else {
            throw ToolFailure("Couldn't start writing the video: \(MediaPump.describe(w.error)).")
        }
        w.startSession(atSourceTime: .zero)
        writer = w
        self.input = input
        self.adaptor = adaptor
    }

    private func append(_ pb: CVPixelBuffer, at seconds: Double) async throws {
        if writer == nil { try startWriter(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)) }
        guard let writer, let input, let adaptor else { return }
        try await GIFToVideoTool.waitUntilReady(input, writer)
        let time = CMTime(seconds: seconds, preferredTimescale: 90_000)
        guard adaptor.append(pb, withPresentationTime: time) else {
            throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
        }
        frames += 1
    }

    private func finish() async throws {
        guard let writer, let input, frames > 0 else {
            throw ToolFailure("“\(source.url.lastPathComponent)” has no picture frames to reverse.")
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: sessionEnd, preferredTimescale: 90_000))
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ToolFailure("Encoding failed: \(MediaPump.describe(writer.error)).")
        }
    }
}

/// Bytes of a 4:2:0 frame before it's decoded, for sizing chunks.
enum FrameLayoutEstimate {
    static func bytes(width: Int, height: Int) -> Int { max(1, width * height * 3 / 2) }
}

/// Pixel buffers to fill, from a pool when there is one.
struct BufferSource {
    let pool: CVPixelBufferPool?
    let width: Int
    let height: Int

    func next() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
        if buffer == nil {
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, VideoReverser.pixelFormat,
                                [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
        }
        guard let buffer else { throw ToolFailure("Not enough memory for the video frames.") }
        return buffer
    }
}

/// One chunk's decoded frames in a temporary file, as plain plane bytes, read back by index.
final class FrameCache {
    private let url: URL
    private let handle: FileHandle
    private var count = 0
    private var scratch: [UInt8] = []

    init(url: URL) throws {
        self.url = url
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forUpdating: url) else {
            throw ToolFailure("Couldn't make a temporary file for the video frames.", suggestion: "Check there's free space on the disk.")
        }
        self.handle = handle
    }

    func close() {
        try? handle.close()
        try? FileManager.default.removeItem(at: url)
    }

    func store(_ pb: CVPixelBuffer, layout: VideoReverser.FrameLayout) throws {
        let total = layout.bytes
        if scratch.count != total { scratch = [UInt8](repeating: 0, count: total) }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        var offset = 0
        let planar = CVPixelBufferIsPlanar(pb)
        for p in 0..<layout.rowBytes.count {
            guard let base = planar ? CVPixelBufferGetBaseAddressOfPlane(pb, p) : CVPixelBufferGetBaseAddress(pb) else {
                throw ToolFailure("Couldn't read a video frame.")
            }
            let stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(pb, p) : CVPixelBufferGetBytesPerRow(pb)
            let rowBytes = layout.rowBytes[p]
            scratch.withUnsafeMutableBytes { dst in
                for y in 0..<layout.rows[p] {
                    memcpy(dst.baseAddress! + offset + y * rowBytes, base + y * stride, min(rowBytes, stride))
                }
            }
            offset += rowBytes * layout.rows[p]
        }
        do {
            try handle.seek(toOffset: UInt64(count) * UInt64(total))
            try handle.write(contentsOf: Data(scratch))
        } catch {
            throw ToolFailure("Couldn't save video frames to a temporary file: \(error.localizedDescription)",
                              suggestion: "Reversing needs some free disk space for a moment (up to about 600 MB). Free some up and try again.")
        }
        count += 1
    }

    func load(_ index: Int, layout: VideoReverser.FrameLayout, into pb: CVPixelBuffer) throws -> CVPixelBuffer {
        let total = layout.bytes
        let data: Data
        do {
            try handle.seek(toOffset: UInt64(index) * UInt64(total))
            guard let read = try handle.read(upToCount: total), read.count == total else {
                throw ToolFailure("A temporary video frame was cut short.")
            }
            data = read
        } catch let failure as ToolFailure {
            throw failure
        } catch {
            throw ToolFailure("Couldn't read video frames back: \(error.localizedDescription)")
        }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        let planar = CVPixelBufferIsPlanar(pb)
        var offset = 0
        try data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
            for p in 0..<layout.rowBytes.count {
                guard let base = planar ? CVPixelBufferGetBaseAddressOfPlane(pb, p) : CVPixelBufferGetBaseAddress(pb) else {
                    throw ToolFailure("Couldn't make a video frame.")
                }
                let stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(pb, p) : CVPixelBufferGetBytesPerRow(pb)
                let rowBytes = layout.rowBytes[p]
                let rows = min(layout.rows[p], planar ? CVPixelBufferGetHeightOfPlane(pb, p) : CVPixelBufferGetHeight(pb))
                for y in 0..<rows {
                    memcpy(base + y * stride, src.baseAddress! + offset + y * rowBytes, min(rowBytes, stride))
                }
                offset += rowBytes * layout.rows[p]
            }
        }
        return pb
    }
}
