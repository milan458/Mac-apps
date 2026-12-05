import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Join videos, in the order given, into one. Videos that match (same size, rotation and format)
/// are joined without re-encoding; otherwise every clip is fitted into the first video's frame
/// and the result is encoded once as H.264.
public struct MergeVideosTool: FileTool {
    public struct Options: ToolOptions {
        public enum Fit: String, Codable, Sendable, CaseIterable {
            /// The whole picture, with black bars where the shapes differ.
            case fit
            /// Fill the frame, cutting off the edges.
            case fill
        }

        /// How clips of another size or shape go into the first video's frame.
        public var fit: Fit = .fit
        /// Output file name without extension. Empty = "<first video>-merged".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var fill = Options(); fill.fit = .fill
            return [
                ToolPreset("Whole picture", detail: "Black bars where sizes differ", Options()),
                ToolPreset("Fill the frame", detail: "No bars; edges cut where sizes differ", fill),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "merge-videos",
        name: "Merge Videos",
        summary: "Join videos into one, in the order you add them, even when their sizes differ.",
        categories: [.video],
        accepts: [.video],
        mode: .combine,
        keywords: ["join", "combine", "append", "concatenate", "stitch", "video joiner", "glue", "mp4", "mov"],
        pickerRank: 44,
        maxParallel: 1
    )

    struct Part {
        let url: URL
        let source: MediaSource
        let video: VideoTrackInfo
        let videoRange: CMTimeRange
        let audio: AVAssetTrack?
        let audioRange: CMTimeRange
        let audioFormat: String?
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard job.inputs.count >= 2 else {
            throw ToolSkip("Add at least two videos to merge.")
        }

        var parts: [Part] = []
        for url in job.inputs {
            try Task.checkCancellation()
            let source = try await MediaSource.load(url)
            let video = try source.requireVideo(descriptor.name)
            try source.requireDuration()
            let range = try await CompositionExport.range(of: video.track)
            guard range.duration > .zero else { throw ToolFailure("“\(url.lastPathComponent)” has no playable picture.") }
            var audioRange = CMTimeRange(start: .zero, duration: .zero)
            if let a = source.audioTracks.first { audioRange = try await CompositionExport.range(of: a) }
            let format = source.audioCodec.map { "\($0) \(Int(source.audioSampleRate)) \(source.audioChannels)" }
            parts.append(Part(url: url, source: source, video: video, videoRange: range, audio: source.audioTracks.first,
                              audioRange: audioRange, audioFormat: format))
        }
        job.progress(0.03)

        let first = parts[0]
        let frame = CGSize(width: VideoMath.even(Double(first.video.displaySize.width)),
                           height: VideoMath.even(Double(first.video.displaySize.height)))
        let sameVideo = parts.allSatisfy {
            $0.video.naturalSize == first.video.naturalSize && $0.video.transform == first.video.transform && $0.video.codec == first.video.codec
        }
        let anyAudio = parts.contains { $0.audio != nil }
        let sameAudio = !anyAudio || parts.allSatisfy { $0.audio != nil && $0.audioFormat == first.audioFormat }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't start the merged video.")
        }
        let audioTrack = anyAudio ? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        var starts: [CMTime] = []
        var cursor = CMTime.zero
        for part in parts {
            let length = part.videoRange.duration
            do {
                try videoTrack.insertTimeRange(part.videoRange, of: part.video.track, at: cursor)
                if let audioTrack {
                    var covered = CMTime.zero
                    if let audio = part.audio, part.audioRange.duration > .zero {
                        covered = CMTimeMinimum(part.audioRange.duration, length)
                        try audioTrack.insertTimeRange(CMTimeRange(start: part.audioRange.start, duration: covered), of: audio, at: cursor)
                    }
                    if covered < length {
                        audioTrack.insertEmptyTimeRange(CMTimeRange(start: cursor + covered, duration: length - covered))
                    }
                }
            } catch {
                throw ToolFailure("Couldn't add “\(part.url.lastPathComponent)” to the merged video: \(MediaPump.describe(error)).",
                                  suggestion: "Check it plays in QuickTime Player, or convert it with Convert Video first.")
            }
            starts.append(cursor)
            cursor = cursor + length
        }
        try Task.checkCancellation()

        let (type, ext) = CompositionExport.container(for: first.url)
        let name = o.outputName.trimmingCharacters(in: .whitespaces)
        let fileName = name.isEmpty
            ? OutputNaming.fileName(for: first.url, suffix: "-merged", ext: ext)
            : OutputNaming.sanitize(name) + "." + ext
        let output = job.output(named: fileName)
        let total = TimeCode.format(cursor.seconds.rounded())
        let progress: ProgressSink = { job.progress(0.03 + $0 * 0.97) }

        // Matching videos: copy the picture and sound as they are.
        if sameVideo && sameAudio {
            videoTrack.preferredTransform = first.video.transform
            do {
                try await CompositionExport.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: type,
                                                   progress: progress)
                return ToolProduct(file: output, notes: ["\(parts.count) videos, \(total) in total."],
                                   detail: "Joined without re-encoding")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Some files that look alike still can't be copied into one; encode them instead.
                try? FileManager.default.removeItem(at: output)
            }
        }

        let fps = min(60, max(1, parts.map { MakeClipsTool.frameRate(source: $0.video.frameRate, max: 60) }.max() ?? 30))
        let instructions = AVMutableVideoComposition()
        instructions.renderSize = frame
        instructions.frameDuration = CMTime(value: CMTimeValue((60_000 / fps).rounded()), timescale: 60_000)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: cursor)
        instruction.backgroundColor = CGColor(gray: 0, alpha: 1)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        for (part, start) in zip(parts, starts) {
            layer.setTransform(VideoGeometry.placed(part.video, in: frame, fill: o.fit == .fill), at: start)
        }
        instruction.layerInstructions = [layer]
        instructions.instructions = [instruction]
        try await CompositionExport.export(composition, preset: AVAssetExportPresetHighestQuality, to: output, fileType: type,
                                           videoComposition: instructions, progress: progress)

        var notes = ["\(parts.count) videos, \(total) in total, at \(Int(frame.width))×\(Int(frame.height))."]
        let resized = parts.dropFirst().filter { abs($0.video.displaySize.width - first.video.displaySize.width) > 1
            || abs($0.video.displaySize.height - first.video.displaySize.height) > 1 }
        if !resized.isEmpty {
            let how = o.fit == .fill ? "scaled to fill the frame, with the edges cut off" : "scaled to fit, with black bars where the shapes differ"
            notes.append("\(resized.count) video\(resized.count == 1 ? " was" : "s were") a different size, so \(resized.count == 1 ? "it was" : "they were") \(how).")
        }
        let silent = parts.filter { $0.audio == nil }
        if anyAudio && !silent.isEmpty {
            notes.append("\(silent.count) video\(silent.count == 1 ? " has" : "s have") no sound, so \(silent.count == 1 ? "its part is" : "their parts are") silent.")
        }
        return ToolProduct(file: output, notes: notes, detail: "H.264 · \(Int(fps.rounded())) fps · re-encoded to match")
    }
}
