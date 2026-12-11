import AVFoundation
import CoreMedia
import FitCore
import Foundation
import ScreenCaptureKit

/// Records the screen, one window or an area with ScreenCaptureKit: an `SCStream` delivers frames
/// (and the Mac's own sound, when asked) and `AVAssetWriter` writes them as H.264 in a .mov. The
/// microphone comes in through AVFoundation as a second sound track. This one path works on macOS
/// 14 and later, so `SCRecordingOutput` (macOS 15) isn't needed. Every sample arrives on one
/// queue, so the writer is only touched there.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Setup {
        var filter: SCContentFilter
        /// Pixels to record (even numbers).
        var width: Int
        var height: Int
        /// Part of the display to record, in points from its top-left; nil = all of it.
        var sourceRect: CGRect?
        var systemAudio: Bool
        var microphone: Bool
        var frameRate: Int = 30
    }

    let output: URL
    private let setup: Setup
    private let queue = DispatchQueue(label: "app.filecaddy.record")
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var systemAudioInput: AVAssetWriterInput?
    private var micInput: AVAssetWriterInput?
    private var captureSession: AVCaptureSession?
    private var sessionStarted = false
    private var lastTime: CMTime = .invalid
    private var stopped = false
    /// Set when the stream stops by itself (a window closed, the display went away).
    private(set) var streamError: Error?
    var onUnexpectedStop: ((Error) -> Void)?

    init(setup: Setup, output: URL) {
        self.setup = setup
        self.output = output
    }

    /// The bitrate for the raw recording: plenty, as it is compressed afterwards.
    static func bitrate(width: Int, height: Int, fps: Int) -> Int {
        min(40_000_000, max(4_000_000, Int(Double(width * height * fps) * 0.2)))
    }

    /// Sizes to record at: the source's pixels, made smaller to fit within 3840 px on the long
    /// side (H.264's limit is about 4096) and made even.
    static func recordingSize(points: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
        var w = Double(points.width * scale), h = Double(points.height * scale)
        let longSide = max(w, h)
        if longSide > 3840 {
            w *= 3840 / longSide
            h *= 3840 / longSide
        }
        return (max(2, Int(w / 2) * 2), max(2, Int(h / 2) * 2))
    }

    func start() async throws {
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: setup.width,
            AVVideoHeightKey: setup.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Self.bitrate(width: setup.width, height: setup.height, fps: setup.frameRate),
                AVVideoExpectedSourceFrameRateKey: setup.frameRate,
                AVVideoMaxKeyFrameIntervalKey: setup.frameRate * 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        guard writer.canAdd(video) else {
            throw ToolFailure("This Mac can't record video at \(setup.width)×\(setup.height).", suggestion: "Record a window or a smaller area.")
        }
        writer.add(video)
        if setup.systemAudio {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000,
            ])
            audio.expectsMediaDataInRealTime = true
            if writer.canAdd(audio) { writer.add(audio); systemAudioInput = audio }
        }
        if setup.microphone {
            let mic = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
            ])
            mic.expectsMediaDataInRealTime = true
            if writer.canAdd(mic) { writer.add(mic); micInput = mic }
        }
        guard writer.startWriting() else {
            throw ToolFailure("Couldn't start the recording: \(writer.error?.localizedDescription ?? "the writer refused").")
        }
        self.writer = writer
        self.videoInput = video

        let config = SCStreamConfiguration()
        config.width = setup.width
        config.height = setup.height
        if let rect = setup.sourceRect { config.sourceRect = rect }
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(setup.frameRate))
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        config.queueDepth = 6
        if setup.systemAudio {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48_000
            config.channelCount = 2
        }
        let stream = SCStream(filter: setup.filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if setup.systemAudio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        self.stream = stream
        if setup.microphone { try startMicrophone() }
        do {
            try await stream.startCapture()
        } catch {
            captureSession?.stopRunning()
            writer.cancelWriting()
            throw error
        }
    }

    private func startMicrophone() throws {
        guard let device = AVCaptureDevice.default(for: .audio) else {
            throw ToolFailure("No microphone was found.", suggestion: "Plug one in, or record without the microphone.")
        }
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw ToolFailure("The microphone is busy in another app.") }
        session.addInput(input)
        let out = AVCaptureAudioDataOutput()
        // A known format for the writer: 48 kHz mono.
        out.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
                             AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false]
        out.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(out) else { throw ToolFailure("Couldn't record from the microphone.") }
        session.addOutput(out)
        session.startRunning()
        captureSession = session
    }

    /// Stops and finishes the file. Returns the recording's length in seconds.
    func stop() async throws -> Double {
        if let stream { try? await stream.stopCapture() }
        captureSession?.stopRunning()
        let (writer, started, end): (AVAssetWriter?, Bool, CMTime) = queue.sync {
            stopped = true
            return (self.writer, sessionStarted, lastTime)
        }
        guard let writer else { throw ToolFailure("The recording never started.") }
        guard started, end.isValid else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            throw ToolFailure("Nothing was recorded: no picture came from the screen.",
                              suggestion: "Check FileCaddy is turned on in System Settings › Privacy & Security › Screen & System Audio Recording, then try again.")
        }
        queue.sync {
            videoInput?.markAsFinished()
            systemAudioInput?.markAsFinished()
            micInput?.markAsFinished()
            writer.endSession(atSourceTime: end)
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ToolFailure("The recording couldn't be saved: \(writer.error?.localizedDescription ?? "unknown error").")
        }
        return (end - firstTime).seconds
    }

    private var firstTime: CMTime = .zero

    // MARK: Samples (all on `queue`)

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !stopped, sampleBuffer.isValid, let writer, writer.status == .writing else { return }
        switch type {
        case .screen:
            // Only complete frames have a picture; idle ones just say nothing changed.
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
            let time = sampleBuffer.presentationTimeStamp
            if !sessionStarted {
                writer.startSession(atSourceTime: time)
                firstTime = time
                sessionStarted = true
            }
            if let videoInput, videoInput.isReadyForMoreMediaData, videoInput.append(sampleBuffer) {
                lastTime = time
            }
        case .audio:
            append(sampleBuffer, to: systemAudioInput)
        default:
            break
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !stopped, let writer, writer.status == .writing else { return }
        append(sampleBuffer, to: micInput)
    }

    private func append(_ sample: CMSampleBuffer, to input: AVAssetWriterInput?) {
        // Sound before the first picture would start the file with a black frame.
        guard sessionStarted, let input, input.isReadyForMoreMediaData,
              sample.presentationTimeStamp >= firstTime else { return }
        input.append(sample)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.streamError = error
            DispatchQueue.main.async { self.onUnexpectedStop?(error) }
        }
    }
}
