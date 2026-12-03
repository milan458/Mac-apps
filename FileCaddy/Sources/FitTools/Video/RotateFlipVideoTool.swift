import AVFoundation
import CoreGraphics
import Foundation
import FitCore

/// Fix sideways or mirrored videos. Rotation only changes the track's display transform and
/// copies the streams as they are (lossless, seconds); flips are re-encoded because many
/// players ignore a mirrored transform.
public struct RotateFlipVideoTool: FileTool {
    public struct Options: ToolOptions {
        public enum Rotation: String, Codable, Sendable, CaseIterable {
            case none
            /// 90° clockwise.
            case right
            /// 90° counter-clockwise.
            case left
            case upsideDown = "180"
        }

        public enum Flip: String, Codable, Sendable, CaseIterable {
            case none, horizontal, vertical
        }

        public var rotate: Rotation = .right
        public var flip: Flip = .none

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ r: Rotation, _ f: Flip) -> Options { var o = Options(); o.rotate = r; o.flip = f; return o }
            return [
                ToolPreset("Rotate right", detail: "90° clockwise, no re-encode", make(.right, .none)),
                ToolPreset("Rotate left", detail: "90° counter-clockwise, no re-encode", make(.left, .none)),
                ToolPreset("Upside down", detail: "180°, no re-encode", make(.upsideDown, .none)),
                ToolPreset("Mirror", detail: "Flip left to right, re-encodes", make(.none, .horizontal)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "rotate-flip-video",
        name: "Rotate & Flip Video",
        summary: "Fix sideways, upside-down or mirrored videos, without re-encoding when possible.",
        categories: [.video],
        accepts: [.video],
        keywords: ["rotate", "flip", "mirror", "sideways", "upside down", "portrait", "landscape", "turn", "90"],
        pickerRank: 42,
        maxParallel: 2
    )

    /// The change in AVFoundation's display space (origin top-left, y down), rotation then flip.
    static func adjustment(_ o: Options) -> CGAffineTransform {
        var t: CGAffineTransform
        switch o.rotate {
        case .none: t = .identity
        case .right: t = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        case .left: t = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        case .upsideDown: t = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        }
        switch o.flip {
        case .none: break
        case .horizontal: t = t.concatenating(CGAffineTransform(scaleX: -1, y: 1))
        case .vertical: t = t.concatenating(CGAffineTransform(scaleX: 1, y: -1))
        }
        return t
    }

    /// The track's transform followed by `adjustment`, moved so the picture starts at the origin
    /// (how players expect a preferredTransform to look).
    static func combined(_ transform: CGAffineTransform, natural: CGSize, adjustment: CGAffineTransform) -> CGAffineTransform {
        let t = transform.concatenating(adjustment)
        let rect = CGRect(origin: .zero, size: natural).applying(t)
        var out = t.concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        // Snap float noise so a plain rotation stays an exact matrix.
        func snap(_ v: CGFloat) -> CGFloat { abs(v - v.rounded()) < 1e-6 ? v.rounded() : v }
        out = CGAffineTransform(a: snap(out.a), b: snap(out.b), c: snap(out.c), d: snap(out.d), tx: snap(out.tx), ty: snap(out.ty))
        return out
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let source = try await MediaSource.load(input)
        let video = try source.requireVideo(descriptor.name)
        try source.requireDuration()
        if o.rotate == .none && o.flip == .none {
            throw ToolSkip("Nothing to change: choose a rotation or a flip.")
        }

        let transform = Self.combined(video.transform, natural: video.naturalSize, adjustment: Self.adjustment(o))
        let display = CGRect(origin: .zero, size: video.naturalSize).applying(transform).size
        let sizeNote = "\(Int(abs(display.width).rounded()))×\(Int(abs(display.height).rounded()))"
        let suffix: String = {
            switch (o.rotate, o.flip) {
            case (.none, _): return "-flipped"
            case (_, .none): return "-rotated"
            default: return "-rotated-flipped"
            }
        }()

        if o.flip == .none {
            // Lossless: same samples, new display transform.
            let (fileType, ext): (AVFileType, String) = {
                switch input.pathExtension.lowercased() {
                case "mp4": return (.mp4, "mp4")
                case "m4v": return (.m4v, "m4v")
                default: return (.mov, "mov")
                }
            }()
            let output = job.output(for: input, suffix: suffix, ext: ext)
            do {
                let composition = try await Self.rotatedComposition(source, video: video, transform: transform)
                try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: fileType,
                                          metadata: source.metadata, progress: job.progress)
                return ToolProduct(file: output, notes: [sizeNote], detail: "Lossless (no re-encode)")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Fall through to a re-encode, which always works.
                try? FileManager.default.removeItem(at: output)
            }
        }

        // Re-encode with the new transform baked into the pixels.
        let turned = VideoTrackInfo(track: video.track, naturalSize: video.naturalSize, transform: transform,
                                    displaySize: CGSize(width: abs(display.width), height: abs(display.height)),
                                    frameRate: video.frameRate, dataRate: video.dataRate, codec: video.codec, hasOnlyColorProfile: video.hasOnlyColorProfile)
        let rotated = MediaSource(url: source.url, asset: source.asset, duration: source.duration, durationTime: source.durationTime,
                                  video: turned, audioTracks: source.audioTracks, audioCodec: source.audioCodec,
                                  audioSampleRate: source.audioSampleRate, audioChannels: source.audioChannels,
                                  metadata: source.metadata)
        let codec: VideoCodec = video.codec == kCMVideoCodecType_HEVC ? .hevc : .h264
        let container: VideoContainer = input.pathExtension.lowercased() == "mov" ? .mov : .mp4
        let size = VideoMath.scaled(turned.displaySize, maxShortSide: nil)
        // High quality: generous bits per pixel, but no more than the source used.
        var bitrate = VideoMath.bitrate(bitsPerPixel: codec == .hevc ? 0.09 : 0.13, size: size, fps: video.frameRate)
        if video.dataRate > 0 { bitrate = min(bitrate, max(video.dataRate * 1.05, 500_000)) }
        let output = job.output(for: input, suffix: suffix, ext: container.fileExtension)
        let settings = VideoEncodeSettings(codec: codec, container: container, videoBitrate: bitrate, outputSize: size,
                                           frameRate: video.frameRate,
                                           audioBitrate: source.audioTracks.isEmpty ? nil : 192_000,
                                           metadata: source.metadata)
        let kept = try await VideoTranscoder.transcode(rotated, to: output, settings: settings, progress: job.progress)
        var notes = [sizeNote]
        if o.flip == .none { notes.append("Re-encoded: the streams couldn't be copied as they are.") }
        if !kept { notes.append("Metadata couldn't be kept in this format.") }
        return ToolProduct(file: output, notes: notes, detail: EncoderInfo.detail(codec))
    }

    /// All of the source's video and audio, with the video track's display transform replaced.
    static func rotatedComposition(_ source: MediaSource, video: VideoTrackInfo,
                                   transform: CGAffineTransform) async throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        guard let v = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ToolFailure("Couldn't prepare the video track.")
        }
        let videoRange = try await video.track.load(.timeRange)
        try v.insertTimeRange(videoRange, of: video.track, at: videoRange.start)
        v.preferredTransform = transform
        for track in source.audioTracks {
            guard let a = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let range = try await track.load(.timeRange)
            try a.insertTimeRange(range, of: track, at: range.start)
        }
        return composition
    }
}
