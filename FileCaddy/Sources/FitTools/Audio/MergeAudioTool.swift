import AVFoundation
import CoreMedia
import Foundation
import FitCore
import FitObjC

/// Join audio files, in the order given, into one M4A, with an optional gap or crossfade between them.
public struct MergeAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Transition: String, Codable, Sendable, CaseIterable {
            case none, gap, crossfade
        }

        public var transition: Transition = .none
        /// Length of the gap or crossfade, in seconds.
        public var seconds: Double = 1
        /// Output file name without extension. Empty = "<first file>-merged".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var gap = Options(); gap.transition = .gap; gap.seconds = 1
            var fade = Options(); fade.transition = .crossfade; fade.seconds = 2
            return [
                ToolPreset("Back to back", detail: "No pause between files", Options()),
                ToolPreset("1 second gap", detail: "A short silence between files", gap),
                ToolPreset("Crossfade", detail: "Each file fades into the next over 2 seconds", fade),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "merge-audio",
        name: "Merge Audio",
        summary: "Join audio files into one, in the order you add them, with an optional gap or crossfade.",
        categories: [.audio],
        accepts: [.audio],
        mode: .combine,
        keywords: ["combine", "join", "append", "concatenate", "audio joiner", "crossfade", "mp3", "m4a"],
        pickerRank: 40
    )

    struct Part {
        let url: URL
        /// Kept so the track stays valid: an AVAssetTrack doesn't keep its asset alive.
        let asset: AVURLAsset
        let track: AVAssetTrack
        let range: CMTimeRange
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard job.inputs.count >= 2 else {
            throw ToolSkip("Add at least two audio files to merge.")
        }
        guard o.seconds.isFinite, o.seconds >= 0, o.seconds <= 60 else {
            throw ToolFailure("The gap or crossfade has to be between 0 and 60 seconds.")
        }

        var parts: [Part] = []
        for url in job.inputs {
            try Task.checkCancellation()
            let source = try await MediaSource.load(url)
            guard let track = source.audioTracks.first else {
                throw ToolFailure("“\(url.lastPathComponent)” has no audio.")
            }
            try source.requireDuration()
            let range = try await track.load(.timeRange)
            guard range.duration.seconds > 0.01 else { throw ToolFailure("“\(url.lastPathComponent)” has no playable length.") }
            parts.append(Part(url: url, asset: source.asset, track: track, range: range))
        }
        job.progress(0.05)

        let composition = AVMutableComposition()
        let scale: CMTimeScale = 44_100
        var mix: AVMutableAudioMix?
        var cursor = CMTime.zero
        var detail = "Back to back"

        switch o.transition {
        case .none, .gap:
            guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ToolFailure("Couldn't start the merged file.")
            }
            let gap = o.transition == .gap ? CMTime(seconds: o.seconds, preferredTimescale: scale) : .zero
            for (i, part) in parts.enumerated() {
                if i > 0 && gap > .zero {
                    track.insertEmptyTimeRange(CMTimeRange(start: cursor, duration: gap))
                    cursor = cursor + gap
                }
                try insert(part, into: track, at: cursor)
                cursor = cursor + part.range.duration
            }
            if o.transition == .gap && o.seconds > 0 { detail = "\(Self.seconds(o.seconds)) gaps" }
        case .crossfade:
            guard let a = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let b = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ToolFailure("Couldn't start the merged file.")
            }
            let tracks = [a, b]
            let params = tracks.map { AVMutableAudioMixInputParameters(track: $0) }
            var shortened = false
            for (i, part) in parts.enumerated() {
                let track = tracks[i % 2], p = params[i % 2]
                try insert(part, into: track, at: cursor)
                let end = cursor + part.range.duration
                // Fade length: never more than half of either neighbouring part.
                if i + 1 < parts.count {
                    let limit = min(part.range.duration.seconds, parts[i + 1].range.duration.seconds) / 2
                    let fadeSeconds = min(o.seconds, limit)
                    if fadeSeconds < o.seconds - 0.001 { shortened = true }
                    let fade = CMTime(seconds: fadeSeconds, preferredTimescale: scale)
                    if fade > .zero {
                        p.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: end - fade, duration: fade))
                        let q = params[(i + 1) % 2]
                        q.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: end - fade, duration: fade))
                    }
                    cursor = end - fade
                } else {
                    cursor = end
                }
            }
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = params
            mix = audioMix
            detail = "\(Self.seconds(o.seconds)) crossfades"
            if shortened { detail += " (shortened for short files)" }
        }
        try Task.checkCancellation()

        let name = o.outputName.trimmingCharacters(in: .whitespaces)
        let fileName = name.isEmpty
            ? OutputNaming.fileName(for: job.inputs[0], suffix: "-merged", ext: "m4a")
            : OutputNaming.sanitize(name) + ".m4a"
        let output = job.output(named: fileName)
        try await Self.exportM4A(composition, audioMix: mix, to: output) { job.progress(0.05 + $0 * 0.95) }

        let total = TimeCode.format(cursor.seconds)
        return ToolProduct(file: output, notes: ["\(parts.count) files, \(total) in total."], detail: "AAC · \(detail)")
    }

    private func insert(_ part: Part, into track: AVMutableCompositionTrack, at time: CMTime) throws {
        do {
            try track.insertTimeRange(part.range, of: part.track, at: time)
        } catch {
            throw ToolFailure("Couldn't add “\(part.url.lastPathComponent)” to the merged file: \(error.localizedDescription)",
                              suggestion: "Check it plays in QuickTime Player, or convert it to M4A first.")
        }
    }

    static func seconds(_ s: Double) -> String { String(format: "%g s", (s * 100).rounded() / 100) }

    /// AVAssetExportSession to M4A with an optional audio mix (crossfades), with progress and cancellation.
    static func exportM4A(_ asset: AVAsset, audioMix: AVAudioMix?, to url: URL, progress: @escaping ProgressSink) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ToolFailure("These files can't be merged into an M4A.")
        }
        try? FileManager.default.removeItem(at: url)
        session.outputURL = url
        session.outputFileType = .m4a
        session.audioMix = audioMix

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
                                "Merging failed: \(session.error?.localizedDescription ?? "unknown error").",
                                suggestion: "One of the files may use a format that can't be combined; convert it to M4A first."))
                        }
                    }
                }
                if let raised {
                    continuation.resume(throwing: ToolFailure("Apple's exporter couldn't merge these files (\(raised)).",
                        suggestion: "Please send us this message; it names the exact problem."))
                }
            }
        } onCancel: {
            session.cancelExport()
        }
        progress(1)
    }
}
