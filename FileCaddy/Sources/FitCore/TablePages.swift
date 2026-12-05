import Foundation

/// Laying a spreadsheet out on paper (Excel to PDF without Numbers): how wide each column is and
/// which rows go on which page, with the header row repeated on every page.
public enum TablePages {
    /// Column widths that fit `available` points. Narrow columns keep their natural width; the
    /// wide ones share what's left equally (their text wraps). No column gets less than `minimum`.
    public static func columnWidths(natural: [Double], available: Double, minimum: Double = 24) -> [Double] {
        guard !natural.isEmpty else { return [] }
        let wanted = natural.map { max($0, minimum) }
        if wanted.reduce(0, +) <= available { return wanted }
        var widths = [Double](repeating: 0, count: wanted.count)
        var remaining = available
        var open = Array(wanted.indices).sorted { wanted[$0] < wanted[$1] }
        while !open.isEmpty {
            let share = remaining / Double(open.count)
            if wanted[open[0]] <= share {
                let i = open.removeFirst()
                widths[i] = wanted[i]
                remaining -= wanted[i]
            } else {
                for i in open { widths[i] = max(minimum, share) }
                open = []
            }
        }
        return widths
    }

    /// Whether the table reads better on a landscape page: many columns that don't fit upright.
    public static func prefersLandscape(natural: [Double], portraitWidth: Double) -> Bool {
        natural.count >= 5 && natural.reduce(0, +) > portraitWidth * 1.1
    }

    /// Rows for each page: as many as fit under the header, at least one per page.
    public static func pages(rowHeights: [Double], headerHeight: Double, available: Double) -> [Range<Int>] {
        var pages: [Range<Int>] = []
        var start = 0
        var used = headerHeight
        for (i, h) in rowHeights.enumerated() {
            if i > start, used + h > available {
                pages.append(start..<i)
                start = i
                used = headerHeight
            }
            used += h
        }
        if start < rowHeights.count || pages.isEmpty { pages.append(start..<rowHeights.count) }
        return pages
    }
}
