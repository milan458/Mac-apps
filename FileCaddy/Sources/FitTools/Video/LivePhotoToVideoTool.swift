import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import FitCore
import ImageIO

/// Live Photo to Video: turns Live Photos exported from Photos (the HEIC or JPG plus the MOV that
/// share a content identifier) into an MP4, a GIF, a loop or a boomerang to share anywhere.
/// A lone Live Photo MOV works too. Picking straight from the Photos library isn't in this
/// version: export the Live Photos first (File > Export > Export Unmodified Original).
public struct LivePhotoToVideoTool: FileTool {
    public struct Options: ToolOptions {
        /// "mp4", "gif", "loop", "boomerang" (MP4) or "boomerangGif".
        public var output: String = "mp4"
        /// Loop: how many times the clip plays.
        public var loops: Int = 3
        /// GIFs: width in pixels.
        public var gifWidth: Int = 480
        /// MP4 and loop: keep the sound.
        public var keepSound: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var gif = Options(); gif.output = "gif"
            var loop = Options(); loop.output = "loop"
            var boomerang = Options(); boomerang.output = "boomerang"
            var boomerangGif = Options(); boomerangGif.output = "boomerangGif"; boomerangGif.gifWidth = 400
            return [
                ToolPreset("MP4 video", detail: "Plays anywhere, with sound", Options()),
                ToolPreset("GIF", detail: "For messages and chats", gif),
                ToolPreset("Loop", detail: "Plays three times in a row", loop),
                ToolPreset("Boomerang", detail: "Forwards then backwards, MP4", boomerang),
                ToolPreset("Boomerang GIF", detail: "Forwards then backwards, GIF", boomerangGif),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "live-photo-to-video",
        name: "Live Photo to Video",
        summary: "Turn Live Photos exported from Photos into MP4 videos, GIFs, loops or boomerangs to share anywhere.",
        categories: [.video],
        accepts: [.video, .image],
        mode: .combine,
        keywords: ["live photo to video", "live photo", "live photos", "live photo to gif", "heic mov", "iphone", "boomerang",
                   "loop", "motion photo", "share live photo"],
        pickerRank: 52,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let mode = o.output
        guard ["mp4", "gif", "loop", "boomerang", "boomerangGif"].contains(mode) else {
            throw ToolFailure("“\(o.output)” isn't an output choice.", suggestion: "Use mp4, gif, loop, boomerang or boomerangGif.")
        }
        let movieURLs = job.inputs.filter { FileKind.of($0) == .video }
        let photoURLs = job.inputs.filter { FileKind.of($0) == .image }
        guard !movieURLs.isEmpty else {
            throw ToolSkip("Add the movie part of each Live Photo too. In Photos, choose File > Export > Export Unmodified Original to get the photo and its .MOV together.")
        }
        var movies: [LivePhotoPairs.Part] = []
        for url in movieURLs {
            let identifier = await Self.movieIdentifier(url)
            movies.append(LivePhotoPairs.Part(url: url, identifier: identifier))
        }
        let photos = photoURLs.map { LivePhotoPairs.Part(url: $0, identifier: Self.photoIdentifier($0)) }
        let (pairs, lone) = LivePhotoPairs.pair(movies: movies, photos: photos)

        var files: [ProducedFile] = []
        var notes: [String] = []
        var failures: [ToolFailure] = []
        if !lone.isEmpty {
            let names = lone.prefix(3).map { "“\($0.lastPathComponent)”" }.joined(separator: ", ")
            notes.append("No movie came with \(names)\(lone.count > 3 ? " and \(lone.count - 3) more" : ""). Export them from Photos with File > Export > Export Unmodified Original to get the moving part.")
        }
        for (i, pair) in pairs.enumerated() {
            try Task.checkCancellation()
            let slice: ProgressSink = { f in job.progress((Double(i) + min(1, max(0, f))) / Double(pairs.count)) }
            do {
                let url = try await make(pair.movie, mode: mode, options: o, job: job, progress: slice)
                files.append(ProducedFile(url: url))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if pairs.count == 1 { throw error }
                let failure = (error as? ToolSkip).map { ToolFailure($0.reason) } ?? ToolFailure.from(error)
                failures.append(failure)
                notes.append("“\(pair.movie.lastPathComponent)” wasn't done: \(failure.message)")
            }
        }
        if files.isEmpty, let first = failures.first { throw first }
        let matched = pairs.filter { $0.photo != nil }.count
        if matched > 0 { notes.insert("\(matched) Live Photo\(matched == 1 ? "" : "s") matched with \(matched == 1 ? "its" : "their") photo.", at: 0) }
        let what: String
        switch mode {
        case "gif": what = "GIF"
        case "loop": what = "Loop · \(min(max(o.loops, 2), 20))×"
        case "boomerang": what = "Boomerang · H.264"
        case "boomerangGif": what = "Boomerang GIF"
        default: what = "MP4"
        }
        return ToolProduct(files: files, notes: notes, detail: what)
    }

