import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import FitCore
import FitTools
import ImageIO
import XCTest

/// Generated audio/video fixtures (no binary files in the repo).
enum AVFixtures {
    /// A 1280×720, 30 fps H.264 movie with a moving pattern and (optionally) a mono AAC sine tone.
    /// `marked` draws a white left half and a black right half instead (to check rotations and flips);
    /// `keyFrameInterval` sets the frames between keyframes (passthrough cuts snap to them).
    static func movie(in dir: URL, name: String = "clip.mov", seconds: Double = 3, width: Int = 1280, height: Int = 720,
                      fps: Int32 = 30, audio: Bool = true, marked: Bool = false, keyFrameInterval: Int? = nil) async throws -> URL {
        // Once a movie with sound has stalled, later ones will too: skip at once instead of waiting again.
        if audio, let reason = audioStall { throw XCTSkip(reason) }
        let url = dir.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: name.hasSuffix(".mp4") ? .mp4 : .mov)
        var compression: [String: Any] = [AVVideoAverageBitRateKey: 8_000_000]
        if let keyFrameInterval { compression[AVVideoMaxKeyFrameIntervalKey] = keyFrameInterval }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
        ])
        videoIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(videoIn)

        var audioIn: AVAssetWriterInput?
        if audio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
            ])
            a.expectsMediaDataInRealTime = false
            writer.add(a)
            audioIn = a
        }

        XCTAssertTrue(writer.startWriting(), "fixture writer: \(String(describing: writer.error))")
        writer.startSession(atSourceTime: .zero)

        let totalFrames = Int(seconds * Double(fps))
        let sampleRate = 44_100
        let audioChunk = sampleRate / 10 // 0.1 s
        let totalAudio = Int(seconds * Double(sampleRate))
        var audioWritten = 0
        var frame = 0
        let deadline = Date().addingTimeInterval(45)

        // Interleave: audio up to the next frame's time, then the frame; whichever input is ready.
        while frame < totalFrames || (audioIn != nil && audioWritten < totalAudio) {
            if writer.status == .failed {
                // CI macOS VMs have no working video encoder; skip there rather than hang.
                throw XCTSkip("Video encoding isn't available on this machine: \(writer.error?.localizedDescription ?? "writer failed")")
            }
            guard Date() < deadline else {
                let reason = "Writing the sample video stalled (writer status \(writer.status.rawValue)); this machine likely can't encode video."
                if audio { audioStall = reason }
                throw XCTSkip(reason)
            }
            let frameTime = Double(frame) / Double(fps)
            let audioLeft = audioIn != nil && audioWritten < totalAudio
            let audioDue = audioLeft && (Double(audioWritten) / Double(sampleRate) <= frameTime || frame >= totalFrames)
            var progressed = false
            if audioDue, let audioIn, audioIn.isReadyForMoreMediaData {
                let count = min(audioChunk, totalAudio - audioWritten)
                XCTAssertTrue(audioIn.append(try sineBuffer(startFrame: audioWritten, count: count, sampleRate: sampleRate)))
                audioWritten += count
                progressed = true
            } else if frame < totalFrames, videoIn.isReadyForMoreMediaData {
                var buffer: CVPixelBuffer?
                if let pool = adaptor.pixelBufferPool {
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                } else {
                    // Some VMs never create the adaptor's pool; make the buffer directly.
                    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                        [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
                }
                guard let pb = buffer else { throw ToolFailure("fixture pixel buffer") }
                if marked { fillMarked(pb) } else { fill(pb, frame: frame) }
                XCTAssertTrue(adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)))
                frame += 1
                progressed = true
            } else if audioLeft, let audioIn, audioIn.isReadyForMoreMediaData {
                let count = min(audioChunk, totalAudio - audioWritten)
                XCTAssertTrue(audioIn.append(try sineBuffer(startFrame: audioWritten, count: count, sampleRate: sampleRate)))
                audioWritten += count
                progressed = true
            }
            if !progressed { try await Task.sleep(nanoseconds: 2_000_000) }
        }
        videoIn.markAsFinished()
        audioIn?.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "fixture writer: \(String(describing: writer.error))")
        return url
    }

    /// Set when a movie with sound stalled (CI VMs); movies without sound still work there.
    static var audioStall: String?

    /// A noisy BGRA strip two frames wide, built once. Rows are copied from it at shifting offsets,
    /// which keeps frames hard to compress (like real video) while staying fast in debug builds.
    static let noiseStrip: [UInt8] = {
        let pixels = 1280 * 2 * 2
        var out = [UInt8](repeating: 255, count: pixels * 4)
        var rng: UInt32 = 12_345
        for i in 0..<pixels {
            for c in 0..<3 {
                rng = rng &* 1_664_525 &+ 1_013_904_223
                out[i * 4 + c] = UInt8(truncatingIfNeeded: rng >> 24)
            }
        }
        return out
    }()

    static func fill(_ pb: CVPixelBuffer, frame: Int) {
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let width = CVPixelBufferGetWidth(pb), height = CVPixelBufferGetHeight(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        let rowBytes = width * 4
        let stripPixels = noiseStrip.count / 4
        noiseStrip.withUnsafeBytes { strip in
            for y in 0..<height {
                let offset = ((y &* 37 &+ frame &* 101) % max(1, stripPixels - width)) * 4
                memcpy(base + y * bytesPerRow, strip.baseAddress! + offset, min(rowBytes, strip.count - offset))
            }
        }
    }

    /// White left half, black right half.
    static func fillMarked(_ pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let width = CVPixelBufferGetWidth(pb), height = CVPixelBufferGetHeight(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        for y in 0..<height {
            let row = (base + y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let v: UInt8 = x < width / 2 ? 255 : 0
                row[x * 4] = v
                row[x * 4 + 1] = v
                row[x * 4 + 2] = v
                row[x * 4 + 3] = 255
            }
        }
    }

    /// 16-bit mono PCM sine tone (440 Hz) as a CMSampleBuffer.
    static func sineBuffer(startFrame: Int, count: Int, sampleRate: Int) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Float64(sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        var samples = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(startFrame + i) / Double(sampleRate)
            samples[i] = Int16(sin(2 * .pi * 440 * t) * 12_000)
        }
        let bytes = count * 2
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
                                           blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                           dataLength: bytes, flags: 0, blockBufferOut: &block)
        guard let block, let format else { throw ToolFailure("fixture audio buffer") }
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
        }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: count,
            presentationTimeStamp: CMTime(value: CMTimeValue(startFrame), timescale: CMTimeScale(sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &sample)
        guard let sample else { throw ToolFailure("fixture audio sample") }
        return sample
    }

    /// A 3-second stereo 44.1 kHz 16-bit WAV with a sine tone.
    static func wav(in dir: URL, name: String = "tone.wav", seconds: Double = 3) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let frames = AVAudioFrameCount(seconds * 44_100)
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
            buffer.frameLength = frames
            let channels = buffer.floatChannelData!
            for c in 0..<Int(file.processingFormat.channelCount) {
                for i in 0..<Int(frames) {
                    channels[c][i] = Float(sin(2 * .pi * 440 * Double(i) / 44_100) * 0.4)
                }
            }
            try file.write(from: buffer)
        } // file closes when it goes out of scope
        return url
    }

    static func duration(_ url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }
}

