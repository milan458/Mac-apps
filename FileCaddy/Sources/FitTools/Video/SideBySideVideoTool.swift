import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Side by Side Video: two to four videos in one frame (in a row, stacked, or a 2×2 grid), or one
/// small in a corner of another (picture in picture). Each video keeps its whole picture; the
/// frame size comes from the videos (never above 4K). AVMutableVideoComposition layer
/// instructions place them; the result is H.264 with the first video's sound, all of them mixed,
/// or none.
public struct SideBySideVideoTool: FileTool {
    public struct Options: ToolOptions {
        public var layout: VideoLayout.Arrangement = .sideBySide
        /// "longest" (shorter videos end on black) or "shortest" (everything stops together).
        public var length: String = "longest"
        /// "first", "mix" or "none".
        public var audio: String = "first"
        /// Pixels between the videos.
        public var gap: Int = 0
        /// Picture in picture: the small video's width as a percentage of the frame.
        public var insetSize: Int = 30
        public var insetCorner: VideoLayout.Corner = .bottomRight
        /// Output file name without extension. Empty = "<first video>-side-by-side".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var stacked = Options(); stacked.layout = .stacked
            var grid = Options(); grid.layout = .grid; grid.gap = 4
            var pip = Options(); pip.layout = .pictureInPicture
            var reaction = Options(); reaction.layout = .pictureInPicture; reaction.audio = "mix"; reaction.insetCorner = .topRight
            reaction.length = "shortest"
            return [
                ToolPreset("Side by side", detail: "Compare two clips", Options()),
                ToolPreset("Stacked", detail: "One above the other, for phones", stacked),
                ToolPreset("2×2 grid", detail: "Up to four videos", grid),
                ToolPreset("Picture in picture", detail: "The second video small in a corner", pip),
                ToolPreset("Reaction video", detail: "Picture in picture with both sounds", reaction),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "side-by-side-video",
        name: "Side by Side Video",
        summary: "Put two videos next to each other, one above the other, up to four in a grid, or one in a corner of another.",
        categories: [.video],
        accepts: [.video],
        mode: .combine,
        keywords: ["side by side video", "video collage", "split screen", "compare videos", "stack videos", "grid", "2x2",
                   "picture in picture", "pip", "reaction video", "duet", "combine videos"],
        pickerRank: 48,
        maxParallel: 1
    )

    struct Part {
        let url: URL
        let source: MediaSource
        let video: VideoTrackInfo
        let range: CMTimeRange
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard ["longest", "shortest"].contains(o.length) else {
            throw ToolFailure("“\(o.length)” isn't a length choice.", suggestion: "Use longest or shortest.")
        }
        guard ["first", "mix", "none"].contains(o.audio) else {
            throw ToolFailure("“\(o.audio)” isn't a sound choice.", suggestion: "Use first, mix or none.")
        }
        guard job.inputs.count >= 2 else { throw ToolSkip("Add at least two videos to put side by side.") }
        let limit = o.layout == .pictureInPicture ? 2 : 4
        guard job.inputs.count <= limit else {
            throw ToolFailure(o.layout == .pictureInPicture ? "Picture in picture takes two videos: the main one first, then the small one."
                                                            : "This layout takes up to 4 videos; \(job.inputs.count) were added.",
                              suggestion: "Remove some videos, or run it again for the others.")
        }

        var parts: [Part] = []
        for url in job.inputs {
            try Task.checkCancellation()
            let source = try await MediaSource.load(url)
            let video = try source.requireVideo(descriptor.name)
            try source.requireDuration()
            let range = try await CompositionExport.range(of: video.track)
            guard range.duration > .zero else { throw ToolFailure("“\(url.lastPathComponent)” has no playable picture.") }
            parts.append(Part(url: url, source: source, video: video, range: range))
        }
        job.progress(0.03)

        let sizes = parts.map { (width: Double($0.video.displaySize.width), height: Double($0.video.displaySize.height)) }
        let plan = try VideoLayout.plan(o.layout, sizes: sizes, gap: Double(min(max(o.gap, 0), 200)),
                                        insetScale: Double(o.insetSize) / 100, corner: o.insetCorner)
        let totalSeconds = VideoLayout.length(parts.map { $0.range.duration.seconds }, longest: o.length == "longest")
        let total = CMTime(seconds: totalSeconds, preferredTimescale: 60_000)