    // MARK: Identifiers

    static func movieIdentifier(_ url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return nil }
        for item in items where item.identifier == .quickTimeMetadataContentIdentifier {
            if let value = try? await item.load(.stringValue), !value.isEmpty { return value }
        }
        return nil
    }

    static func photoIdentifier(_ url: URL) -> String? {
        let props = ImageIOSupport.properties(url)
        guard let apple = props[kCGImagePropertyMakerAppleDictionary] as? [String: Any] else { return nil }
        return apple["17"] as? String
    }

    // MARK: Making each one

    func make(_ movie: URL, mode: String, options o: Options, job: ToolJob<Options>, progress: @escaping ProgressSink) async throws -> URL {
        let source = try await MediaSource.load(movie)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let range = try await CompositionExport.range(of: video.track)
        guard range.duration > .zero else { throw ToolFailure("“\(movie.lastPathComponent)” has no playable picture.") }
        switch mode {
        case "gif":
            let fps = 15.0
            let width = min(max(o.gifWidth, 64), Int(video.displaySize.width))
            let frames = min(VideoToGIFTool.maxFrames, max(1, Int(range.duration.seconds * fps)))
            let out = job.output(for: movie, suffix: "", ext: "gif")
            try await VideoToGIFTool.render(source, display: video.displaySize, to: out, width: width, fps: fps, start: 0,
                                            frames: frames, loop: true, progress: progress)
            return out
        case "boomerang", "boomerangGif":
            return try await boomerang(source, video: video, duration: range.duration.seconds, gif: mode == "boomerangGif",
                                       options: o, job: job, progress: progress)
        default:
            let times = mode == "loop" ? min(max(o.loops, 2), 20) : 1
            return try await rewrap(source, video: video, range: range, times: times, sound: o.keepSound,
                                    suffix: mode == "loop" ? "-loop" : "", job: job, progress: progress)
        }
    }

