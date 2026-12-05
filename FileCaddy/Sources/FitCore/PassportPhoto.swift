import Foundation

/// Passport and visa photo rules by country, and the maths that places a face on the photo:
/// how big the head must be, where the eyes go, and how many photos fit on a print sheet.
/// Sizes come from each government's published rules (US State Department, HM Passport Office,
/// the EU's ICAO-based rules, Passport Seva and VFS for India, IRCC for Canada).
public enum PassportPhoto {
    public struct Spec: Sendable, Equatable {
        public let id: String
        public let name: String
        /// Photo size in millimetres.
        public let widthMM: Double
        public let heightMM: Double
        /// Head height, chin to the top of the head, in millimetres.
        public let headMinMM: Double
        public let headMaxMM: Double
        /// Eye line measured up from the bottom edge, when the rules give one.
        public let eyeMinMM: Double?
        public let eyeMaxMM: Double?
        /// Space above the head when the rules give no eye line.
        public let topMarginMM: Double
        /// "white" or "lightgrey": what the rules ask for (or accept best).
        public let background: String
        public let note: String

        public var headTargetMM: Double { (headMinMM + headMaxMM) / 2 }
        public var sizeText: String {
            if widthMM == 50.8 && heightMM == 50.8 { return "2 × 2 in (51 × 51 mm)" }
            return "\(Self.mm(widthMM)) × \(Self.mm(heightMM)) mm"
        }

        static func mm(_ v: Double) -> String {
            v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
        }

        /// Pixel size at `dpi`.
        public func pixels(dpi: Double) -> (width: Int, height: Int) {
            (Int((widthMM / 25.4 * dpi).rounded()), Int((heightMM / 25.4 * dpi).rounded()))
        }
    }

    public static let inch = 25.4

    public static let specs: [Spec] = [
        Spec(id: "us", name: "US passport", widthMM: 50.8, heightMM: 50.8, headMinMM: 25.4, headMaxMM: 34.9,
             eyeMinMM: 28.6, eyeMaxMM: 34.9, topMarginMM: 5, background: "white",
             note: "2 × 2 in, head 1 to 1⅜ in, eyes 1⅛ to 1⅜ in from the bottom, plain white background."),
        Spec(id: "uk", name: "UK passport", widthMM: 35, heightMM: 45, headMinMM: 29, headMaxMM: 34,
             eyeMinMM: nil, eyeMaxMM: nil, topMarginMM: 5, background: "lightgrey",
             note: "35 × 45 mm, head 29 to 34 mm, plain cream or light grey background."),
        Spec(id: "eu", name: "EU or Schengen visa", widthMM: 35, heightMM: 45, headMinMM: 32, headMaxMM: 36,
             eyeMinMM: nil, eyeMaxMM: nil, topMarginMM: 4, background: "white",
             note: "35 × 45 mm, head 32 to 36 mm (70–80% of the photo), plain light background."),
        Spec(id: "india", name: "India passport", widthMM: 35, heightMM: 45, headMinMM: 32, headMaxMM: 36,
             eyeMinMM: nil, eyeMaxMM: nil, topMarginMM: 4, background: "white",
             note: "35 × 45 mm, face about 80% of the photo, plain white background."),
        Spec(id: "india-visa", name: "India visa or OCI", widthMM: 50.8, heightMM: 50.8, headMinMM: 25.4, headMaxMM: 34.9,
             eyeMinMM: 28.6, eyeMaxMM: 34.9, topMarginMM: 5, background: "white",
             note: "2 × 2 in, head 1 to 1⅜ in, plain white background."),
        Spec(id: "canada", name: "Canada passport", widthMM: 50, heightMM: 70, headMinMM: 31, headMaxMM: 36,
             eyeMinMM: nil, eyeMaxMM: nil, topMarginMM: 12, background: "white",
             note: "50 × 70 mm, head 31 to 36 mm, plain white or light background."),
    ]

    public static func spec(_ id: String) -> Spec? {
        let key = id.trimmingCharacters(in: .whitespaces).lowercased()
        return specs.first { $0.id == key || $0.name.lowercased() == key }
    }

    /// Where the face is in the photo, in pixels from the top left (the photo upright).
    public struct Face: Sendable, Equatable {
        public var eyeY: Double
        public var chinY: Double
        /// Top of the head (hair included), when it could be measured.
        public var crownY: Double?
        public var centerX: Double

        public init(eyeY: Double, chinY: Double, crownY: Double? = nil, centerX: Double) {
            self.eyeY = eyeY
            self.chinY = chinY
            self.crownY = crownY
            self.centerX = centerX
        }

        /// The top of the head: the measured one, kept between 0.85 and 1.35 times the eye-to-chin
        /// distance above the eyes (big hair and hats don't count; a missed measurement falls back
        /// to the usual proportions, where the eyes sit about halfway down the head).
        public var headTopY: Double {
            let eyeToChin = max(chinY - eyeY, 1)
            let usual = eyeY - eyeToChin * 1.05
            guard let crown = crownY, crown < eyeY else { return usual }
            return min(max(crown, eyeY - eyeToChin * 1.35), eyeY - eyeToChin * 0.85)
        }

        public var headHeight: Double { chinY - headTopY }
    }

