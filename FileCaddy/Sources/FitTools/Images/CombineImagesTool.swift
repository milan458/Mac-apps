import CoreGraphics
import Foundation
import FitCore

/// Combine Images: places images side by side, stacked, or in a grid, in one PNG or JPG.
/// Handy for before and after shots and bug reports.
public struct CombineImagesTool: FileTool {
    public struct Options: ToolOptions {
        public enum Layout: String, Codable, Sendable, CaseIterable {
            /// In one row, left to right.
            case sideBySide
            /// In one column, top to bottom.
            case stacked
            /// Rows of `columns` images.
            case grid
        }

        public var layout: Layout = .sideBySide
        public var columns: Int = 2
        /// Gap between images and around the edge, in pixels.
        public var spacing: Int = 16
        /// "#RRGGBB", "white", "black" or "transparent" (PNG only).
        public var background: String = "#FFFFFF"
        /// Side by side: same height. Stacked: same width. Grid: same width. Larger images are
        /// scaled down to the smallest; nothing is enlarged.
        public var matchSize: Bool = true
        /// "given" (as added), "name" or "date".
        public var order: String = "given"
        public var format: ImageFormat = .png
        /// For JPG.
        public var quality: Double = 0.9
        /// 0 = keep; otherwise the result is scaled down so its longest side is at most this.
        public var maxLongEdge: Int = 0
        /// File name without extension. Empty = "<first image>-combined".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var beforeAfter = Options(); beforeAfter.layout = .sideBySide
            var stacked = Options(); stacked.layout = .stacked
            var grid = Options(); grid.layout = .grid; grid.columns = 3
            var web = Options(); web.layout = .sideBySide; web.format = .jpeg; web.maxLongEdge = 2400
            return [
                ToolPreset("Before and after", detail: "Side by side, same height", beforeAfter),
                ToolPreset("Stacked", detail: "Top to bottom, e.g. for bug reports", stacked),
                ToolPreset("Grid of 3", detail: "Three images a row", grid),
                ToolPreset("Small for sharing", detail: "JPG, at most 2400 px wide", web),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "combine-images", name: "Combine Images",
                       summary: "Put images side by side, stacked or in a grid, in one picture.",
                       categories: [.images], accepts: [.image], mode: .combine,
                       keywords: ["merge", "join", "stitch", "collage", "side by side", "before and after", "grid", "montage"],
                       pickerRank: 55)
    }

    /// Where each image goes (origin top-left) and the canvas size.
    struct Arrangement {
        var width: Int
        var height: Int
        var frames: [CGRect]
    }

