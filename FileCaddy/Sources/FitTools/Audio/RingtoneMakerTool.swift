import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Cut up to 40 seconds of a song (or a video's soundtrack) into an iPhone ringtone (.m4r), with
/// a fade in and out. With no start time it picks the liveliest stretch, usually the chorus.
public struct RingtoneMakerTool: FileTool {
    public struct Options: ToolOptions {
        /// Where the ringtone starts, like 1:05. Empty: the liveliest part of the song.
        public var start: String = ""
        /// Length in seconds, up to 40 (30 for text tones and alerts).
        public var seconds: Double = 30
        /// Fade in and fade out, in seconds.
        public var fadeIn: Double = 1
        public var fadeOut: Double = 2

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var ringtone = Options(); ringtone.seconds = 40
            var alert = Options(); alert.seconds = 10; alert.fadeIn = 0; alert.fadeOut = 1
            return [
                ToolPreset("30 second ringtone", detail: "The liveliest 30 seconds, faded in and out", Options()),
                ToolPreset("40 second ringtone", detail: "The longest an iPhone ringtone can be", ringtone),
                ToolPreset("Text tone", detail: "A short 10 second alert", alert),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "ringtone-maker",
        name: "Ringtone Maker",
        summary: "Make an iPhone ringtone from the best 30 seconds of a song, with a fade in and out.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["m4r", "iphone ringtone", "text tone", "alert sound", "ring tone", "chorus", "cut song"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard o.seconds.isFinite, o.seconds >= 1, o.seconds <= RingtonePlan.maxSeconds else {
            throw ToolFailure("A ringtone can be 1 to 40 seconds long.", suggestion: "iPhone plays ringtones up to 40 seconds and text tones up to 30.")
        }
        guard o.fadeIn.isFinite, o.fadeOut.isFinite, o.fadeIn >= 0, o.fadeOut >= 0, o.fadeIn <= 10, o.fadeOut <= 10 else {
            throw ToolFailure("Fades can be 0 to 10 seconds long.")
        }
        let typedStart = o.start.trimmingCharacters(in: .whitespaces)
        var start: Double?
        if !typedStart.isEmpty {
            guard let s = TimeCode.parse(typedStart) else {
                throw ToolFailure("“\(typedStart)” isn't a time.", suggestion: "Type it like 1:05, or leave it empty to pick the liveliest part.")
            }
            start = s
        }

        let source = try await MediaSource.load(input)
        guard let track = source.audioTracks.first else {
            throw ToolFailure("“\(input.lastPathComponent)” has no sound.")
        }
        try source.requireDuration()
        if let start, start >= source.duration {
            throw ToolFailure("“\(input.lastPathComponent)” is only \(TimeCode.format(source.duration)) long, so it can't start at \(TimeCode.format(start)).")
        }

        var levels: [Double] = []
        if start == nil && source.duration > o.seconds + 1 {
            job.status("Finding the liveliest part")
            levels = try await Self.loudness(source) { job.progress($0 * 0.4) }
        }
        let section = RingtonePlan.section(start: start, seconds: o.seconds, duration: source.duration, levels: levels)
        try Task.checkCancellation()

        let scale: CMTimeScale = 44_100
        let range = CMTimeRange(start: CMTime(seconds: section.start, preferredTimescale: scale),
                                duration: CMTime(seconds: section.length, preferredTimescale: scale))
        let composition = AVMutableComposition()
        guard let part = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't start the ringtone.")
        }
        do {
            try part.insertTimeRange(range, of: track, at: .zero)
        } catch {
            throw ToolFailure("Couldn't cut “\(input.lastPathComponent)”: \(error.localizedDescription)",
                              suggestion: "Check it plays in QuickTime Player, or convert it to M4A first.")
        }

        // Fades: never longer than half the ringtone each.
        let params = AVMutableAudioMixInputParameters(track: part)
        let fadeIn = min(o.fadeIn, section.length / 2), fadeOut = min(o.fadeOut, section.length / 2)
        if fadeIn > 0 {
            params.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1,
                                 timeRange: CMTimeRange(start: .zero, duration: CMTime(seconds: fadeIn, preferredTimescale: scale)))
        }
        if fadeOut > 0 {
            params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                                 timeRange: CMTimeRange(start: CMTime(seconds: section.length - fadeOut, preferredTimescale: scale),
                                                        duration: CMTime(seconds: fadeOut, preferredTimescale: scale)))
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]

        job.status("Making the ringtone")
        let m4a = job.scratchFile(ext: "m4a")
        defer { try? FileManager.default.removeItem(at: m4a) }
        let base = levels.isEmpty ? 0.0 : 0.4
        try await MergeAudioTool.exportM4A(composition, audioMix: mix, to: m4a) { job.progress(base + $0 * (0.95 - base)) }

        // Name it after the song so it's easy to find in the iPhone's ringtone list.
        let title = source.metadata.first { $0.commonKey == .commonKeyTitle }
        let titleText = (try? await title?.load(.stringValue)) ?? nil
        var file = try MP4File(contentsOf: m4a)
        var changes = AudioTagChanges()
        changes.title = (titleText?.isEmpty ?? true) ? input.deletingPathExtension().lastPathComponent : titleText
        file.apply(changes)
        let output = job.output(for: input, suffix: "", ext: "m4r")
        try file.write(to: output)

        let length = try MP4File(contentsOf: output).duration
        guard length > 0.5 else {
            throw ToolFailure("The ringtone came out empty, so it wasn't saved.", suggestion: "Check “\(input.lastPathComponent)” plays in QuickTime Player.")
        }
        let from = TimeCode.format(section.start), to = TimeCode.format(section.start + section.length)
        var notes = ["\(Self.seconds(section.length)) from \(from) to \(to)\(start == nil && !levels.isEmpty ? ", the liveliest part" : "")."]
        if section.length > 30 { notes.append("Over 30 seconds: fine for calls, but iPhone cuts text tones and alerts at 30.") }
        notes.append("To use it, drag it onto your iPhone in Finder, or AirDrop it and choose Ringtone.")
        return ToolProduct(file: output, notes: notes, detail: "M4R · \(Self.seconds(section.length))")
    }

    static func seconds(_ s: Double) -> String { "\(Int(s.rounded())) seconds" }

    /// Loudness (RMS) of each second, from a quick low-rate mono decode of the first 15 minutes.
    static func loudness(_ source: MediaSource, progress: @escaping ProgressSink) async throws -> [Double] {
        let rate = 8_000
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: source.asset) } catch { throw ToolFailure.unreadable(source.url) }
        let limit = min(source.duration, 900)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: limit, preferredTimescale: 600))
        let output = AVAssetReaderAudioMixOutput(audioTracks: source.audioTracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        defer { reader.cancelReading() }

        var levels: [Double] = []
        var sum = 0.0
        var count = 0
        while true {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { break }
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            guard length >= MemoryLayout<Float>.size else { continue }
            var floats = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            floats.withUnsafeMutableBytes { raw in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count, destination: raw.baseAddress!)
            }
            for f in floats {
                sum += Double(f) * Double(f)
                count += 1
                if count == rate {
                    levels.append((sum / Double(rate)).squareRoot())
                    sum = 0
                    count = 0
                }
            }
            progress(min(1, Double(levels.count) / max(1, limit)))
        }
        // An unreadable stretch just means no suggestion: start from the beginning instead.
        if reader.status == .failed { return [] }
        return levels
    }
}
