import Foundation

/// Parses page lists the way people type them: "1-3, 7", "5-", "-3", "last", "4-last", "all".
/// Pages are 1-based, as shown in Preview.
public enum PageSelection {
    /// Each comma-separated part as a range ("1-3, 7" → [1...3, 7...7]). Order is kept.
    public static func ranges(_ text: String, pageCount: Int) throws -> [ClosedRange<Int>] {
        guard pageCount > 0 else { throw ToolFailure("This PDF has no pages.") }
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.isEmpty || trimmed == "all" { return [1...pageCount] }

        var result: [ClosedRange<Int>] = []
        for rawPart in trimmed.split(whereSeparator: { $0 == "," || $0 == ";" }) {
            let part = rawPart.trimmingCharacters(in: .whitespaces)
            if part.isEmpty { continue }
            let range: ClosedRange<Int>
            if let dash = part.firstIndex(where: { $0 == "-" || $0 == "–" || $0 == "—" }) {
                let a = part[..<dash].trimmingCharacters(in: .whitespaces)
                let b = part[part.index(after: dash)...].trimmingCharacters(in: .whitespaces)
                let start = a.isEmpty ? 1 : try page(a, pageCount: pageCount)
                let end = b.isEmpty ? pageCount : try page(b, pageCount: pageCount)
                guard start <= end else {
                    throw ToolFailure("“\(part)” runs backwards.", suggestion: "Write ranges low to high, like \(end)-\(start).")
                }
                range = start...end
            } else {
                let p = try page(part, pageCount: pageCount)
                range = p...p
            }
            result.append(range)
        }
        guard !result.isEmpty else { throw ToolFailure("No pages selected.", suggestion: "Type pages like 1-3, 7.") }
        return result
    }

    /// Flattened page numbers in the order given ("3, 1-2" → [3, 1, 2]).
    public static func pages(_ text: String, pageCount: Int) throws -> [Int] {
        try ranges(text, pageCount: pageCount).flatMap { Array($0) }
    }

    /// Consecutive chunks of `size` pages: every 2 pages of 5 → [1...2, 3...4, 5...5].
    public static func chunks(pageCount: Int, every size: Int) -> [ClosedRange<Int>] {
        guard pageCount > 0, size > 0 else { return [] }
        return stride(from: 1, through: pageCount, by: size).map { $0...min($0 + size - 1, pageCount) }
    }

    /// "1-3" or "7" for file names.
    public static func label(_ range: ClosedRange<Int>) -> String {
        range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)-\(range.upperBound)"
    }

    private static func page(_ token: String, pageCount: Int) throws -> Int {
        if token == "last" || token == "end" { return pageCount }
        guard let n = Int(token) else {
            throw ToolFailure("“\(token)” isn't a page number.", suggestion: "Type pages like 1-3, 7.")
        }
        guard n >= 1 && n <= pageCount else {
            throw ToolFailure("Page \(n) doesn't exist: this PDF has \(pageCount) page\(pageCount == 1 ? "" : "s").")
        }
        return n
    }
}
