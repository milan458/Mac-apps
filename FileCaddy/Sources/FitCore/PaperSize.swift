import Foundation

/// A rectangle in points with the origin at the bottom left, as in PDF.
public struct PageRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

/// Paper sizes in points (72 to the inch), typed sizes like "210 x 297 mm", and how one page
/// sits on another. Used by Change PDF Page Size, PDF Booklet & N-up and Batch Print.
public enum PaperSize {
    public struct Named: Sendable, Equatable {
        public let id: String
        public let name: String
        /// Portrait width and height in points.
        public let width: Double
        public let height: Double
    }

    public static let all: [Named] = [
        Named(id: "a3", name: "A3", width: 841.89, height: 1190.55),
        Named(id: "a4", name: "A4", width: 595.28, height: 841.89),
        Named(id: "a5", name: "A5", width: 419.53, height: 595.28),
        Named(id: "b5", name: "B5", width: 498.9, height: 708.66),
        Named(id: "letter", name: "Letter", width: 612, height: 792),
        Named(id: "legal", name: "Legal", width: 612, height: 1008),
        Named(id: "tabloid", name: "Tabloid", width: 792, height: 1224),
        Named(id: "executive", name: "Executive", width: 522, height: 756),
    ]

    public static func named(_ id: String) -> Named? {
        let key = id.trimmingCharacters(in: .whitespaces).lowercased()
        return all.first { $0.id == key || $0.name.lowercased() == key }
    }

    /// "A4" for a page that is A4 either way round (within 2 pt), else nil.
    public static func name(width: Double, height: Double) -> String? {
        let short = min(width, height), long = max(width, height)
        return all.first { abs($0.width - short) <= 2 && abs($0.height - long) <= 2 }?.name
    }

    /// "A4", "Letter", or "200 × 300 mm" for anything else.
    public static func describe(width: Double, height: Double) -> String {
        if let name = name(width: width, height: height) { return name }
        let mm = { (pt: Double) in Int((pt / 72 * 25.4).rounded()) }
        return "\(mm(width)) × \(mm(height)) mm"
    }

    /// Letter where it's the usual paper (the Americas mostly), A4 everywhere else.
    public static func defaultID(localeIdentifier: String = Locale.current.identifier) -> String {
        let parts = localeIdentifier.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == "@" })
        let region = parts.dropFirst().first { $0.count == 2 && $0.allSatisfy { $0.isUppercase } }.map(String.init) ?? ""
        let letter: Set<String> = ["US", "CA", "MX", "PH", "CL", "CO", "VE", "GT", "CR", "PA", "DO", "SV", "NI", "PR", "BZ"]
        return letter.contains(region) ? "letter" : "a4"
    }

    /// A paper name ("a4", "Letter") or a typed size: "210 x 297 mm", "8.5x11in", "21 × 29.7 cm",
    /// "612 x 792" (points). Returns width and height in points, as typed (not turned).
    public static func parse(_ text: String) throws -> (width: Double, height: Double) {
        let raw = text.trimmingCharacters(in: .whitespaces)
        if let named = named(raw) { return (named.width, named.height) }
        var t = raw.lowercased().replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: "*", with: "x")
        var unit = 1.0
        let units: [(String, Double)] = [("millimetres", 72 / 25.4), ("millimeters", 72 / 25.4), ("mm", 72 / 25.4),
                                         ("cm", 72 / 2.54), ("inches", 72), ("inch", 72), ("in", 72), ("\"", 72),
                                         ("points", 1), ("pt", 1)]
        for (suffix, factor) in units where t.hasSuffix(suffix) {
            unit = factor
            t = String(t.dropLast(suffix.count))
            break
        }
        let numbers = t.split(separator: "x").map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".") }
        guard numbers.count == 2, let w = Double(numbers[0]), let h = Double(numbers[1]) else {
            throw ToolFailure("“\(raw)” isn't a page size.", suggestion: "Pick a paper size, or type one like 210 x 297 mm or 8.5 x 11 in.")
        }
        let width = w * unit, height = h * unit
        guard width >= 72, height >= 72, width <= 14_400, height <= 14_400 else {
            throw ToolFailure("“\(raw)” is too small or too large for a PDF page.", suggestion: "Use a size between 1 inch (25 mm) and 200 inches on each side.")
        }
        return (width, height)
    }

    /// Turns `paper` to match `pageWidth`×`pageHeight`: landscape pages get landscape paper.
    public static func oriented(_ paper: (width: Double, height: Double), like pageWidth: Double, _ pageHeight: Double)
        -> (width: Double, height: Double) {
        let short = min(paper.width, paper.height), long = max(paper.width, paper.height)
        return pageWidth > pageHeight ? (long, short) : (short, long)
    }

    /// Where a `width`×`height` page goes inside `box`: "fit" scales it to fit whole, "fill" scales it
    /// to cover the box (edges are cut off), "actual" keeps its size. Always centred.
    /// `shrinkOnly` stops small pages being enlarged.
    public static func place(width: Double, height: Double, in box: PageRect, mode: String, shrinkOnly: Bool = false) -> PageRect {
        guard width > 0, height > 0, box.width > 0, box.height > 0 else { return box }
        var scale: Double
        switch mode.lowercased() {
        case "fill": scale = max(box.width / width, box.height / height)
        case "actual": scale = 1
        default: scale = min(box.width / width, box.height / height)
        }
        if shrinkOnly { scale = min(scale, 1) }
        let w = width * scale, h = height * scale
        return PageRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
    }
}
