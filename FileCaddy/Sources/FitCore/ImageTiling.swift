import Foundation

/// The maths behind Split Image: cutting a picture into a grid of tiles (an Instagram grid,
/// a carousel), and into pages to print it large across several sheets of paper.
public enum ImageTiling {
    /// A rectangle in pixels from the top left.
    public struct PixelRect: Sendable, Equatable {
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int

        public init(x: Int, y: Int, width: Int, height: Int) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public struct Tile: Sendable, Equatable {
        /// 1-based row and column, top left first.
        public var row: Int
        public var column: Int
        /// Order to post them in: on Instagram the last post shows first (top left), so the
        /// bottom-right tile is posted first.
        public var postOrder: Int
        public var rect: PixelRect
    }

    /// Tile shapes for a grid. "any" divides the picture as it is; the others first crop it
    /// around the centre so every tile has that shape.
    public static func tileAspect(_ shape: String) -> Double? {
        switch shape.lowercased() {
        case "square", "1:1": return 1
        case "portrait", "4:5": return 4.0 / 5.0
        case "3:4": return 3.0 / 4.0
        default: return nil
        }
    }

    /// The centred crop of a `width`×`height` picture whose tiles, `rows`×`columns` of them, each
    /// have `aspect` (width / height). The whole picture when `aspect` is nil.
    public static func crop(width: Int, height: Int, rows: Int, columns: Int, aspect: Double?) -> PixelRect {
        guard let aspect, rows > 0, columns > 0 else { return PixelRect(x: 0, y: 0, width: width, height: height) }
        let target = aspect * Double(columns) / Double(rows)
        let current = Double(width) / Double(height)
        if current > target {
            let w = min(width, max(1, Int((Double(height) * target).rounded())))
            return PixelRect(x: (width - w) / 2, y: 0, width: w, height: height)
        } else {
            let h = min(height, max(1, Int((Double(width) / target).rounded())))
            return PixelRect(x: 0, y: (height - h) / 2, width: width, height: h)
        }
    }

    /// The tiles of `area`, `rows`×`columns`, edge to edge with no pixel lost or repeated: when the
    /// size doesn't divide evenly the first tiles are a pixel bigger.
    public static func grid(_ area: PixelRect, rows: Int, columns: Int) -> [Tile] {
        guard rows > 0, columns > 0 else { return [] }
        func cuts(_ length: Int, _ parts: Int) -> [Int] {
            (0...parts).map { Int((Double(length) * Double($0) / Double(parts)).rounded()) }
        }
        let xs = cuts(area.width, columns), ys = cuts(area.height, rows)
        var tiles: [Tile] = []
        let total = rows * columns
        for r in 0..<rows {
            for c in 0..<columns {
                let reading = r * columns + c
                tiles.append(Tile(row: r + 1, column: c + 1, postOrder: total - reading,
                                  rect: PixelRect(x: area.x + xs[c], y: area.y + ys[r], width: xs[c + 1] - xs[c], height: ys[r + 1] - ys[r])))
            }
        }
        return tiles
    }

    /// One printed page of a poster.
    public struct PosterPage: Sendable, Equatable {
        public var row: Int
        public var column: Int
        /// "A1", "A2", "B1"…: row letter and column number, printed on the page so the sheets
        /// can be laid out in order.
        public var label: String
        /// The part of the picture on this page, in picture pixels (may run past the picture's
        /// edge on the last row or column: that part is left blank).
        public var source: (x: Double, y: Double, width: Double, height: Double)
        /// Where it's drawn on the page, in points from the page's top left.
        public var destination: (x: Double, y: Double, width: Double, height: Double)

        public static func == (a: PosterPage, b: PosterPage) -> Bool {
            a.row == b.row && a.column == b.column && a.label == b.label
                && a.source == b.source && a.destination == b.destination
        }
    }

    public struct Poster: Sendable, Equatable {
        /// Paper size in points, turned to suit the picture.
        public var pageWidth: Double
        public var pageHeight: Double
        public var across: Int
        public var down: Int
        /// The finished poster's size in millimetres, overlaps taken off.
        public var widthMM: Double
        public var heightMM: Double
        public var pages: [PosterPage]
    }

    /// Splits a picture into pages to print `across` pages wide. Each page keeps `marginMM` blank
    /// at its edges (printers can't print there) and repeats `overlapMM` of its neighbour, so the
    /// sheets can be trimmed and glued without a gap. Paper is turned landscape for wide pictures.
    public static func poster(imageWidth: Int, imageHeight: Int, paperWidth: Double, paperHeight: Double,
                              across: Int, marginMM: Double, overlapMM: Double) -> Poster {
        let mm = 72 / 25.4
        let landscape = imageWidth > imageHeight
        let pw = landscape ? max(paperWidth, paperHeight) : min(paperWidth, paperHeight)
        let ph = landscape ? min(paperWidth, paperHeight) : max(paperWidth, paperHeight)
        let margin = marginMM * mm
        let printW = pw - 2 * margin, printH = ph - 2 * margin
        let overlap = min(overlapMM * mm, printW * 0.4, printH * 0.4)
        let n = max(1, across)
        let posterW = Double(n) * printW - Double(n - 1) * overlap
        let scale = posterW / Double(max(imageWidth, 1))   // points per picture pixel
        let posterH = Double(imageHeight) * scale
        let stepX = printW - overlap, stepY = printH - overlap
        let down = max(1, Int((max(posterH - overlap, 0) / stepY - 1e-9).rounded(.up)))
        var pages: [PosterPage] = []
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for r in 0..<down {
            for c in 0..<n {
                let px = Double(c) * stepX, py = Double(r) * stepY
                let w = min(printW, posterW - px), h = min(printH, posterH - py)
                guard w > 0.5, h > 0.5 else { continue }
                let rowName = r < letters.count ? String(letters[r]) : "R\(r + 1)-"
                pages.append(PosterPage(row: r + 1, column: c + 1, label: "\(rowName)\(c + 1)",
                                        source: (px / scale, py / scale, w / scale, h / scale),
                                        destination: (margin, margin, w, h)))
            }
        }
        return Poster(pageWidth: pw, pageHeight: ph, across: n, down: down, widthMM: posterW / mm, heightMM: posterH / mm, pages: pages)
    }
}
