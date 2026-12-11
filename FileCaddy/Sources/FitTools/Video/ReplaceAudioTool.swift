import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Swap a video's soundtrack for an audio file, lay music under the sound it has, or remove the
/// sound. The picture is copied as it is (no re-encoding); the new sound is AAC.
public struct ReplaceAudioTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// The audio file becomes the only sound.
            case replace
            /// The audio file plays under the video's own sound.
            case mix
            /// No sound at all.
            case remove
        }

        public var mode: Mode = .replace
        /// The audio file to use. Empty = the one added with the video.
        public var audioFile: String = ""
        /// Mix only: how loud the added audio is (0…1) under the video's own sound.
        public var musicVolume: Double = 0.3
        /// Repeat the audio when it's shorter than the video.
        public var loop: Bool = true
        /// Fade the added audio out over the last seconds when it's cut off at the video's end.
        public var fadeOut: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var mix = Options(); mix.mode = .mix
            var once = Options(); once.loop = false
            var remove = Options(); remove.mode = .remove
            return [
                ToolPreset("Replace the sound", detail: "The audio file becomes the soundtrack", Options()),
                ToolPreset("Background music", detail: "Music quietly under the video's own sound", mix),
                ToolPreset("Play once", detail: "No repeat; silence after the audio ends", once),
                ToolPreset("Remove the sound", detail: "A silent copy of the video", remove),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "replace-audio",
        name: "Replace Audio",
        summary: "Add a video and an audio file to swap the video's sound or lay music under it. It can also remove the sound.",
        categories: [.video],
        accepts: [.video, .audio],
        mode: .combine,
        keywords: ["soundtrack", "add music", "background music", "music", "dub", "voiceover", "voice-over", "mute", "remove sound",
                   "replace sound", "audio track"],
        pickerRank: 46,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard o.musicVolume.isFinite, (0...1).contains(o.musicVolume) else {
            throw ToolFailure("The music volume has to be between 0 and 1.", suggestion: "0.3 sits nicely under speech.")
        }
        let videos = job.inputs.filter { FileKind.of($0) == .video }
        let audios = job.inputs.filter { FileKind.of($0) == .audio }
        guard !videos.isEmpty else {
            throw ToolSkip(o.mode == .remove ? "Add a video to remove its sound." : "Add a video along with the audio to put on it.")
        }

        var chosen: URL?
        let path = (o.audioFile as NSString).expandingTildeInPath
        if o.mode != .remove && !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ToolFailure("Couldn't find the audio file “\(url.lastPathComponent)”.", suggestion: "Choose it again, or add it with the video.")
            }
            chosen = url
        }

        var files: [ProducedFile] = []
        var notes: [String] = []
        var failures: [Error] = []
        if o.mode == .remove && !audios.isEmpty {
            notes.append("Removing the sound, so the audio file\(audios.count == 1 ? " wasn't" : "s weren't") used.")
        }
        for (i, video) in videos.enumerated() {
            try Task.checkCancellation()
            let slice: ProgressSink = { f in job.progress((Double(i) + min(1, max(0, f))) / Double(videos.count)) }
            do {
                let result: (URL, [String])
                if o.mode == .remove {
                    result = try await removeSound(from: video, job: job, progress: slice)
                } else {
                    guard let audio = chosen ?? CompanionFiles.match(for: video, among: audios) ?? (videos.count == 1 ? audios.first : nil) else {
                        throw ToolFailure(audios.isEmpty ? "No audio file to put on “\(video.lastPathComponent)”."
                                                         : "Couldn't tell which audio file goes with “\(video.lastPathComponent)”.",
                                          suggestion: audios.isEmpty ? "Add an audio file along with the video."
                                                                     : "Give each audio file the same name as its video, or add one audio file for all of them.")
                    }
                    result = try await put(audio, on: video, options: o, job: job, progress: slice)
                }
                files.append(ProducedFile(url: result.0))
                notes += result.1
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if videos.count == 1 { throw error }
                failures.append(error)
                let reason = (error as? ToolSkip)?.reason ?? ToolFailure.from(error).message
                notes.append("“\(video.lastPathComponent)” wasn't done: \(reason)")
            }
        }
        if files.isEmpty, let first = failures.first { throw first }
        job.progress(1)
        let detail = o.mode == .remove ? "Picture copied as is" : "Picture copied as is · AAC sound"
        return ToolProduct(files: files, notes: notes, detail: detail)
    }

    // MARK: Remove

    private func removeSound(from video: URL, job: ToolJob<Options>, progress: @escaping ProgressSink) async throws -> (URL, [String]) {
        let source = try await MediaSource.load(video)
        _ = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        guard !source.audioTracks.isEmpty else {
            throw ToolSkip("“\(video.lastPathComponent)” has no sound to remove.")
        }
        let composition = try Exporter.videoOnlyComposition(source)
        let (url, _) = try await exportVideo(composition, for: video, suffix: "-no-audio", job: job, progress: progress)
        return (url, ["Removed the sound from “\(video.lastPathComponent)”."])
    }

    // MARK: Replace or mix

    private func put(_ audio: URL, on video: URL, options o: Options, job: ToolJob<Options>,
                     progress: @escaping ProgressSink) async throws -> (URL, [String]) {
        let source = try await MediaSource.load(video)
        let picture = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        let videoRange = try await CompositionExport.range(of: picture.track)
        guard videoRange.duration > .zero else { throw ToolFailure("“\(video.lastPathComponent)” has no playable picture.") }
        let length = videoRange.duration

        let music = try await MediaSource.load(audio)
        guard let musicTrack = music.audioTracks.first else {
            throw ToolFailure("“\(audio.lastPathComponent)” has no sound.", suggestion: "Choose an audio file, or a video whose sound you want.")
        }
        let musicRange = try await CompositionExport.range(of: musicTrack)
        guard musicRange.duration.seconds > 0.05 else { throw ToolFailure("“\(audio.lastPathComponent)” has no playable length.") }
        var notes: [String] = []

        // 1. The new sound, laid from the start (repeated if asked), mixed with the old one if asked.
        let sound = AVMutableComposition()
        guard let bed = sound.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't prepare the new sound.")
        }
        let pieces = AudioBed.pieces(audio: musicRange.duration.seconds, video: length.seconds, loop: o.loop)
        var cursor = CMTime.zero
        for (k, _) in pieces.enumerated() {
            let left = length - cursor
            let piece = k == pieces.count - 1 ? CMTimeMinimum(musicRange.duration, left) : musicRange.duration
            guard piece > .zero else { break }
            do {
                try bed.insertTimeRange(CMTimeRange(start: musicRange.start, duration: piece), of: musicTrack, at: cursor)
            } catch {
                throw ToolFailure("Couldn't read “\(audio.lastPathComponent)”: \(MediaPump.describe(error)).",
                                  suggestion: "Check it plays in QuickTime Player, or convert it with Convert Audio first.")
            }
            cursor = cursor + piece
        }
        let bedParams = AVMutableAudioMixInputParameters(track: bed)
        let under = o.mode == .mix && !source.audioTracks.isEmpty
        let volume: Float = under ? Float(o.musicVolume) : 1
        bedParams.setVolume(volume, at: .zero)
        let reachesEnd = cursor.seconds >= length.seconds - 0.05
        let cutOff = reachesEnd && (o.loop && pieces.count > 1 || musicRange.duration.seconds > length.seconds + 0.05)
        if o.fadeOut && cutOff {
            let fade = CMTime(seconds: AudioBed.fadeOut(video: length.seconds), preferredTimescale: 600)
            bedParams.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: length - fade, duration: fade))
        }
        var params = [bedParams]
        if o.mode == .mix {
            if source.audioTracks.isEmpty {
                notes.append("“\(video.lastPathComponent)” had no sound of its own, so the added audio plays at full volume.")
            }
            for track in source.audioTracks {
                let range = try await CompositionExport.range(of: track)
                guard range.duration > .zero,
                      let own = sound.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try own.insertTimeRange(CMTimeRange(start: range.start, duration: CMTimeMinimum(range.duration, length)), of: track, at: .zero)
                params.append(AVMutableAudioMixInputParameters(track: own))
            }
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
        let soundFile = job.scratchFile(ext: "m4a")
        defer { try? FileManager.default.removeItem(at: soundFile) }
        try await CompositionExport.export(sound, preset: AVAssetExportPresetAppleM4A, to: soundFile, fileType: .m4a,
                                           audioMix: mix) { progress($0 * 0.6) }

        // 2. The original picture with the new sound, copied without re-encoding.
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't start the new video.")
        }
        let mixed = AVURLAsset(url: soundFile)
        guard let mixedTrack = try await mixed.loadTracks(withMediaType: .audio).first else {
            throw ToolFailure("The new sound couldn't be made.", suggestion: "Try converting the audio file to M4A with Convert Audio first.")
        }
        let mixedRange = try await CompositionExport.range(of: mixedTrack)
        do {
            try videoTrack.insertTimeRange(videoRange, of: picture.track, at: .zero)
            videoTrack.preferredTransform = picture.transform
            if mixedRange.duration > .zero {
                try audioTrack.insertTimeRange(CMTimeRange(start: mixedRange.start, duration: CMTimeMinimum(mixedRange.duration, length)),
                                               of: mixedTrack, at: .zero)
            }
        } catch {
            throw ToolFailure("Couldn't put the new sound on “\(video.lastPathComponent)”: \(MediaPump.describe(error)).")
        }
        let suffix = o.mode == .mix ? "-mixed-audio" : "-new-audio"
        let (url, _) = try await exportVideo(composition, for: video, suffix: suffix, job: job) { progress(0.6 + $0 * 0.4) }

        let what = o.mode == .mix ? "Mixed “\(audio.lastPathComponent)” under “\(video.lastPathComponent)”"
                                  : "Put “\(audio.lastPathComponent)” on “\(video.lastPathComponent)”"
        var line = what
        if o.loop && pieces.count > 1 {
            line += ", repeated \(pieces.count) times to fill \(TimeCode.format(length.seconds.rounded()))"
        } else if !reachesEnd {
            line += "; it ends at \(TimeCode.format(cursor.seconds.rounded())), then the rest is silent"
        } else if musicRange.duration.seconds > length.seconds + 0.05 {
            line += ", cut to the video's \(TimeCode.format(length.seconds.rounded()))"
        }
        notes.insert(line + ".", at: 0)
        return (url, notes)
    }

    // MARK: Saving

    /// Passthrough export next to the original's container; MP4 that can't hold the picture's format becomes MOV.
    private func exportVideo(_ composition: AVComposition, for video: URL, suffix: String, job: ToolJob<Options>,
                             progress: @escaping ProgressSink) async throws -> (URL, AVFileType) {
        let (type, ext) = CompositionExport.container(for: video)
        let url = job.output(for: video, suffix: suffix, ext: ext)
        do {
            try await CompositionExport.export(composition, preset: AVAssetExportPresetPassthrough, to: url, fileType: type, progress: progress)
            return (url, type)
        } catch let failure as ToolFailure where type == .mp4 {
            try? FileManager.default.removeItem(at: url)
            let mov = job.output(for: video, suffix: suffix, ext: "mov")
            do {
                try await CompositionExport.export(composition, preset: AVAssetExportPresetPassthrough, to: mov, fileType: .mov, progress: progress)
            } catch {
                throw failure
            }
            return (mov, .mov)
        }
    }
}
