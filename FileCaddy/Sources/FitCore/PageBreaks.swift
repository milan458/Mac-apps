import Foundation

/// Where to cut one long rendered page (a web page, a Markdown file, an ebook chapter) into
/// printed pages so no line of text, picture or table row is cut in half.
public enum PageBreaks {
    /// A stretch that shouldn't be split: a line of text, a picture, a table row, or a heading
    /// together with the start of what follows it. Measured from the top of the long page.
    public struct Span: Sendable, Equatable {
        public var top: Double
        public var bottom: Double
        public init(top: Double, bottom: Double) {
            self.top = top
            self.bottom = bottom
        }
    }

    /// Cut positions from 0 to `height`, each page at most `pageHeight` tall. A cut moves up to
    /// the top of a span it would split, unless that would leave the page less than `minFill` full;
    /// spans taller than a page are split anyway.
    public static func cuts(height: Double, pageHeight: Double, keep spans: [Span], minFill: Double = 0.6) -> [Double] {
        guard height > 0, pageHeight > 1 else { return [0, max(height, 0)] }
        let usable = spans.filter { $0.bottom - $0.top > 0.5 && $0.bottom - $0.top <= pageHeight }
            .sorted { $0.top < $1.top }
        var cuts: [Double] = [0]
        var start = 0.0
        let tolerance = 0.5
        while height - start > pageHeight + tolerance {
            let ideal = start + pageHeight
            let lowest = start + pageHeight * minFill
            var cut = ideal
            var moved = true
            while moved {
                moved = false
                for s in usable {
                    if s.top >= cut { break }
                    if s.top + tolerance < cut && s.bottom - tolerance > cut && s.top > start + tolerance {
                        cut = s.top
                        moved = true
                    }
                }
            }
            if cut < lowest { cut = ideal }
            cuts.append(cut)
            start = cut
            if cuts.count > 20_000 { break }
        }
        cuts.append(height)
        return cuts
    }
}
