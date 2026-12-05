import Foundation

/// An sRGB colour, 0–255 per channel, with the conversions Colour Picker & Palette shows.
public struct RGBColour: Sendable, Hashable {
    public var r: Int
    public var g: Int
    public var b: Int

    public init(r: Int, g: Int, b: Int) {
        self.r = min(255, max(0, r))
        self.g = min(255, max(0, g))
        self.b = min(255, max(0, b))
    }

    /// "#1E90FF".
    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }

    /// "rgb(30, 144, 255)".
    public var cssRGB: String { "rgb(\(r), \(g), \(b))" }

    /// Hue 0–360, saturation and lightness 0–100, rounded.
    public var hsl: (h: Int, s: Int, l: Int) {
        let (h, s, l) = hslExact
        return (Int(h.rounded()) % 360, Int((s * 100).rounded()), Int((l * 100).rounded()))
    }

    /// "hsl(210, 100%, 56%)".
    public var cssHSL: String {
        let v = hsl
        return "hsl(\(v.h), \(v.s)%, \(v.l)%)"
    }

    var hslExact: (Double, Double, Double) {
        let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
        let maxV = max(rf, gf, bf), minV = min(rf, gf, bf)
        let l = (maxV + minV) / 2
        let d = maxV - minV
        guard d > 1e-9 else { return (0, 0, l) }
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        if maxV == rf {
            h = (gf - bf) / d + (gf < bf ? 6 : 0)
        } else if maxV == gf {
            h = (bf - rf) / d + 2
        } else {
            h = (rf - gf) / d + 4
        }
        h *= 60
        return (h, s, l)
    }

    /// Hue 0–360, saturation and brightness 0–100 (what design apps call HSB).
    public var hsb: (h: Int, s: Int, b: Int) {
        let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
        let maxV = max(rf, gf, bf), minV = min(rf, gf, bf)
        let d = maxV - minV
        let s = maxV > 0 ? d / maxV : 0
        return (hsl.h, Int((s * 100).rounded()), Int((maxV * 100).rounded()))
    }

    /// Cyan, magenta, yellow, black 0–100 (a simple conversion, not a printer profile).
    public var cmyk: (c: Int, m: Int, y: Int, k: Int) {
        let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
        let k = 1 - max(rf, gf, bf)
        guard k < 1 else { return (0, 0, 0, 100) }
        func part(_ v: Double) -> Int { Int(((1 - v - k) / (1 - k) * 100).rounded()) }
        return (part(rf), part(gf), part(bf), Int((k * 100).rounded()))
    }

    /// From HSL (hue in degrees, saturation and lightness 0…1).
    public init(hue: Double, saturation: Double, lightness: Double) {
        let h = ((hue.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360) / 360
        let s = min(1, max(0, saturation)), l = min(1, max(0, lightness))
        guard s > 0 else {
            let v = Int((l * 255).rounded())
            self.init(r: v, g: v, b: v)
            return
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: Double) -> Int {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            let v: Double
            if t < 1.0 / 6 { v = p + (q - p) * 6 * t } else if t < 0.5 { v = q } else if t < 2.0 / 3 { v = p + (q - p) * (2.0 / 3 - t) * 6 } else { v = p }
            return Int((v * 255).rounded())
        }
        self.init(r: channel(h + 1.0 / 3), g: channel(h), b: channel(h - 1.0 / 3))
    }

    /// Reads "#1E90FF", "1e90ff", "#19F", "rgb(30, 144, 255)", "30, 144, 255", "hsl(210, 100%, 56%)"
    /// or a few common names ("white", "black", "red"…).
    public init?(parsing text: String) {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        if let named = Self.names[s] {
            self.init(r: named.r, g: named.g, b: named.b)
            return
        }
        func numbers(_ body: String) -> [Double] {
            body.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "% ")) }
                .compactMap { Double($0) }
        }
        if s.hasPrefix("rgb"), let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")"), open < close {
            let v = numbers(String(s[s.index(after: open)..<close]))
            guard v.count >= 3, v.prefix(3).allSatisfy({ (0...255).contains($0) }) else { return nil }
            self.init(r: Int(v[0].rounded()), g: Int(v[1].rounded()), b: Int(v[2].rounded()))
            return
        }
        if s.hasPrefix("hsl"), let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")"), open < close {
            let v = numbers(String(s[s.index(after: open)..<close]))
            guard v.count >= 3, (0...100).contains(v[1]), (0...100).contains(v[2]) else { return nil }
            self.init(hue: v[0], saturation: v[1] / 100, lightness: v[2] / 100)
            return
        }
        var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if hex.hasPrefix("0x") { hex = String(hex.dropFirst(2)) }
        if hex.count == 3 || hex.count == 6, hex.allSatisfy(\.isHexDigit) {
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard let v = UInt32(hex, radix: 16) else { return nil }
            self.init(r: Int((v >> 16) & 0xFF), g: Int((v >> 8) & 0xFF), b: Int(v & 0xFF))
            return
        }
        let v = numbers(s)
        if v.count == 3, v.allSatisfy({ (0...255).contains($0) && $0 == $0.rounded() }) {
            self.init(r: Int(v[0]), g: Int(v[1]), b: Int(v[2]))
            return
        }
        return nil
    }

    static let names: [String: RGBColour] = [
        "white": RGBColour(r: 255, g: 255, b: 255), "black": RGBColour(r: 0, g: 0, b: 0),
        "red": RGBColour(r: 255, g: 0, b: 0), "green": RGBColour(r: 0, g: 128, b: 0), "blue": RGBColour(r: 0, g: 0, b: 255),
        "yellow": RGBColour(r: 255, g: 255, b: 0), "orange": RGBColour(r: 255, g: 165, b: 0), "purple": RGBColour(r: 128, g: 0, b: 128),
        "grey": RGBColour(r: 128, g: 128, b: 128), "gray": RGBColour(r: 128, g: 128, b: 128),
    ]

    /// WCAG relative luminance, 0 (black) … 1 (white).
    public var luminance: Double {
        func lin(_ v: Int) -> Double {
            let c = Double(v) / 255
            return c <= 0.040_45 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio with another colour, 1…21.
    public func contrast(with other: RGBColour) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Black or white, whichever reads better on this colour.
    public var readableText: RGBColour {
        contrast(with: RGBColour(r: 0, g: 0, b: 0)) >= contrast(with: RGBColour(r: 255, g: 255, b: 255))
            ? RGBColour(r: 0, g: 0, b: 0) : RGBColour(r: 255, g: 255, b: 255)
    }

    /// CIE L*a*b* (D65), for measuring how different two colours look.
    public var lab: (l: Double, a: Double, b: Double) {
        func lin(_ v: Int) -> Double {
            let c = Double(v) / 255
            return c <= 0.040_45 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let rl = lin(r), gl = lin(g), bl = lin(b)
        let x = (0.412_456_4 * rl + 0.357_576_1 * gl + 0.180_437_5 * bl) / 0.950_47
        let y = 0.212_672_9 * rl + 0.715_152_2 * gl + 0.072_175_0 * bl
        let z = (0.019_333_9 * rl + 0.119_192_0 * gl + 0.950_304_1 * bl) / 1.088_83
        func f(_ t: Double) -> Double { t > 216.0 / 24_389 ? cbrt(t) : (24_389.0 / 27 * t + 16) / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// Every way the report writes one colour, one per line.
    public func describe() -> [String] {
        let v = hsb, c = cmyk
        return [
            "HEX: \(hex)",
            "RGB: \(cssRGB)",
            "HSL: \(cssHSL)",
            "HSB: \(v.h)°, \(v.s)%, \(v.b)%",
            "CMYK: \(c.c)%, \(c.m)%, \(c.y)%, \(c.k)%",
            String(format: "SwiftUI: Color(red: %.3f, green: %.3f, blue: %.3f)", Double(r) / 255, Double(g) / 255, Double(b) / 255),
            "Text on it: \(readableText.r == 0 ? "black" : "white") (contrast \(String(format: "%.1f", contrast(with: readableText))):1)",
        ]
    }
}

/// One colour of a palette and how much of the picture it covers.
public struct PaletteEntry: Sendable, Equatable {
    public var colour: RGBColour
    /// 0…1 of the pixels counted.
    public var share: Double

    public init(colour: RGBColour, share: Double) {
        self.colour = colour
        self.share = share
    }
}

/// Dominant colours by k-means in CIE Lab (so "different" means different to the eye), started
/// with k-means++ from a fixed seed so the same picture always gives the same palette.
public enum ColourPalette {
    /// `pixels` are the colours to group (transparent ones already left out). Returns up to `count`
    /// colours, most common first; fewer when the picture has fewer distinct colours.
    public static func dominant(_ pixels: [RGBColour], count: Int, iterations: Int = 24, seed: UInt64 = 0x9E37_79B9) -> [PaletteEntry] {
        guard !pixels.isEmpty, count > 0 else { return [] }
        // Identical pixels are grouped first: fewer points, and a flat picture can't make empty clusters.
        var weights: [RGBColour: Int] = [:]
        for p in pixels { weights[p, default: 0] += 1 }
        let distinct = weights.keys.sorted { ($0.r, $0.g, $0.b) < ($1.r, $1.g, $1.b) }
        let points = distinct.map { c -> (Double, Double, Double) in
            let v = c.lab
            return (v.l, v.a, v.b)
        }
        let w = distinct.map { Double(weights[$0] ?? 0) }
        let k = min(count, distinct.count)

        func distance(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
            let dl = a.0 - b.0, da = a.1 - b.1, db = a.2 - b.2
            return dl * dl + da * da + db * db
        }

        // k-means++ seeding with a small fixed random generator.
        var state = seed
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
        var centres: [(Double, Double, Double)] = []
        let heaviest = w.indices.max { w[$0] < w[$1] } ?? 0
        centres.append(points[heaviest])
        var nearest = points.map { distance($0, centres[0]) }
        while centres.count < k {
            var total = 0.0
            for i in points.indices { total += nearest[i] * w[i] }
            guard total > 0 else { break }
            var target = random() * total
            var pick = points.count - 1
            for i in points.indices {
                target -= nearest[i] * w[i]
                if target <= 0 {
                    pick = i
                    break
                }
            }
            centres.append(points[pick])
            for i in points.indices { nearest[i] = min(nearest[i], distance(points[i], points[pick])) }
        }

        var assignment = [Int](repeating: 0, count: points.count)
        for _ in 0..<max(1, iterations) {
            var changed = false
            for i in points.indices {
                var best = 0, bestD = Double.infinity
                for (c, centre) in centres.enumerated() {
                    let d = distance(points[i], centre)
                    if d < bestD {
                        bestD = d
                        best = c
                    }
                }
                if assignment[i] != best {
                    assignment[i] = best
                    changed = true
                }
            }
            var sums = [(Double, Double, Double, Double)](repeating: (0, 0, 0, 0), count: centres.count)
            for i in points.indices {
                let c = assignment[i]
                sums[c].0 += points[i].0 * w[i]
                sums[c].1 += points[i].1 * w[i]
                sums[c].2 += points[i].2 * w[i]
                sums[c].3 += w[i]
            }
            for c in centres.indices where sums[c].3 > 0 {
                centres[c] = (sums[c].0 / sums[c].3, sums[c].1 / sums[c].3, sums[c].2 / sums[c].3)
            }
            if !changed { break }
        }

        // Each cluster's colour is the weighted mean of its sRGB pixels (what the eye sees as its colour).
        var rgb = [(Double, Double, Double, Double)](repeating: (0, 0, 0, 0), count: centres.count)
        for i in points.indices {
            let c = assignment[i], colour = distinct[i]
            rgb[c].0 += Double(colour.r) * w[i]
            rgb[c].1 += Double(colour.g) * w[i]
            rgb[c].2 += Double(colour.b) * w[i]
            rgb[c].3 += w[i]
        }
        let all = w.reduce(0, +)
        var entries: [PaletteEntry] = []
        for c in rgb where c.3 > 0 {
            let colour = RGBColour(r: Int((c.0 / c.3).rounded()), g: Int((c.1 / c.3).rounded()), b: Int((c.2 / c.3).rounded()))
            entries.append(PaletteEntry(colour: colour, share: c.3 / all))
        }
        return entries.sorted { $0.share != $1.share ? $0.share > $1.share : $0.colour.hex < $1.colour.hex }
    }

    // MARK: Writing

    /// The report: one block per colour.
    public static func report(_ entries: [PaletteEntry], title: String) -> String {
        var lines = ["\(title): \(entries.count) colour\(entries.count == 1 ? "" : "s"), most used first", ""]
        for (i, e) in entries.enumerated() {
            lines.append("\(i + 1). \(e.colour.hex) · \(percent(e.share)) of the picture")
            lines += e.colour.describe().dropFirst().map { "   " + $0 }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    /// CSS custom properties: `--colour-1: #1E90FF; /* 34% · rgb(…) */`.
    public static func css(_ entries: [PaletteEntry], prefix: String = "colour") -> String {
        var lines = [":root {"]
        for (i, e) in entries.enumerated() {
            lines.append("  --\(prefix)-\(i + 1): \(e.colour.hex.lowercased()); /* \(percent(e.share)) · \(e.colour.cssRGB) */")
        }
        lines.append("}")
        return lines.joined(separator: "\n") + "\n"
    }

    /// A JSON array: hex, rgb, hsl and share for each colour.
    public static func json(_ entries: [PaletteEntry]) -> String {
        let items = entries.map { e -> String in
            let h = e.colour.hsl
            return "  {\"hex\": \"\(e.colour.hex)\", \"rgb\": [\(e.colour.r), \(e.colour.g), \(e.colour.b)], "
                + "\"hsl\": [\(h.h), \(h.s), \(h.l)], \"share\": \(String(format: "%.4f", e.share))}"
        }
        return "[\n" + items.joined(separator: ",\n") + "\n]\n"
    }

    public static func percent(_ share: Double) -> String {
        let p = share * 100
        return p < 1 ? String(format: "%.1f%%", p) : "\(Int(p.rounded()))%"
    }
}
