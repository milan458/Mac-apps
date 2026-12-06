import AVFoundation
import FitCore
import FitTools
import SwiftUI

/// Resize & Crop Video: a frame from the first video with the crop drawn on it. Drag inside the
/// box to move it; drag a corner to resize it (keeping the shape, or freely with Free). The box
/// edits the same options the export reads (`ResizeCropVideoTool.cropRect`), so what you see is
/// what you get, and a shape's position and size carry over to every video in the batch.
struct CropEditor: View {
    /// Options set by dragging, so they don't need fields of their own in the settings pane.
    static let optionKeys: Set<String> = ["focusX", "focusY", "cropX", "cropY", "cropWidth", "cropHeight"]

    let workspace: ToolWorkspace

    enum Load: Equatable {
        case none
        case loading
        case ready(CGImage, CGSize)
        case failed(String)

        static func == (a: Load, b: Load) -> Bool {
            switch (a, b) {
            case (.none, .none), (.loading, .loading): return true
            case let (.ready(i, s), .ready(j, t)): return i === j && s == t
            case let (.failed(x), .failed(y)): return x == y
            default: return false
            }
        }
    }

    @State private var load: Load = .none
    /// The crop when a drag began, in display pixels, so moves are relative to where it started.
    @State private var dragStart: CGRect?

    private var options: OptionsDocument { workspace.options }
    private var file: URL? { workspace.files.first }