        let composition = AVMutableComposition()
        var layers: [AVMutableVideoCompositionLayerInstruction] = []
        do {
            for (i, part) in parts.enumerated() {
                guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                    throw ToolFailure("Couldn't start the combined video.")
                }
                let span = CMTimeMinimum(part.range.duration, total)
                try track.insertTimeRange(CMTimeRange(start: part.range.start, duration: span), of: part.video.track, at: .zero)
                let p = plan.placements[i]
                let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
                layer.setTransform(VideoGeometry.upright(part.video)
                    .concatenating(CGAffineTransform(scaleX: CGFloat(p.scale), y: CGFloat(p.scale)))
                    .concatenating(CGAffineTransform(translationX: CGFloat(p.x), y: CGFloat(p.y))), at: .zero)
                if span < total { layer.setOpacity(0, at: span) }
                layers.append(layer)

                let wantsSound = o.audio == "mix" || (o.audio == "first" && i == 0)
                if wantsSound, let audio = part.source.audioTracks.first {
                    let audioRange = try await CompositionExport.range(of: audio)
                    if audioRange.duration > .zero,
                       let a = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                        try a.insertTimeRange(CMTimeRange(start: audioRange.start, duration: CMTimeMinimum(audioRange.duration, total)),
                                              of: audio, at: .zero)
                    }
                }
            }
        } catch let failure as ToolFailure {
            throw failure
        } catch {
            throw ToolFailure("Couldn't combine the videos: \(MediaPump.describe(error)).",
                              suggestion: "Check each plays in QuickTime Player, or convert them with Convert Video first.")
        }
        // The small picture goes on top.
        if o.layout == .pictureInPicture { layers.reverse() }

        let fps = min(60, max(1, parts.map { MakeClipsTool.frameRate(source: $0.video.frameRate, max: 60) }.max() ?? 30))
        let instructions = AVMutableVideoComposition()
        instructions.renderSize = CGSize(width: plan.width, height: plan.height)
        instructions.frameDuration = CMTime(value: CMTimeValue((60_000 / fps).rounded()), timescale: 60_000)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: total)
        instruction.backgroundColor = CGColor(gray: 0, alpha: 1)
        instruction.layerInstructions = layers
        instructions.instructions = [instruction]

        let (type, ext) = CompositionExport.container(for: parts[0].url)
        let name = o.outputName.trimmingCharacters(in: .whitespaces)
        let fileName = name.isEmpty
            ? OutputNaming.fileName(for: parts[0].url, suffix: "-side-by-side", ext: ext)
            : OutputNaming.sanitize(name) + "." + ext
        let output = job.output(named: fileName)
        try await CompositionExport.export(composition, preset: AVAssetExportPresetHighestQuality, to: output, fileType: type,
                                           videoComposition: instructions, progress: { job.progress(0.03 + $0 * 0.97) })

        var notes = ["\(parts.count) videos, \(plan.width)×\(plan.height), \(TimeCode.format(totalSeconds.rounded()))."]
        if o.length == "longest", parts.contains(where: { $0.range.duration.seconds < totalSeconds - 0.05 }) {
            notes.append("Shorter videos end on black. Choose “Shortest” to stop when the first one ends.")
        }
        let silent = parts.enumerated().filter { (o.audio == "mix" || $0.offset == 0) && $0.element.source.audioTracks.isEmpty }
        if o.audio != "none" && !silent.isEmpty {
            notes.append(o.audio == "first" ? "The first video has no sound, so the result is silent." : "\(silent.count) of the videos have no sound.")
        }
        let layoutName: String
        switch o.layout {
        case .sideBySide: layoutName = "Side by side"
        case .stacked: layoutName = "Stacked"
        case .grid: layoutName = "Grid"
        case .pictureInPicture: layoutName = "Picture in picture"
        }
        return ToolProduct(file: output, notes: notes, detail: "\(layoutName) · H.264 · \(Int(fps.rounded())) fps")
    }
}