    /// Lays out images of the given pixel sizes. Pure arithmetic, so it's easy to test.
    static func arrange(sizes: [(width: Int, height: Int)], options o: Options) -> Arrangement {
        let gap = Double(max(o.spacing, 0))
        var sizes = sizes.map { (w: Double(max($0.width, 1)), h: Double(max($0.height, 1))) }
        if o.matchSize {
            switch o.layout {
            case .sideBySide:
                let target = sizes.map { $0.h }.min() ?? 1
                sizes = sizes.map { (w: ($0.w * target / $0.h).rounded(), h: target) }
            case .stacked, .grid:
                let target = sizes.map { $0.w }.min() ?? 1
                sizes = sizes.map { (w: target, h: ($0.h * target / $0.w).rounded()) }
            }
        }
        var frames: [CGRect] = []
        var width = 0.0, height = 0.0
        switch o.layout {
        case .sideBySide:
            let rowH = sizes.map { $0.h }.max() ?? 0
            var x = gap
            for s in sizes {
                frames.append(CGRect(x: x, y: gap + ((rowH - s.h) / 2).rounded(.down), width: s.w, height: s.h))
                x += s.w + gap
            }
            width = x
            height = rowH + 2 * gap
        case .stacked:
            let colW = sizes.map { $0.w }.max() ?? 0
            var y = gap
            for s in sizes {
                frames.append(CGRect(x: gap + ((colW - s.w) / 2).rounded(.down), y: y, width: s.w, height: s.h))
                y += s.h + gap
            }
            width = colW + 2 * gap
            height = y
        case .grid:
            let cols = max(1, min(o.columns, sizes.count))
            let cellW = sizes.map { $0.w }.max() ?? 0
            let rows = (sizes.count + cols - 1) / cols
            var y = gap
            for r in 0..<rows {
                let row = Array(sizes[(r * cols)..<min(sizes.count, (r + 1) * cols)])
                let cellH = row.map { $0.h }.max() ?? 0
                for (c, s) in row.enumerated() {
                    let x = gap + Double(c) * (cellW + gap) + ((cellW - s.w) / 2).rounded(.down)
                    frames.append(CGRect(x: x, y: y + ((cellH - s.h) / 2).rounded(.down), width: s.w, height: s.h))
                }
                y += cellH + gap
            }
            width = gap + Double(cols) * (cellW + gap)
            height = y
        }
        return Arrangement(width: Int(width.rounded()), height: Int(height.rounded()), frames: frames)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard job.inputs.count >= 2 else {
            throw ToolSkip("Add two or more images to combine.")
        }
        let inputs = ImagesToPDFTool.ordered(job.inputs, by: o.order)
        var images: [LoadedImage] = []
        for (i, url) in inputs.enumerated() {
            try Task.checkCancellation()
            images.append(try ImageIOSupport.load(url))
            job.progress(Double(i + 1) / Double(inputs.count) * 0.5)
        }
        let layout = Self.arrange(sizes: images.map { (width: $0.width, height: $0.height) }, options: o)
        var scale = 1.0
        if o.maxLongEdge > 0 {
            scale = min(1, Double(o.maxLongEdge) / Double(max(layout.width, layout.height, 1)))
        }
        let cw = max(1, Int((Double(layout.width) * scale).rounded()))
        let ch = max(1, Int((Double(layout.height) * scale).rounded()))
        guard cw * ch <= 400_000_000 else {
            throw ToolFailure("The combined image would be too large (\(cw)×\(ch) px).",
                              suggestion: "Combine fewer images, turn on matching sizes, or set a longest side under Advanced.")
        }
        guard let ctx = ImageIOSupport.bitmapContext(width: cw, height: ch, like: images[0].image) else {
            throw ToolFailure("Not enough memory to combine these images.", suggestion: "Set a smaller longest side under Advanced.")
        }
        let background = ImageToolSupport.color(from: o.background)
        if let background {
            ctx.setFillColor(background)
            ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        }
        ctx.interpolationQuality = .high
        for (image, frame) in zip(images, layout.frames) {
            // Layout frames are top-left based; Core Graphics draws from the bottom-left.
            let s = CGFloat(scale)
            let f = CGRect(x: frame.minX * s, y: CGFloat(ch) - frame.maxY * s,
                           width: frame.width * s, height: frame.height * s)
            ctx.draw(image.image, in: f)
        }
        guard let combined = ctx.makeImage() else { throw ToolFailure("Couldn't combine these images.") }
        job.progress(0.8)

        let name = o.outputName.trimmingCharacters(in: .whitespaces)
        let fileName = name.isEmpty
            ? OutputNaming.fileName(for: inputs[0], suffix: "-combined", ext: o.format.fileExtension)
            : OutputNaming.sanitize(name) + "." + o.format.fileExtension
        let out = job.output(named: fileName)
        try ImageIOSupport.write(combined, to: out, format: o.format, quality: o.format.isLossy ? o.quality : nil,
                                 background: background)
        var notes: [String] = []
        if background == nil && !o.format.supportsAlpha {
            notes.append("\(o.format.title) has no transparency, so the background is white.")
        }
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes,
                           detail: "\(images.count) images · \(cw)×\(ch)")
    }
}