    private var decoded: ResizeCropVideoTool.Options {
        (try? JSONDecoder().decode(ResizeCropVideoTool.Options.self, from: options.data())) ?? .init()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85))
                switch load {
                case .none:
                    placeholder("Add a video to see the crop on it.")
                case .loading:
                    ProgressView().controlSize(.small)
                case .failed(let message):
                    placeholder(message)
                case .ready(let image, let display):
                    if decoded.keepsWholePicture {
                        wholePicture(image: image, display: display)
                    } else {
                        canvas(image: image, display: display)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 10) {
                Text(caption).font(.system(size: 13)).foregroundStyle(.quiet)
                Spacer()
                if case .ready = load, !decoded.keepsWholePicture {
                    Button("Centre") { centre() }
                        .controlSize(.small)
                }
            }
        }
        .task(id: file) { await loadFrame() }
    }

    private func placeholder(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "crop").font(.system(size: 22, weight: .light))
            Text(text).font(.callout)
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    private var caption: String {
        guard case .ready(_, let display) = load else {
            return "The box shows exactly what's kept."
        }
        let o = decoded
        guard let crop = try? ResizeCropVideoTool.cropRect(display: display, options: o) else { return "" }
        let out = ResizeCropVideoTool.outputSize(display: display, options: o, crop: crop)
        var text = "\(Int(display.width))×\(Int(display.height)) to \(Int(out.width))×\(Int(out.height))"
        if o.keepsWholePicture {
            text += o.fill == .bars ? ", whole picture with black bars" : ", whole picture on a blurred background"
            if workspace.files.count > 1 { text += ". Showing the first video; each one is done the same way." }
            return text
        }
        if workspace.files.count > 1 { text += ". Showing the first video; the same crop applies to each one." }
        return text
    }

    // MARK: Canvas

    /// The result's frame when nothing is cropped: the whole picture fitted inside the new shape, on a
    /// blurred copy of itself or black bars, as the export draws it.
    private func wholePicture(image: CGImage, display: CGSize) -> some View {
        let o = decoded
        let out = ResizeCropVideoTool.outputSize(display: display, options: o, crop: CGRect(origin: .zero, size: display))
        return GeometryReader { geo in
            let frameScale = min(geo.size.width / max(1, out.width), (geo.size.height - 12) / max(1, out.height))
            let frame = CGSize(width: out.width * frameScale, height: out.height * frameScale)
            let fit = min(frame.width / display.width, frame.height / display.height)
            ZStack {
                if o.fill == .blur {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: frame.width, height: frame.height)
                        .blur(radius: 14, opaque: true)
                        .brightness(-0.12)
                        .clipped()
                } else {
                    Color.black
                }
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: display.width * fit, height: display.height * fit)
            }
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.8), lineWidth: 1))
            .frame(width: geo.size.width, height: geo.size.height)
            .accessibilityLabel("Preview of the result: the whole picture in the new shape")
        }
    }

    private func canvas(image: CGImage, display: CGSize) -> some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / display.width, geo.size.height / display.height)
            let shown = CGSize(width: display.width * scale, height: display.height * scale)
            let origin = CGPoint(x: (geo.size.width - shown.width) / 2, y: (geo.size.height - shown.height) / 2)
            let crop = (try? ResizeCropVideoTool.cropRect(display: display, options: decoded)) ?? CGRect(origin: .zero, size: display)
            let box = CGRect(x: origin.x + crop.minX * scale, y: origin.y + crop.minY * scale,
                             width: crop.width * scale, height: crop.height * scale)

            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: shown.width, height: shown.height)
                    .offset(x: origin.x, y: origin.y)
                // Dim what's cut away.
                Path { p in
                    p.addRect(CGRect(origin: origin, size: shown))
                    p.addRect(box)
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                // Rule of thirds inside the box.
                Path { p in
                    for i in 1...2 {
                        let x = box.minX + box.width * CGFloat(i) / 3, y = box.minY + box.height * CGFloat(i) / 3
                        p.move(to: CGPoint(x: x, y: box.minY)); p.addLine(to: CGPoint(x: x, y: box.maxY))
                        p.move(to: CGPoint(x: box.minX, y: y)); p.addLine(to: CGPoint(x: box.maxX, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
                .allowsHitTesting(false)
                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 1.5)
                    .frame(width: box.width, height: box.height)
                    .contentShape(Rectangle())
                    .offset(x: box.minX, y: box.minY)
                    .gesture(moveGesture(display: display, scale: scale))
                    .accessibilityLabel("Crop area")
                    .accessibilityHint("Drag to move what's kept.")
                ForEach(Corner.allCases, id: \.self) { corner in
                    handle
                        .offset(x: corner.point(in: box).x - 7, y: corner.point(in: box).y - 7)
                        .gesture(resizeGesture(corner, display: display, scale: scale))
                }
            }
        }
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color.white)
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.4), radius: 2)
            .contentShape(Rectangle().inset(by: -6))
    }

    enum Corner: CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight

        func point(in r: CGRect) -> CGPoint {
            switch self {
            case .topLeft: return CGPoint(x: r.minX, y: r.minY)
            case .topRight: return CGPoint(x: r.maxX, y: r.minY)
            case .bottomLeft: return CGPoint(x: r.minX, y: r.maxY)
            case .bottomRight: return CGPoint(x: r.maxX, y: r.maxY)
            }
        }
    }

    // MARK: Gestures

    private func currentCrop(_ display: CGSize) -> CGRect {
        (try? ResizeCropVideoTool.cropRect(display: display, options: decoded)) ?? CGRect(origin: .zero, size: display)
    }

    private func moveGesture(display: CGSize, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragStart ?? currentCrop(display)
                if dragStart == nil { dragStart = start }
                var r = start.offsetBy(dx: value.translation.width / scale, dy: value.translation.height / scale)
                r.origin.x = min(max(0, r.minX), display.width - r.width)
                r.origin.y = min(max(0, r.minY), display.height - r.height)
                apply(r, display: display)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func resizeGesture(_ corner: Corner, display: CGSize, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragStart ?? currentCrop(display)
                if dragStart == nil { dragStart = start }
                let dx = value.translation.width / scale, dy = value.translation.height / scale
                // The corner opposite the one being dragged stays put.
                let anchor: CGPoint
                var moving: CGPoint
                switch corner {
                case .topLeft: anchor = CGPoint(x: start.maxX, y: start.maxY); moving = CGPoint(x: start.minX + dx, y: start.minY + dy)
                case .topRight: anchor = CGPoint(x: start.minX, y: start.maxY); moving = CGPoint(x: start.maxX + dx, y: start.minY + dy)
                case .bottomLeft: anchor = CGPoint(x: start.maxX, y: start.minY); moving = CGPoint(x: start.minX + dx, y: start.maxY + dy)
                case .bottomRight: anchor = CGPoint(x: start.minX, y: start.minY); moving = CGPoint(x: start.maxX + dx, y: start.maxY + dy)
                }
                moving.x = min(max(0, moving.x), display.width)
                moving.y = min(max(0, moving.y), display.height)
                var w = max(abs(moving.x - anchor.x), display.width * 0.05)
                var h = max(abs(moving.y - anchor.y), display.height * 0.05)
                let o = decoded
                if o.aspect != .free {
                    // Keep the shape: size follows whichever way the corner moved further.
                    let ratio = start.width / max(1, start.height)
                    if w / ratio > h { h = w / ratio } else { w = h * ratio }
                    let roomX = moving.x < anchor.x ? anchor.x : display.width - anchor.x
                    let roomY = moving.y < anchor.y ? anchor.y : display.height - anchor.y
                    let fit = min(1, roomX / w, roomY / h)
                    w *= fit; h *= fit
                }
                let x = moving.x < anchor.x ? anchor.x - w : anchor.x
                let y = moving.y < anchor.y ? anchor.y - h : anchor.y
                apply(CGRect(x: x, y: y, width: w, height: h).intersection(CGRect(origin: .zero, size: display)), display: display)
            }
            .onEnded { _ in dragStart = nil }
    }

    /// Writes a box (display pixels) back as options: a free rectangle, or zoom + position for a shape.
    private func apply(_ r: CGRect, display: CGSize) {
        let o = decoded
        if o.aspect == .free {
            options.set("cropX", .double(Self.round(r.minX / display.width)))
            options.set("cropY", .double(Self.round(r.minY / display.height)))
            options.set("cropWidth", .double(Self.round(r.width / display.width)))
            options.set("cropHeight", .double(Self.round(r.height / display.height)))
            return
        }
        var largest = o
        largest.zoom = 1
        let full = (try? ResizeCropVideoTool.cropRect(display: display, options: largest)) ?? CGRect(origin: .zero, size: display)
        let zoom = min(1, max(0.05, r.width / max(1, full.width)))
        let spareX = display.width - r.width, spareY = display.height - r.height
        options.set("zoom", .double(Self.round(zoom)))
        options.set("focusX", .double(spareX > 0.5 ? Self.round(min(1, max(0, r.minX / spareX))) : 0.5))
        options.set("focusY", .double(spareY > 0.5 ? Self.round(min(1, max(0, r.minY / spareY))) : 0.5))
        // A shape uses zoom and position; a leftover free rectangle would only confuse AI apps reading the options.
        for key in ["cropX", "cropY", "cropWidth", "cropHeight"] { options.set(key, nil) }
    }

    private func centre() {
        if decoded.aspect == .free {
            for key in ["cropX", "cropY", "cropWidth", "cropHeight"] { options.set(key, nil) }
        } else {
            options.set("focusX", .double(0.5))
            options.set("focusY", .double(0.5))
        }
    }

    private static func round(_ v: CGFloat) -> Double { (Double(v) * 10_000).rounded() / 10_000 }

    // MARK: Loading

    private func loadFrame() async {
        guard let file else { load = .none; return }
        load = .loading
        do {
            let asset = AVURLAsset(url: file)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                load = .failed("This file has no picture.")
                return
            }
            let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
            let turned = CGRect(origin: .zero, size: natural).applying(transform).size
            let display = CGSize(width: abs(turned.width), height: abs(turned.height))
            let duration = try await asset.load(.duration).seconds
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1280, height: 1280)
            let at = CMTime(seconds: duration.isFinite && duration > 0 ? min(1, duration / 2) : 0, preferredTimescale: 600)
            let (image, _) = try await generator.image(at: at)
            guard !Task.isCancelled else { return }
            load = .ready(image, display)
        } catch {
            guard !Task.isCancelled else { return }
            load = .failed("Couldn't show a frame from this video. The crop still works when you run it.")
        }
    }
}