final class AVToolsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func movie(audio: Bool = true) async throws -> URL {
        try await AVFixtures.movie(in: dir, audio: audio)
    }

    func testCompressVideoStrongIsSmaller() async throws {
        let input = try await movie()
        let outcomes = try await runTool("compress-video", [input], into: dir, set: ["quality=strong"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThan(report.outputBytes, report.inputBytes)
        let tracks = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertNotNil(report.detail)
    }

    func testCompressVideoFitsUnderTarget() async throws {
        let input = try await movie()
        let outcomes = try await runTool("compress-video", [input], into: dir, set: ["fitUnder=300KB"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThanOrEqual(report.outputBytes, 300_000, "notes: \(report.notes)")
    }

    func testCompressVideoSkipsWhenAlreadyUnderTarget() async throws {
        let input = try await movie()
        let outcomes = try await runTool("compress-video", [input], into: dir, set: ["fitUnder=imessage"])
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    func testConvertToCompatibleMP4() async throws {
        let input = try await movie()
        let outcomes = try await runTool("convert-video", [input], into: dir, preset: "Make compatible (H.264 MP4)")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "mp4")
        let asset = AVURLAsset(url: report.saved[0])
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let playable = try await asset.load(.isPlayable)
        XCTAssertTrue(playable)
    }

    func testFastConvertRewrapsLosslessly() async throws {
        let input = try await movie()
        let outcomes = try await runTool("convert-video", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "mp4")
    }

    func testTrimKeepsSection() async throws {
        let input = try await movie()
        let outcomes = try await runTool("trim", [input], into: dir, set: ["start=1", "end=2"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertGreaterThan(d, 0.8)
        XCTAssertLessThanOrEqual(d, 1.5) // passthrough may keep up to a keyframe extra
    }

    func testTrimWholeFileIsSkipped() async throws {
        let input = try await movie()
        let outcomes = try await runTool("trim", [input], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    func testTrimWav() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("trim", [input], into: dir, set: ["trimStart=1"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 2, accuracy: 0.05)
    }

    func testResizeCropSquare() async throws {
        let input = try await movie(audio: false)
        let outcomes = try await runTool("resize-crop-video", [input], into: dir, preset: "Square 1:1")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let tracks = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, size.height)
        XCTAssertEqual(size.height, 720)
    }

    func testCropFollowsShapePositionAndZoom() throws {
        let display = CGSize(width: 1920, height: 1080)
        var o = ResizeCropVideoTool.Options()
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(origin: .zero, size: display))
        o.aspect = .vertical
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(x: 656.25, y: 0, width: 607.5, height: 1080))
        o.focusX = 0
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o).minX, 0)
        o.focusX = 1
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o).maxX, 1920)
        o.focusX = 0.5; o.zoom = 0.5
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(x: 808.125, y: 270, width: 303.75, height: 540))
        // A free rectangle left over from before is ignored by fixed shapes.
        o.cropX = 0; o.cropY = 0; o.cropWidth = 0.25; o.cropHeight = 0.25
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o).width, 303.75)
        o.aspect = .free
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(x: 0, y: 0, width: 480, height: 270))
        XCTAssertEqual(ResizeCropVideoTool.outputSize(display: display, options: o, crop: CGRect(x: 0, y: 0, width: 480, height: 270)),
                       CGSize(width: 480, height: 270), "never upscaled")
        o.cropX = nil
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(origin: .zero, size: display))
        o.aspect = .square; o.zoom = 0
        XCTAssertThrowsError(try ResizeCropVideoTool.cropRect(display: display, options: o))
    }

    func testVideoToGIF() async throws {
        let input = try await movie(audio: false)
        let outcomes = try await runTool("video-to-gif", [input], into: dir, set: ["width=480"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "gif")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(report.saved[0] as CFURL, nil))
        XCTAssertGreaterThan(CGImageSourceGetCount(source), 1)
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        XCTAssertEqual((props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 480)
    }

    func testExtractAudioM4A() async throws {
        let input = try await movie()
        let outcomes = try await runTool("extract-audio", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "m4a")
        let audio = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .audio)
        XCTAssertFalse(audio.isEmpty)
        let video = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .video)
        XCTAssertTrue(video.isEmpty)
    }

    func testExtractAudioWav() async throws {
        let input = try await movie()
        let outcomes = try await runTool("extract-audio", [input], into: dir, set: ["format=wav"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "wav")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 3, accuracy: 0.2)
    }

    func testConvertAudioWavToFlacAndM4A() async throws {
        let input = try AVFixtures.wav(in: dir)
        for format in ["flac", "m4a"] {
            let outcomes = try await runTool("convert-audio", [input], into: dir, set: ["format=\(format)"])
            let report = try XCTUnwrap(outcomes.first?.report, "\(format): \(outcomes)")
            XCTAssertEqual(report.saved[0].pathExtension, format)
            XCTAssertLessThan(report.outputBytes, report.inputBytes, format)
            let d = try await AVFixtures.duration(report.saved[0])
            XCTAssertEqual(d, 3, accuracy: 0.15, format)
        }
    }

    func testConvertAudioToMP3ExplainsWhy() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("convert-audio", [input], into: dir, set: ["format=mp3"])
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("MP3"), failure.message)
    }

    func testBrokenVideoFailsWithReason() async throws {
        let input = try Fixtures.broken(in: dir, name: "broken.mp4")
        let outcomes = try await runTool("compress-video", [input], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertFalse(failure.message.isEmpty)
    }

    func testMKVNeedsFFmpegMessage() async throws {
        let input = try Fixtures.broken(in: dir, name: "movie.mkv")
        let outcomes = try await runTool("convert-video", [input], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("ffmpeg"), failure.message)
    }
}
