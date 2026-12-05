import AVFoundation
import Foundation
import FitCore
import FitObjC

/// AVAssetExportSession for edited compositions (Merge Videos, Change Speed, Replace Audio): like
/// `Exporter.export`, plus a video composition, an audio mix and how stretched sound is handled.
enum CompositionExport {
    static func export(_ asset: AVAsset, preset: String, to url: URL, fileType: AVFileType,
                       videoComposition: AVVideoComposition? = nil, audioMix: AVAudioMix? = nil,
                       pitch: AVAudioTimePitchAlgorithm? = nil, progress: @escaping ProgressSink) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ToolFailure("These files can't be exported that way.",
                              suggestion: "Convert them to MP4 with Convert Video first, then try again.")
        }
        guard session.supportedFileTypes.contains(fileType) else {
            throw ToolFailure("This can't be saved as .\(url.pathExtension) without re-encoding.")
        }
        try? FileManager.default.removeItem(at: url)
        session.outputURL = url
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true
        if let videoComposition { session.videoComposition = videoComposition }
        if let audioMix { session.audioMix = audioMix }
        if let pitch { session.audioTimePitchAlgorithm = pitch }

        let poller = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        defer { poller.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                // Some files make AVFoundation raise an Objective-C exception here instead of failing.
                let raised = FCExceptionCatcher.run {
                    session.exportAsynchronously {
                        switch session.status {
                        case .completed:
                            continuation.resume()
                        case .cancelled:
                            continuation.resume(throwing: CancellationError())
                        default:
                            continuation.resume(throwing: ToolFailure(
                                "Saving the result failed: \(MediaPump.describe(session.error)).",
                                suggestion: "One of the files may use a format that can't be edited; convert it to MP4 with Convert Video first."))
                        }
                    }
                }
                if let raised {
                    continuation.resume(throwing: ToolFailure("Apple's exporter couldn't take these files (\(raised)).",
                        suggestion: "Please send us this message; it names the exact problem."))
                }
            }
        } onCancel: {
            session.cancelExport()
        }
        progress(1)
    }

    /// MOV stays MOV; everything else becomes MP4.
    static func container(for input: URL) -> (type: AVFileType, ext: String) {
        ["mov", "qt"].contains(input.pathExtension.lowercased()) ? (.mov, "mov") : (.mp4, "mp4")
    }

    /// The span of a track that holds media, from its own start.
    static func range(of track: AVAssetTrack) async throws -> CMTimeRange {
        let range = try await track.load(.timeRange)
        guard range.duration.isNumeric, range.duration.seconds > 0.01 else {
            return CMTimeRange(start: .zero, duration: .zero)
        }
        return range
    }
}