    /// MP4 (or a loop) without re-encoding when the picture allows, else H.264.
    func rewrap(_ source: MediaSource, video: VideoTrackInfo, range: CMTimeRange, times: Int, sound: Bool, suffix: String,
                job: ToolJob<Options>, progress: @escaping ProgressSink) async throws -> URL {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't start the video.")
        }
        track.preferredTransform = video.transform
        let audio = sound ? source.audioTracks.first : nil
        let audioTrack = audio == nil ? nil : composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        do {
            var cursor = CMTime.zero
            for _ in 0..<times {
                try track.insertTimeRange(range, of: video.track, at: cursor)
                if let audio, let audioTrack {
                    let a = try await CompositionExport.range(of: audio)
                    let span = CMTimeMinimum(a.duration, range.duration)
                    if span > .zero { try audioTrack.insertTimeRange(CMTimeRange(start: a.start, duration: span), of: audio, at: cursor) }
                }
                cursor = cursor + range.duration
            }
        } catch {
            throw ToolFailure("Couldn't read “\(source.url.lastPathComponent)”: \(MediaPump.describe(error)).")
        }
        let out = job.output(for: source.url, suffix: suffix, ext: "mp4")
        do {
            try await CompositionExport.export(composition, preset: AVAssetExportPresetPassthrough, to: out, fileType: .mp4, progress: progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: out)
            try await CompositionExport.export(composition, preset: AVAssetExportPresetHighestQuality, to: out, fileType: .mp4, progress: progress)
        }
        return out
    }

    /// Forwards then backwards, twice, from frames grabbed at 30 fps.
    func boomerang(_ source: MediaSource, video: VideoTrackInfo, duration: Double, gif: Bool, options o: Options,
                   job: ToolJob<Options>, progress: @escaping ProgressSink) async throws -> URL {
        let fps = gif ? 15.0 : 30.0
        let count = max(2, min(gif ? 60 : 150, Int(duration * fps)))
        let order = LivePhotoPairs.boomerangFrames(count: count) + LivePhotoPairs.boomerangFrames(count: count)
        let display = video.displaySize
        let longest = gif ? Double(min(max(o.gifWidth, 64), 1080)) : 1920
        let scale = min(1, longest / Double(max(display.width, display.height)))
        let size = CGSize(width: VideoMath.even(Double(display.width) * scale), height: VideoMath.even(Double(display.height) * scale))
        let generator = VideoToGIFTool.frameGenerator(source, maxSize: size, tolerance: CMTime(seconds: 0.5 / fps, preferredTimescale: 600))

        // Frames are grabbed as they're needed (not all held in memory); a frame that can't be
        // read repeats the one before.
        var previous: CGImage?
        func frame(_ i: Int) async throws -> CGImage {
            let t = CMTime(seconds: min(duration - 0.01, Double(i) / fps), preferredTimescale: 600)
            if let image = try? await generator.image(at: t).image {
                previous = image
                return image
            }
            if let previous { return previous }
            throw ToolFailure("Couldn't read frames from “\(source.url.lastPathComponent)”.")
        }

        if gif {
            let out = job.output(for: source.url, suffix: "-boomerang", ext: "gif")
            let writer = try GIFWriter(url: out, frames: order.count, loop: true)
            for (n, k) in order.enumerated() {
                try Task.checkCancellation()
                writer.add(try await frame(k), delay: 1 / fps)
                progress(Double(n + 1) / Double(order.count))
            }
            try writer.finish()
            return out
        }

        let out = job.output(for: source.url, suffix: "-boomerang", ext: "mp4")
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let width = Int(size.width), height = Int(size.height)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: VideoMath.bitrate(bitsPerPixel: 0.15, size: size, fps: fps)],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { throw ToolFailure("Couldn't start writing the boomerang.") }
        writer.add(input)
        guard writer.startWriting() else {
            throw ToolFailure("Couldn't start writing the boomerang: \(MediaPump.describe(writer.error)).")
        }
        writer.startSession(atSourceTime: .zero)
        for (n, k) in order.enumerated() {
            try Task.checkCancellation()
            var waited = 0
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed { break }
                waited += 1
                if waited > 5_000 { throw ToolFailure("The video encoder stopped responding.") }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            let image = try await frame(k)
            guard writer.status != .failed, let buffer = Self.pixelBuffer(image, width: width, height: height, pool: adaptor.pixelBufferPool) else {
                writer.cancelWriting()
                throw ToolFailure("Encoding the boomerang failed: \(MediaPump.describe(writer.error)).")
            }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) else {
                writer.cancelWriting()
                throw ToolFailure("Encoding the boomerang failed: \(MediaPump.describe(writer.error)).")
            }
            progress(Double(n + 1) / Double(order.count))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ToolFailure("Encoding the boomerang failed: \(MediaPump.describe(writer.error)).")
        }
        return out
    }

    static func pixelBuffer(_ image: CGImage, width: Int, height: Int, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
        }
        guard let pb = buffer else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pb
    }
}