    /// How the source photo is scaled and moved onto the passport photo.
    public struct Placement: Sendable, Equatable {
        /// Output size in pixels.
        public var width: Int
        public var height: Int
        /// Source pixels are multiplied by `scale`, then moved by (offsetX, offsetY), top-left origin.
        public var scale: Double
        public var offsetX: Double
        public var offsetY: Double
        /// Head height and eye line on the result, in millimetres.
        public var headMM: Double
        public var eyeFromBottomMM: Double
        /// The source photo doesn't reach every edge of the result (the head is too close to an
        /// edge of the photo, or the shoulders are cut off): those areas get the plain background.
        public var uncoveredEdges: [String]
    }

    /// Scales the head to the middle of the allowed range, centres it, and sets its height: on the
    /// eye line when the rules give one, else with the usual space above the head.
    public static func place(_ face: Face, imageWidth: Int, imageHeight: Int, spec: Spec, dpi: Double) -> Placement {
        let px = spec.pixels(dpi: dpi)
        let perMM = dpi / inch
        let scale = spec.headTargetMM * perMM / max(face.headHeight, 1)
        let offsetX = Double(px.width) / 2 - face.centerX * scale
        var offsetY = spec.topMarginMM * perMM - face.headTopY * scale
        let heightMM = spec.heightMM
        func eyeFromBottom(_ oy: Double) -> Double { heightMM - (face.eyeY * scale + oy) / perMM }
        if let lo = spec.eyeMinMM, let hi = spec.eyeMaxMM {
            let target = (lo + hi) / 2
            // Eye line at the middle of its range, unless that leaves too little room above the head.
            let wanted = (heightMM - target) * perMM - face.eyeY * scale
            let minTop = 2 * perMM - face.headTopY * scale
            offsetY = max(wanted, minTop)
            if eyeFromBottom(offsetY) < lo { offsetY = (heightMM - lo) * perMM - face.eyeY * scale }
        }
        var uncovered: [String] = []
        let right = Double(imageWidth) * scale + offsetX
        let bottom = Double(imageHeight) * scale + offsetY
        if offsetX > 0.5 { uncovered.append("left") }
        if right < Double(px.width) - 0.5 { uncovered.append("right") }
        if offsetY > 0.5 { uncovered.append("top") }
        if bottom < Double(px.height) - 0.5 { uncovered.append("bottom") }
        return Placement(width: px.width, height: px.height, scale: scale, offsetX: offsetX, offsetY: offsetY,
                         headMM: face.headHeight * scale / perMM, eyeFromBottomMM: eyeFromBottom(offsetY),
                         uncoveredEdges: uncovered)
    }

    /// Where copies of a photo go on a print sheet: as many as fit with `gapMM` between them and
    /// `marginMM` around the edge, the sheet turned whichever way fits more. Rectangles are in
    /// millimetres from the sheet's top left, in the sheet's portrait orientation.
    public struct Sheet: Sendable, Equatable {
        public var widthMM: Double
        public var heightMM: Double
        public var photos: [(x: Double, y: Double)]
        public var photoWidthMM: Double
        public var photoHeightMM: Double

        public static func == (a: Sheet, b: Sheet) -> Bool {
            a.widthMM == b.widthMM && a.heightMM == b.heightMM && a.photoWidthMM == b.photoWidthMM
                && a.photoHeightMM == b.photoHeightMM && a.photos.map(\.x) == b.photos.map(\.x) && a.photos.map(\.y) == b.photos.map(\.y)
        }
    }

    public static let sheetSizes: [String: (width: Double, height: Double, name: String)] = [
        "4x6": (101.6, 152.4, "4 × 6 in"),
        "a4": (210, 297, "A4"),
        "letter": (215.9, 279.4, "Letter"),
    ]

    public static func sheet(photoWidthMM w: Double, photoHeightMM h: Double, sheetWidthMM sw: Double, sheetHeightMM sh: Double,
                             gapMM: Double = 3, marginMM: Double = 4) -> Sheet {
        func grid(_ width: Double, _ height: Double) -> (cols: Int, rows: Int) {
            let cols = max(0, Int(((width - 2 * marginMM + gapMM) / (w + gapMM)).rounded(.down)))
            let rows = max(0, Int(((height - 2 * marginMM + gapMM) / (h + gapMM)).rounded(.down)))
            return (cols, rows)
        }
        let portrait = grid(sw, sh)
        let landscape = grid(sh, sw)
        let useLandscape = landscape.cols * landscape.rows > portrait.cols * portrait.rows
        let (width, height) = useLandscape ? (sh, sw) : (sw, sh)
        let g = useLandscape ? landscape : portrait
        let blockW = Double(g.cols) * w + Double(max(g.cols - 1, 0)) * gapMM
        let blockH = Double(g.rows) * h + Double(max(g.rows - 1, 0)) * gapMM
        let x0 = (width - blockW) / 2, y0 = (height - blockH) / 2
        var photos: [(x: Double, y: Double)] = []
        for r in 0..<g.rows {
            for c in 0..<g.cols {
                photos.append((x0 + Double(c) * (w + gapMM), y0 + Double(r) * (h + gapMM)))
            }
        }
        return Sheet(widthMM: width, heightMM: height, photos: photos, photoWidthMM: w, photoHeightMM: h)
    }
}
