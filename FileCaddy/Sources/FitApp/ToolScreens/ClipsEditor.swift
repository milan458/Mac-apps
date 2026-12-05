import AVFoundation
import AVKit
import FitCore
import FitTools
import SwiftUI

/// Make Clips: the first video's timeline with every clip marked on it. Add a clip at the playhead,
/// drag its ends, play it, or remove it. The ranges are written to the same `clips` text option
/// people (and AI apps) can type, "0:12-0:45, 1:30-2:10", so the two always agree.
struct ClipsEditor: View {
    let workspace: ToolWorkspace

    typealias Media = TimeRangeEditor.Media
    typealias Load = TimeRangeEditor.Load
    enum Handle { case start, end, move }

    @State private var load: Load = .none
    @State private var selected: Int?
    @State private var previewTime: Double = 0
    @State private var preview: CGImage?
    @State private var player: AVPlayer?
    @State private var stopObserver: Any?
    /// The clip as it was when a drag began, so moves are relative to where it started.
    @State private var dragOrigin: ClipRange?

    /// A new clip's length when there's room.
    static let newClipLength = 30.0

    private var options: OptionsDocument { workspace.options }
    private var file: URL? { workspace.files.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch load {
            case .none:
                box { message("Add a video to mark the clips to make.") }
            case .loading:
                box { ProgressView().controlSize(.small) }
            case .failed(let text):
                box { message(text) }
            case .ready(let media):
                previewArea(media)
                timeline(media)
                controls(media)
                clipList(media)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: file) { await loadMedia() }
        .task(id: previewKey) { await loadPreview() }
        .onDisappear { stop() }
    }

