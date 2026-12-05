import AVFoundation
import FitCore
import FitTools
import SwiftUI

/// Trim Video & Audio and Video to GIF: the first file's timeline (thumbnails for video, a
/// waveform for audio) with two handles for the part to keep. The handles write the same
/// `start` / `end` text options people can type, so the two always agree. A handle at the very
/// beginning or end clears its option ("from the beginning", "to the end"), which keeps batches
/// sensible.
struct TimeRangeEditor: View {
    let workspace: ToolWorkspace

    struct Media: Equatable {
        var duration: Double
        var hasVideo: Bool
        var thumbnails: [CGImage]
        var peaks: [Float]

        static func == (a: Media, b: Media) -> Bool {
            a.duration == b.duration && a.hasVideo == b.hasVideo && a.thumbnails.count == b.thumbnails.count && a.peaks == b.peaks
        }
    }

    enum Load: Equatable {
        case none, loading, ready(Media), failed(String)
    }

    enum Handle { case start, end }

    @State private var load: Load = .none
    /// The time shown in the large preview: the handle last dragged.
    @State private var previewTime: Double = 0
    @State private var preview: CGImage?

    private var options: OptionsDocument { workspace.options }
    private var file: URL? { workspace.files.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch load {
            case .none:
                box { message("Add a file to choose the part to keep on its timeline.") }
            case .loading:
                box { ProgressView().controlSize(.small) }
            case .failed(let text):
                box { message(text) }
            case .ready(let media):
                if media.hasVideo { previewFrame } else { Spacer(minLength: 0) }
                timeline(media)
                readout(media)
                if !media.hasVideo { Spacer(minLength: 0) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: file) { await loadMedia() }
        .task(id: previewKey) { await loadPreview() }
    }

    private func box<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ZStack { RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)); content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ text: String) -> some View {
        Label(text, systemImage: "timeline.selection").font(.callout).foregroundStyle(.quiet)
    }

    // MARK: Values

    private func time(_ key: String) -> Double? { TimeCode.parse(options.string(key)) }

    private func range(_ media: Media) -> (Double, Double) {
        let d = media.duration
        let s = min(max(0, time("start") ?? 0), d)
        let e = min(max(0, time("end") ?? d), d)
        return (s, max(s, e))
    }

    private func write(_ handle: Handle, _ t: Double, media: Media) {
        let snapped = (t * 10).rounded() / 10
        switch handle {
        case .start: options.set("start", .string(snapped <= 0.05 ? "" : TimeCode.format(snapped)))
        case .end: options.set("end", .string(snapped >= media.duration - 0.05 ? "" : TimeCode.format(snapped)))
        }
    }

    // MARK: Views

    private var previewFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85))
            if let preview {
                Image(decorative: preview, scale: 1).resizable().scaledToFit()
            }
            VStack {
                Spacer()
                HStack {
                    Text(TimeCode.format((previewTime * 10).rounded() / 10))
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                    Spacer()
                }
            }
            .padding(8)
        }
        .frame(minHeight: 100, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func timeline(_ media: Media) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let kept = range(media)
            let s = kept.0, e = kept.1
            let x0 = media.duration > 0 ? width * s / media.duration : 0
            let x1 = media.duration > 0 ? width * e / media.duration : width
            ZStack(alignment: .topLeading) {
                strip(media, width: width)
                    .frame(width: width, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                // Dim what's cut away.
                Rectangle().fill(Color.black.opacity(0.55)).frame(width: max(0, x0), height: 56)
                Rectangle().fill(Color.black.opacity(0.55)).frame(width: max(0, width - x1), height: 56).offset(x: x1)
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Theme.accent, lineWidth: 2.5)
                    .frame(width: max(8, x1 - x0), height: 56)
                    .offset(x: x0)
                    .allowsHitTesting(false)
                grip(.start).offset(x: x0 - 7)
                    .gesture(drag(.start, media: media, width: width))
                grip(.end).offset(x: x1 - 7)
                    .gesture(drag(.end, media: media, width: width))
            }
            .coordinateSpace(name: "timeline")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Part to keep")
            .accessibilityValue("\(TimeCode.format(s)) to \(TimeCode.format(e))")
            .accessibilityAdjustableAction { direction in
                let step = max(0.1, media.duration / 100)
                write(.end, min(media.duration, max(s + 0.1, e + (direction == .increment ? step : -step))), media: media)
            }
        }
        .frame(height: 56)
    }

    private func grip(_ handle: Handle) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Theme.accent)
            .frame(width: 14, height: 56)
            .overlay(Capsule().fill(Color.white.opacity(0.9)).frame(width: 2, height: 18))
            .contentShape(Rectangle().inset(by: -6))
            .help(handle == .start ? "Drag to choose where to start" : "Drag to choose where to end")
    }

    private func strip(_ media: Media, width: CGFloat) -> some View {
        TimelineStrip(media: media, width: width)
    }

    /// The thumbnails (video) or waveform (audio) under the handles. Shared with Make Clips.
    struct TimelineStrip: View {
        let media: Media
        let width: CGFloat

        var body: some View {
            content
        }

        @ViewBuilder
        private var content: some View {
        if media.hasVideo, !media.thumbnails.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(media.thumbnails.enumerated()), id: \.offset) { _, image in
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width / CGFloat(media.thumbnails.count), height: 56)
                        .clipped()
                }
            }
        } else {
            let tint = Theme.accent
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.secondary.opacity(0.15)))
                guard !media.peaks.isEmpty else { return }
                let bar = size.width / CGFloat(media.peaks.count)
                for (i, peak) in media.peaks.enumerated() {
                    let h = max(1, CGFloat(peak) * (size.height - 8))
                    let r = CGRect(x: CGFloat(i) * bar, y: (size.height - h) / 2, width: max(1, bar - 1), height: h)
                    context.fill(Path(r), with: .color(tint.opacity(0.8)))
                }
            }
        }
        }
    }

    private func readout(_ media: Media) -> some View {
        let (s, e) = range(media)
        return HStack(spacing: 14) {
            Text("Keep \(TimeCode.format(s)) – \(TimeCode.format(e))").monospacedDigit()
            Text("\(TimeCode.format(e - s)) of \(TimeCode.format(media.duration))")
                .monospacedDigit().foregroundStyle(.quiet)
            Spacer()
            if workspace.files.count > 1 {
                Text("Showing the first file; the times apply to each one.")
                    .foregroundStyle(.quiet)
            }
            Button("Keep All") {
                options.set("start", .string(""))
                options.set("end", .string(""))
            }
            .controlSize(.small)
        }
        .font(.system(size: 13))
    }

    private func drag(_ handle: Handle, media: Media, width: CGFloat) -> some Gesture {
        // Measured on the timeline itself, so the handle follows the pointer exactly.
        DragGesture(minimumDistance: 0, coordinateSpace: .named("timeline"))
            .onChanged { value in
                let (s, e) = range(media)
                var t = Double(max(0, min(width, value.location.x)) / max(1, width)) * media.duration
                if handle == .start { t = min(t, e - 0.1) } else { t = max(t, s + 0.1) }
                previewTime = t
                write(handle, t, media: media)
            }
    }

    // MARK: Loading

    private var previewKey: String {
        "\(file?.path ?? "")|\((previewTime * 4).rounded() / 4)"
    }

    private func loadPreview() async {
        guard case .ready(let media) = load, media.hasVideo, let file else { preview = nil; return }
        if let image = await Self.frame(of: file, at: previewTime), !Task.isCancelled {
            preview = image
        }
    }

    /// One upright frame of `file` at `time`, up to `maxSide` pixels.
    static func frame(of file: URL, at time: Double, maxSide: CGFloat = 960) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        return try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
    }

    private func loadMedia() async {
        guard let file else { load = .none; return }
        load = .loading
        let loaded = await Self.timeline(of: file, emptyMessage: "This file has no length to trim.",
                                         failedMessage: "Couldn't read this file's timeline. Type the times below instead.")
        guard !Task.isCancelled else { return }
        load = loaded
        if case .ready = loaded { previewTime = time("start") ?? 0 }
    }

    /// Length plus 12 thumbnails (video) or a waveform (audio), for a timeline. Shared with Make Clips.
    static func timeline(of file: URL, emptyMessage: String, failedMessage: String) async -> Load {
        do {
            let asset = AVURLAsset(url: file)
            let duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0 else { return .failed(emptyMessage) }
            let video = try await asset.loadTracks(withMediaType: .video).first
            var media = Media(duration: duration, hasVideo: video != nil, thumbnails: [], peaks: [])
            if video != nil {
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 240, height: 240)
                let tolerance = CMTime(seconds: max(0.5, duration / 24), preferredTimescale: 600)
                generator.requestedTimeToleranceBefore = tolerance
                generator.requestedTimeToleranceAfter = tolerance
                for i in 0..<12 {
                    let t = duration * (Double(i) + 0.5) / 12
                    if let result = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
                        media.thumbnails.append(result.image)
                    }
                    if Task.isCancelled { return .none }
                }
            } else {
                media.peaks = await peaks(of: asset, buckets: 160)
            }
            return .ready(media)
        } catch {
            return .failed(failedMessage)
        }
    }

    /// Loudest sample per slice of the first audio track, 0…1, read as 16-bit mono.
    nonisolated static func peaks(of asset: AVURLAsset, buckets: Int) async -> [Float] {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let duration = try? await asset.load(.duration).seconds, duration > 0,
              let reader = try? AVAssetReader(asset: asset) else { return [] }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 8000,
        ])
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        let total = max(1, Int(duration * 8000))
        var peaks = [Float](repeating: 0, count: buckets)
        var index = 0
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &length, totalLengthOut: nil,
                                              dataPointerOut: &pointer) == kCMBlockBufferNoErr, let pointer else { continue }
            pointer.withMemoryRebound(to: Int16.self, capacity: length / 2) { samples in
                for i in 0..<(length / 2) {
                    let b = min(buckets - 1, (index + i) * buckets / total)
                    peaks[b] = max(peaks[b], Float(abs(Int32(samples[i]))) / 32768)
                }
            }
            index += length / 2
            if Task.isCancelled { reader.cancelReading(); return [] }
        }
        let top = max(0.0001, peaks.max() ?? 1)
        return peaks.map { $0 / top }
    }
}
