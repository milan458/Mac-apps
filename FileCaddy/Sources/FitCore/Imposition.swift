import Foundation

/// Page order and layout for printing: fronts and backs scanned separately, folded booklets and
/// several pages on one sheet. Pure arithmetic, so it's tested on Linux too.
public enum Imposition {
    // MARK: Odd & even pages

    /// A page of one of the inputs: `file` 0 is the fronts, 1 the backs. `index` is 0-based.
    public struct PageRef: Equatable, Sendable {
        public let file: Int
        public let index: Int
        public init(file: Int, index: Int) {
            self.file = file
            self.index = index
        }
    }

    /// Fronts and backs in reading order: front 1, back 1, front 2, back 2… With `reverseBacks`,
    /// the backs were scanned by turning the whole stack over, so they come last page first.
    /// A last front without a back (an odd page count) is allowed.
    public static func interleave(fronts: Int, backs: Int, reverseBacks: Bool) throws -> [PageRef] {
        guard fronts > 0 else { throw ToolFailure("The fronts have no pages.") }
        guard backs > 0 else {
            throw ToolFailure("There are no backs to put between the fronts.",
                              suggestion: "Add the PDF of the backs as the second file, or one PDF with the fronts followed by the backs.")
        }
        guard backs == fronts || backs == fronts - 1 else {
            throw ToolFailure("The fronts have \(fronts) page\(fronts == 1 ? "" : "s") but the backs have \(backs).",
                              suggestion: "Both scans should have the same number of pages (the backs can be one short). Check no sheet was skipped or fed twice.")
        }
        var order: [PageRef] = []
        for i in 0..<fronts {
            order.append(PageRef(file: 0, index: i))
            guard i < backs else { continue }
            order.append(PageRef(file: 1, index: reverseBacks ? backs - 1 - i : i))
        }
        return order
    }

    /// One PDF holding all the fronts and then all the backs: how many of each.
    public static func halves(pageCount: Int) throws -> (fronts: Int, backs: Int) {
        guard pageCount >= 2 else {
            throw ToolFailure("This PDF has only \(pageCount) page.",
                              suggestion: "Add two PDFs (fronts, then backs), or one PDF with the fronts followed by the backs.")
        }
        let fronts = (pageCount + 1) / 2
        return (fronts, pageCount - fronts)
    }

    // MARK: Booklets

    /// One printed side of a booklet sheet: the page on its left and right half (0-based), nil for blank.
    public struct Spread: Equatable, Sendable {
        public let left: Int?
        public let right: Int?
        public init(left: Int?, right: Int?) {
            self.left = left
            self.right = right
        }
    }

    /// Sides to print double-sided and fold in half: front of sheet 1, back of sheet 1, front of
    /// sheet 2… The page count is padded with blanks to a multiple of 4. `rightToLeft` is for
    /// booklets bound on the right (Arabic, Hebrew, Japanese).
    public static func booklet(pageCount: Int, rightToLeft: Bool = false) -> [Spread] {
        guard pageCount > 0 else { return [] }
        let total = ((pageCount + 3) / 4) * 4
        func page(_ i: Int) -> Int? { i < pageCount ? i : nil }
        var sides: [Spread] = []
        for sheet in 0..<(total / 4) {
            let outer = total - 1 - 2 * sheet, inner = 2 * sheet
            let front = (left: page(outer), right: page(inner))
            let back = (left: page(inner + 1), right: page(outer - 1))
            for side in [front, back] {
                sides.append(rightToLeft ? Spread(left: side.right, right: side.left) : Spread(left: side.left, right: side.right))
            }
        }
        return sides
    }

    // MARK: Several pages per sheet

    public struct Grid: Equatable, Sendable {
        public let columns: Int
        public let rows: Int
        /// The sheet is turned landscape.
        public let landscape: Bool
        public init(columns: Int, rows: Int, landscape: Bool) {
            self.columns = columns
            self.rows = rows
            self.landscape = landscape
        }
    }

    /// The columns × rows and sheet orientation that show `perSheet` pages of `page` size largest
    /// on `sheet` (any orientation), with `margin` around the edge and `gap` between pages.
    public static func grid(perSheet: Int, page: (width: Double, height: Double), sheet: (width: Double, height: Double),
                            margin: Double, gap: Double) -> Grid {
        let n = max(1, perSheet)
        let short = min(sheet.width, sheet.height), long = max(sheet.width, sheet.height)
        var best = Grid(columns: n, rows: 1, landscape: true)
        var bestScale = -1.0
        var bestBalance = Int.max
        for columns in 1...n where n % columns == 0 {
            let rows = n / columns
            for landscape in [false, true] {
                let w = landscape ? long : short, h = landscape ? short : long
                let cellW = (w - 2 * margin - Double(columns - 1) * gap) / Double(columns)
                let cellH = (h - 2 * margin - Double(rows - 1) * gap) / Double(rows)
                guard cellW > 0, cellH > 0 else { continue }
                let scale = min(cellW / page.width, cellH / page.height)
                let balance = abs(columns - rows)
                if scale > bestScale * 1.001 || (abs(scale - bestScale) <= bestScale * 0.001 && balance < bestBalance) {
                    best = Grid(columns: columns, rows: rows, landscape: landscape)
                    bestScale = scale
                    bestBalance = balance
                }
            }
        }
        return best
    }

    /// The cell for each position on a sheet of `width`×`height`, in reading order: across the
    /// top row first ("across"), or down the first column first ("down"). Origin bottom-left.
    public static func cells(_ grid: Grid, width: Double, height: Double, margin: Double, gap: Double,
                             order: String = "across") -> [PageRect] {
        let cellW = (width - 2 * margin - Double(grid.columns - 1) * gap) / Double(grid.columns)
        let cellH = (height - 2 * margin - Double(grid.rows - 1) * gap) / Double(grid.rows)
        let count = grid.columns * grid.rows
        return (0..<count).map { i in
            let down = order.lowercased() == "down"
            let column = down ? i / grid.rows : i % grid.columns
            let row = down ? i % grid.rows : i / grid.columns
            let x = margin + Double(column) * (cellW + gap)
            let y = height - margin - Double(row + 1) * cellH - Double(row) * gap
            return PageRect(x: x, y: y, width: cellW, height: cellH)
        }
    }
}