    private func box<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ZStack { RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)); content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ text: String) -> some View {
        Label(text, systemImage: "rectangle.portrait.on.rectangle.portrait").font(.callout).foregroundStyle(.quiet)
    }

    // MARK: Values

    /// The typed clips, or nil when the text can't be read (shown, with a way to clear it).
    private var parsed: Result<[ClipRange], ToolFailure> {
        do { return .success(try ClipPlan.parse(options.string("clips"))) } catch {
            return .failure(ToolFailure.from(error))
        }
    }

    private var parseFailure: ToolFailure? {
        if case .failure(let failure) = parsed { return failure }
        return nil
    }

    private var clips: [ClipRange] {
        if case .success(let c) = parsed { return c }
        return []
    }

    private func write(_ ranges: [ClipRange]) {
        options.set("clips", .string(ClipPlan.format(ranges)))
    }

    private func snap(_ t: Double) -> Double { (t * 10).rounded() / 10 }

    private var lengthLimit: Double? {
        MakeClipsTool.Options.Platform(rawValue: options.string("platform"))?.lengthLimit
    }

    // MARK: Preview

    private var cropRatio: Double? {
        guard options.string("fill") != "blur" else { return nil }
        return MakeClipsTool.Options.Aspect(rawValue: options.string("aspect"))?.ratio
    }

    @ViewBuilder
    private func previewArea(_ media: Media) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85))
            if let player {
                VideoPlayer(player: player)
            } else if let preview {
                GeometryReader { geo in
                    let size = CGSize(width: preview.width, height: preview.height)
                    let scale = min(geo.size.width / max(1, size.width), geo.size.height / max(1, size.height))
                    let shown = CGSize(width: size.width * scale, height: size.height * scale)
                    let origin = CGPoint(x: (geo.size.width - shown.width) / 2, y: (geo.size.height - shown.height) / 2)
                    ZStack(alignment: .topLeading) {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .frame(width: shown.width, height: shown.height)
                            .offset(x: origin.x, y: origin.y)
                        if let ratio = cropRatio {
                            let crop = centreCrop(shown, ratio: ratio)
                            let box = crop.offsetBy(dx: origin.x, dy: origin.y)
                            Path { p in
                                p.addRect(CGRect(origin: origin, size: shown))
                                p.addRect(box)
                            }
                            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(Theme.accent, lineWidth: 2)
                                .frame(width: box.width, height: box.height)
                                .offset(x: box.minX, y: box.minY)
                            if options.string("reframe") == "faces" {
                                Text("Follows faces")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.black.opacity(0.6), in: Capsule())
                                    .foregroundStyle(.white)
                                    .offset(x: box.minX + 6, y: box.minY + 6)
                            }
                        }
                    }
                }
            }
            if player == nil {
                VStack {
                    Spacer()
                    HStack {
                        Text(TimeCode.format(snap(previewTime)))
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.6), in: Capsule())
                            .foregroundStyle(.white)
                        Spacer()
                    }
                }
                .padding(8)
                .allowsHitTesting(false)
            }
        }
        .frame(minHeight: 100, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func centreCrop(_ size: CGSize, ratio: Double) -> CGRect {
        let w = Double(size.width), h = Double(size.height)
        if w / max(1, h) > ratio {
            let cw = h * ratio
            return CGRect(x: (w - cw) / 2, y: 0, width: cw, height: h)
        }
        let ch = w / ratio
        return CGRect(x: 0, y: (h - ch) / 2, width: w, height: ch)
    }

    // MARK: Timeline

    private func timeline(_ media: Media) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let d = max(0.001, media.duration)
            let ranges = clips
            ZStack(alignment: .topLeading) {
                TimeRangeEditor.TimelineStrip(media: media, width: width)
                    .frame(width: width, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("clips")).onChanged { value in
                        stop()
                        previewTime = min(d, max(0, Double(value.location.x / max(1, width)) * d))
                    })
                Rectangle().fill(Color.black.opacity(ranges.isEmpty ? 0 : 0.35)).frame(width: width, height: 56)
                    .allowsHitTesting(false)
                ForEach(Array(ranges.enumerated()), id: \.offset) { i, clip in
                    let x0 = width * CGFloat(min(clip.start, d) / d)
                    let x1 = width * CGFloat(min(clip.end, d) / d)
                    let isSelected = selected == i
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Theme.accent.opacity(isSelected ? 0.28 : 0.16))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.accent, lineWidth: isSelected ? 2.5 : 1.5))
                        .overlay(alignment: .topLeading) {
                            Text("\(i + 1)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 3))
                                .padding(3)
                        }
                        .frame(width: max(8, x1 - x0), height: 56)
                        .offset(x: x0)
                        .onTapGesture { select(i) }
                        .gesture(drag(.move, index: i, media: media, width: width), including: isSelected ? .all : .subviews)
                    if isSelected {
                        grip().offset(x: x0 - 7).gesture(drag(.start, index: i, media: media, width: width))
                        grip().offset(x: x1 - 7).gesture(drag(.end, index: i, media: media, width: width))
                    }
                }
                // Playhead.
                Rectangle().fill(Color.white).frame(width: 2, height: 64)
                    .offset(x: width * CGFloat(min(previewTime, d) / d) - 1, y: -4)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(name: "clips")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clips on the timeline")
            .accessibilityValue(ranges.isEmpty ? "None marked" : ClipPlan.format(ranges))
        }
        .frame(height: 56)
    }

    private func grip() -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Theme.accent)
            .frame(width: 14, height: 56)
            .overlay(Capsule().fill(Color.white.opacity(0.9)).frame(width: 2, height: 18))
            .contentShape(Rectangle().inset(by: -6))
            .help("Drag to change where this clip starts or ends")
    }

    private func drag(_ handle: Handle, index: Int, media: Media, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: handle == .move ? 3 : 0, coordinateSpace: .named("clips"))
            .onChanged { value in
                var ranges = clips
                guard ranges.indices.contains(index) else { return }
                stop()
                let d = media.duration
                let origin = dragOrigin ?? ranges[index]
                if dragOrigin == nil { dragOrigin = origin }
                let t = Double(max(0, min(width, value.location.x)) / max(1, width)) * d
                var clip = ranges[index]
                switch handle {
                case .start:
                    clip.start = snap(min(t, clip.end - ClipPlan.minLength))
                    previewTime = clip.start
                case .end:
                    clip.end = snap(max(t, clip.start + ClipPlan.minLength))
                    previewTime = clip.end
                case .move:
                    let shift = Double(value.translation.width / max(1, width)) * d
                    let length = origin.duration
                    let start = min(max(0, origin.start + shift), max(0, d - length))
                    clip = ClipRange(start: snap(start), end: snap(start + length))
                    previewTime = clip.start
                }
                clip.start = max(0, clip.start)
                clip.end = min(d, clip.end)
                ranges[index] = clip
                write(ranges)
            }
            .onEnded { _ in dragOrigin = nil }
    }

    // MARK: Buttons and list

    private func controls(_ media: Media) -> some View {
        HStack(spacing: 10) {
            Button { add(media) } label: { Label("Add Clip", systemImage: "plus") }
                .help("Adds a \(Int(Self.newClipLength))-second clip at the playhead; drag its ends to adjust it")
            if let i = selected, clips.indices.contains(i) {
                Button { player == nil ? play(clips[i]) : stop() } label: {
                    Label(player == nil ? "Play Clip \(i + 1)" : "Stop", systemImage: player == nil ? "play.fill" : "stop.fill")
                }
                Button { remove(i) } label: { Label("Remove", systemImage: "minus") }
            }
            Spacer()
            if let failure = parseFailure {
                Text(failure.message).foregroundStyle(.red).lineLimit(1)
                Button("Clear") { options.set("clips", .string("")) }
            } else if workspace.files.count > 1 {
                Text("Showing the first video; the same clips are cut from each one.").foregroundStyle(.quiet).lineLimit(1)
            }
        }
        .controlSize(.small)
        .font(.system(size: 13))
    }

    @ViewBuilder
    private func clipList(_ media: Media) -> some View {
        let ranges = clips
        if ranges.isEmpty {
            let chunk = options.int("chunkSeconds") ?? 0
            Text(chunk > 0
                 ? "No clips marked: the whole video will be cut into \(TimeCode.format(Double(chunk))) clips."
                 : "No clips marked: the first \(TimeCode.format(min(media.duration, ClipPlan.defaultLength))) will be made into a clip. Move the playhead and click Add Clip to choose.")
                .font(.system(size: 13)).foregroundStyle(.quiet)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(ranges.enumerated()), id: \.offset) { i, clip in
                        let over = lengthLimit.map { clip.duration > $0 + 0.5 } ?? false
                        Button { select(i) } label: {
                            HStack(spacing: 5) {
                                Text("\(i + 1)").fontWeight(.bold)
                                Text("\(TimeCode.format(clip.start))–\(TimeCode.format(clip.end))").monospacedDigit()
                                Text(TimeCode.format(clip.duration)).monospacedDigit().foregroundStyle(.quiet)
                                if over {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                                        .help("Longer than the platform allows")
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(selected == i ? Theme.accent.opacity(0.3) : Color.secondary.opacity(0.15),
                                        in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .font(.system(size: 12))
        }
    }

    private func select(_ i: Int) {
        stop()
        selected = i
        if clips.indices.contains(i) { previewTime = clips[i].start }
    }

    private func add(_ media: Media) {
        stop()
        let d = media.duration
        let length = min(Self.newClipLength, d)
        let start = snap(min(previewTime, max(0, d - length)))
        let clip = ClipRange(start: start, end: snap(min(d, start + length)))
        guard clip.duration >= ClipPlan.minLength else { return }
        var ranges = clips + [clip]
        ranges.sort { $0.start < $1.start }
        write(ranges)
        selected = ranges.firstIndex(of: clip)
    }

    private func remove(_ i: Int) {
        stop()
        var ranges = clips
        guard ranges.indices.contains(i) else { return }
        ranges.remove(at: i)
        write(ranges)
        selected = ranges.isEmpty ? nil : min(i, ranges.count - 1)
    }

    // MARK: Playing

    private func play(_ clip: ClipRange) {
        guard let file else { return }
        stop()
        let p = AVPlayer(url: file)
        let end = CMTime(seconds: clip.end, preferredTimescale: 600)
        stopObserver = p.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) { [weak p] in
            p?.pause()
        }
        p.seek(to: CMTime(seconds: clip.start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { _ in
            p.play()
        }
        player = p
    }

    private func stop() {
        guard let p = player else { return }
        p.pause()
        if let stopObserver { p.removeTimeObserver(stopObserver) }
        stopObserver = nil
        player = nil
    }

    // MARK: Loading

    private var previewKey: String {
        "\(file?.path ?? "")|\((previewTime * 4).rounded() / 4)"
    }

    private func loadPreview() async {
        guard case .ready(let media) = load, media.hasVideo, let file else { preview = nil; return }
        if let image = await TimeRangeEditor.frame(of: file, at: previewTime), !Task.isCancelled {
            preview = image
        }
    }

    private func loadMedia() async {
        stop()
        guard let file else { load = .none; return }
        load = .loading
        let loaded = await TimeRangeEditor.timeline(of: file, emptyMessage: "This video has no length to cut clips from.",
                                                    failedMessage: "Couldn't read this video's timeline. Type the clips in the settings instead.")
        guard !Task.isCancelled else { return }
        load = loaded
        selected = clips.isEmpty ? nil : 0
        previewTime = clips.first?.start ?? 0
        if case .ready = loaded { await loadPreview() }
    }
}
