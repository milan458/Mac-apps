import Foundation

/// Writes PowerPoint (.pptx) files: one slide per page, each with a picture as its background and
/// optional text boxes placed on top. Our own writer on `PackageZipWriter`, with the smallest set
/// of parts PowerPoint, Keynote and Google Slides all open (theme, master, one layout, slides).
public enum PPTXWriter {
    /// A run of text in one style.
    public struct Run: Sendable, Equatable {
        public var text: String
        public var bold: Bool
        public var italic: Bool
        /// Size in points.
        public var size: Double
        /// "RRGGBB", or nil for black.
        public var color: String?
        /// A font family name ("Helvetica"), or nil for the theme's font.
        public var font: String?

        public init(_ text: String, size: Double, bold: Bool = false, italic: Bool = false, color: String? = nil, font: String? = nil) {
            self.text = text
            self.size = size
            self.bold = bold
            self.italic = italic
            self.color = color
            self.font = font
        }
    }

    /// One line of text on a page, in points from the page's top left.
    public struct Line: Sendable, Equatable {
        public var runs: [Run]
        public var x: Double
        public var top: Double
        public var width: Double
        public var height: Double

        public init(runs: [Run], x: Double, top: Double, width: Double, height: Double) {
            self.runs = runs
            self.x = x
            self.top = top
            self.width = width
            self.height = height
        }

        public var text: String { runs.map(\.text).joined() }
        public var size: Double { runs.max { $0.text.count < $1.text.count }?.size ?? 12 }
        public var bottom: Double { top + height }
    }

    /// A text box: lines that read as one block, kept on their own lines as in the PDF.
    public struct TextBox: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var lines: [[Run]]
        /// Distance from one line to the next, in points (nil for one line).
        public var lineSpacing: Double?
    }

    public struct Slide: Sendable {
        /// The page as a picture, filling the slide; nil for a blank slide.
        public var picture: Data?
        /// "png" or "jpeg".
        public var pictureType: String
        public var textBoxes: [TextBox]

        public init(picture: Data?, pictureType: String = "png", textBoxes: [TextBox] = []) {
            self.picture = picture
            self.pictureType = pictureType
            self.textBoxes = textBoxes
        }
    }

    /// Groups a page's lines into text boxes: a line joins the box above when it starts at about
    /// the same left edge, has about the same size, and sits right under it.
    public static func textBoxes(_ lines: [Line]) -> [TextBox] {
        var groups: [[Line]] = []
        for line in lines where !line.text.trimmingCharacters(in: .whitespaces).isEmpty {
            if let last = groups.last?.last {
                let size = max(line.size, 1)
                let gap = line.top - last.bottom
                if abs(line.size - last.size) <= size * 0.15, gap > -size * 0.3, gap < size * 0.8,
                   abs(line.x - last.x) < size * 1.5 {
                    groups[groups.count - 1].append(line)
                    continue
                }
            }
            groups.append([line])
        }
        return groups.map { g in
            let x = g.map(\.x).min()!, right = g.map { $0.x + $0.width }.max()!
            let top = g.map(\.top).min()!, bottom = g.map(\.bottom).max()!
            var spacing: Double?
            if g.count > 1 { spacing = (g.last!.top - g.first!.top) / Double(g.count - 1) }
            // A little extra width so a font that sets slightly wider doesn't wrap or spill.
            return TextBox(x: x, y: top, width: (right - x) * 1.04 + 2, height: bottom - top, lines: g.map(\.runs), lineSpacing: spacing)
        }
    }

    static let emuPerPoint = 12_700.0
    /// PowerPoint accepts slides from 1 to 56 inches on a side.
    static let minSide = 72.0, maxSide = 56 * 72.0

    /// The slide size used for a page `width`×`height` points: the page's own size, scaled
    /// to fit PowerPoint's limits, and the scale applied.
    public static func slideSize(width: Double, height: Double) -> (width: Double, height: Double, scale: Double) {
        var scale = 1.0
        if max(width, height) > maxSide { scale = maxSide / max(width, height) }
        if min(width, height) * scale < minSide { scale = minSide / min(width, height) }
        return (width * scale, height * scale, scale)
    }

    /// The .pptx file. `width` and `height` are the slide size in points (from `slideSize`), and
    /// every slide shares it; text boxes are in those points too.
    public static func write(_ slides: [Slide], width: Double, height: Double, title: String = "", date: Date = Date()) throws -> Data {
        guard !slides.isEmpty else { throw ToolFailure("There are no pages to make slides from.") }
        let cx = emu(width), cy = emu(height)
        var zip = PackageZipWriter()
        var types = header + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        types += "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
        types += "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        types += "<Default Extension=\"png\" ContentType=\"image/png\"/>"
        types += "<Default Extension=\"jpeg\" ContentType=\"image/jpeg\"/>"
        types += override("/ppt/presentation.xml", "presentationml.presentation.main+xml")
        types += override("/ppt/slideMasters/slideMaster1.xml", "presentationml.slideMaster+xml")
        types += override("/ppt/slideLayouts/slideLayout1.xml", "presentationml.slideLayout+xml")
        types += override("/ppt/theme/theme1.xml", "theme+xml")
        types += override("/ppt/presProps.xml", "presentationml.presProps+xml")
        types += override("/ppt/viewProps.xml", "presentationml.viewProps+xml")
        types += override("/ppt/tableStyles.xml", "presentationml.tableStyles+xml")
        for i in slides.indices { types += override("/ppt/slides/slide\(i + 1).xml", "presentationml.slide+xml") }
        types += "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>"
        types += override("/docProps/app.xml", "extended-properties+xml")
        types += "</Types>"
        try zip.add("[Content_Types].xml", data: Data(types.utf8), date: date)

        try zip.add("_rels/.rels", data: rels([
            ("rId1", "officeDocument", "ppt/presentation.xml"),
            ("rId2", "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties", "docProps/core.xml"),
            ("rId3", "extended-properties", "docProps/app.xml"),
        ]), date: date)
        let stamp = ISO8601DateFormatter().string(from: date)
        try zip.add("docProps/core.xml", data: Data((header
            + "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" "
            + "xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" "
            + "xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">"
            + "<dc:title>\(PackageXML.escape(title))</dc:title><dc:creator>FileCaddy</dc:creator>"
            + "<dcterms:created xsi:type=\"dcterms:W3CDTF\">\(stamp)</dcterms:created>"
            + "<dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(stamp)</dcterms:modified></cp:coreProperties>").utf8), date: date)
        try zip.add("docProps/app.xml", data: Data((header
            + "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\">"
            + "<Application>FileCaddy</Application><Slides>\(slides.count)</Slides></Properties>").utf8), date: date)

        var pres = header + "<p:presentation \(ns) saveSubsetFonts=\"1\">"
        pres += "<p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rId1\"/></p:sldMasterIdLst><p:sldIdLst>"
        for i in slides.indices { pres += "<p:sldId id=\"\(256 + i)\" r:id=\"rId\(i + 2)\"/>" }
        pres += "</p:sldIdLst><p:sldSz cx=\"\(cx)\" cy=\"\(cy)\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/>"
        pres += "<p:defaultTextStyle><a:defPPr><a:defRPr lang=\"en-US\"/></a:defPPr></p:defaultTextStyle></p:presentation>"
        try zip.add("ppt/presentation.xml", data: Data(pres.utf8), date: date)
        var presRels: [(String, String, String)] = [("rId1", "slideMaster", "slideMasters/slideMaster1.xml")]
        for i in slides.indices { presRels.append(("rId\(i + 2)", "slide", "slides/slide\(i + 1).xml")) }
        let n = slides.count
        presRels += [("rId\(n + 2)", "theme", "theme/theme1.xml"), ("rId\(n + 3)", "presProps", "presProps.xml"),
                     ("rId\(n + 4)", "viewProps", "viewProps.xml"), ("rId\(n + 5)", "tableStyles", "tableStyles.xml")]
        try zip.add("ppt/_rels/presentation.xml.rels", data: rels(presRels), date: date)
        try zip.add("ppt/presProps.xml", data: Data((header + "<p:presentationPr \(ns)/>").utf8), date: date)
        try zip.add("ppt/viewProps.xml", data: Data((header + "<p:viewPr \(ns)><p:normalViewPr/><p:slideViewPr><p:cSldViewPr><p:cViewPr><p:scale><a:sx n=\"100\" d=\"100\"/><a:sy n=\"100\" d=\"100\"/></p:scale><p:origin x=\"0\" y=\"0\"/></p:cViewPr></p:cSldViewPr></p:slideViewPr><p:gridSpacing cx=\"76200\" cy=\"76200\"/></p:viewPr>").utf8), date: date)
        try zip.add("ppt/tableStyles.xml", data: Data((header + "<a:tblStyleLst xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" def=\"{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}\"/>").utf8), date: date)
        try zip.add("ppt/theme/theme1.xml", data: Data(theme.utf8), date: date)
        try zip.add("ppt/slideMasters/slideMaster1.xml", data: Data(master.utf8), date: date)
        try zip.add("ppt/slideMasters/_rels/slideMaster1.xml.rels", data: rels([
            ("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId2", "theme", "../theme/theme1.xml"),
        ]), date: date)
        try zip.add("ppt/slideLayouts/slideLayout1.xml", data: Data(layout.utf8), date: date)
        try zip.add("ppt/slideLayouts/_rels/slideLayout1.xml.rels", data: rels([("rId1", "slideMaster", "../slideMasters/slideMaster1.xml")]), date: date)

        for (i, slide) in slides.enumerated() {
            var slideRels: [(String, String, String)] = [("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml")]
            if let picture = slide.picture {
                let ext = slide.pictureType == "jpeg" || slide.pictureType == "jpg" ? "jpeg" : "png"
                let name = "image\(i + 1).\(ext)"
                // Pictures are already compressed: storing them is faster and barely bigger.
                try zip.add("ppt/media/\(name)", data: picture, compress: false, date: date)
                slideRels.append(("rId2", "image", "../media/\(name)"))
            }
            try zip.add("ppt/slides/slide\(i + 1).xml", data: Data(slideXML(slide, cx: cx, cy: cy).utf8), date: date)
            try zip.add("ppt/slides/_rels/slide\(i + 1).xml.rels", data: rels(slideRels), date: date)
        }
        return zip.finish()
    }

    // MARK: Parts

    static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    static let ns = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" "
        + "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" "
        + "xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\""

    static func emu(_ points: Double) -> Int { Int((points * emuPerPoint).rounded()) }

    static func override(_ part: String, _ type: String) -> String {
        "<Override PartName=\"\(part)\" ContentType=\"application/vnd.openxmlformats-officedocument.\(type)\"/>"
    }

    static func rels(_ list: [(String, String, String)]) -> Data {
        var x = header + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        for (id, kind, target) in list {
            let type = kind.hasPrefix("http") ? kind : "http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(kind)"
            x += "<Relationship Id=\"\(id)\" Type=\"\(type)\" Target=\"\(PackageXML.escape(target))\"/>"
        }
        return Data((x + "</Relationships>").utf8)
    }

    static func slideXML(_ slide: Slide, cx: Int, cy: Int) -> String {
        var x = header + "<p:sld \(ns)><p:cSld>"
        if slide.picture != nil {
            x += "<p:bg><p:bgPr><a:blipFill dpi=\"0\" rotWithShape=\"1\"><a:blip r:embed=\"rId2\"/><a:srcRect/><a:stretch><a:fillRect/></a:stretch></a:blipFill><a:effectLst/></p:bgPr></p:bg>"
        }
        x += "<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>"
        x += "<p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>"
        for (k, box) in slide.textBoxes.enumerated() {
            let bx = max(0, emu(box.x)), by = max(0, emu(box.y))
            let bw = max(1, min(emu(box.width), cx * 2)), bh = max(1, emu(box.height))
            x += "<p:sp><p:nvSpPr><p:cNvPr id=\"\(k + 2)\" name=\"Text \(k + 1)\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr>"
            x += "<p:spPr><a:xfrm><a:off x=\"\(bx)\" y=\"\(by)\"/><a:ext cx=\"\(bw)\" cy=\"\(bh)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>"
            x += "<p:txBody><a:bodyPr wrap=\"none\" lIns=\"0\" tIns=\"0\" rIns=\"0\" bIns=\"0\" rtlCol=\"0\" anchor=\"t\"><a:noAutofit/></a:bodyPr><a:lstStyle/>"
            for runs in box.lines {
                x += "<a:p>"
                if let spacing = box.lineSpacing {
                    x += "<a:pPr><a:lnSpc><a:spcPts val=\"\(Int((spacing * 100).rounded()))\"/></a:lnSpc></a:pPr>"
                }
                for run in runs where !run.text.isEmpty {
                    x += "<a:r>" + runProperties(run, tag: "a:rPr") + "<a:t>\(xmlText(run.text))</a:t></a:r>"
                }
                if let last = runs.last { x += runProperties(last, tag: "a:endParaRPr") }
                x += "</a:p>"
            }
            x += "</p:txBody></p:sp>"
        }
        x += "</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"
        return x
    }

    static func runProperties(_ run: Run, tag: String) -> String {
        let size = Int((min(max(run.size, 1), 4000) * 100).rounded())
        var x = "<\(tag) lang=\"en-US\" sz=\"\(size)\"" + (run.bold ? " b=\"1\"" : "") + (run.italic ? " i=\"1\"" : "") + " dirty=\"0\">"
        let color = run.color.flatMap { $0.count == 6 && $0.allSatisfy(\.isHexDigit) ? $0.uppercased() : nil } ?? "000000"
        x += "<a:solidFill><a:srgbClr val=\"\(color)\"/></a:solidFill>"
        if let font = run.font, !font.isEmpty {
            let f = PackageXML.escape(font)
            x += "<a:latin typeface=\"\(f)\"/><a:cs typeface=\"\(f)\"/>"
        }
        return x + "</\(tag)>"
    }

    /// Text for an <a:t>: escaped, without characters XML can't hold.
    static func xmlText(_ s: String) -> String {
        XLSXWorkbook.xmlEscape(s.replacingOccurrences(of: "\t", with: " "))
    }

    static let master = header + "<p:sldMaster \(ns)><p:cSld><p:bg><p:bgRef idx=\"1001\"><a:schemeClr val=\"bg1\"/></p:bgRef></p:bg>"
        + "<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>"
        + "<p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld>"
        + "<p:clrMap bg1=\"lt1\" tx1=\"dk1\" bg2=\"lt2\" tx2=\"dk2\" accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/>"
        + "<p:sldLayoutIdLst><p:sldLayoutId id=\"2147483649\" r:id=\"rId1\"/></p:sldLayoutIdLst>"
        + "<p:txStyles><p:titleStyle><a:lvl1pPr><a:defRPr sz=\"4400\"/></a:lvl1pPr></p:titleStyle>"
        + "<p:bodyStyle><a:lvl1pPr><a:defRPr sz=\"1800\"/></a:lvl1pPr></p:bodyStyle>"
        + "<p:otherStyle><a:lvl1pPr><a:defRPr sz=\"1800\"/></a:lvl1pPr></p:otherStyle></p:txStyles></p:sldMaster>"

    static let layout = header + "<p:sldLayout \(ns) type=\"blank\" preserve=\"1\"><p:cSld name=\"Blank\">"
        + "<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>"
        + "<p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld>"
        + "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"

    static let theme: String = {
        func srgb(_ name: String, _ hex: String) -> String { "<a:\(name)><a:srgbClr val=\"\(hex)\"/></a:\(name)>" }
        var x = header + "<a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" name=\"FileCaddy\"><a:themeElements>"
        x += "<a:clrScheme name=\"FileCaddy\">"
        x += "<a:dk1><a:sysClr val=\"windowText\" lastClr=\"000000\"/></a:dk1><a:lt1><a:sysClr val=\"window\" lastClr=\"FFFFFF\"/></a:lt1>"
        x += srgb("dk2", "1F2937") + srgb("lt2", "F3F4F6") + srgb("accent1", "2563EB") + srgb("accent2", "DC2626")
        x += srgb("accent3", "16A34A") + srgb("accent4", "D97706") + srgb("accent5", "7C3AED") + srgb("accent6", "0891B2")
        x += srgb("hlink", "2563EB") + srgb("folHlink", "7C3AED") + "</a:clrScheme>"
        x += "<a:fontScheme name=\"FileCaddy\"><a:majorFont><a:latin typeface=\"Helvetica Neue\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/></a:majorFont>"
        x += "<a:minorFont><a:latin typeface=\"Helvetica Neue\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/></a:minorFont></a:fontScheme>"
        x += "<a:fmtScheme name=\"FileCaddy\"><a:fillStyleLst>"
        x += String(repeating: "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>", count: 3)
        x += "</a:fillStyleLst><a:lnStyleLst>"
        for w in [6350, 12700, 19050] {
            x += "<a:ln w=\"\(w)\" cap=\"flat\" cmpd=\"sng\" algn=\"ctr\"><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill><a:prstDash val=\"solid\"/><a:miter lim=\"800000\"/></a:ln>"
        }
        x += "</a:lnStyleLst><a:effectStyleLst>"
        x += String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3)
        x += "</a:effectStyleLst><a:bgFillStyleLst>"
        x += String(repeating: "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>", count: 3)
        x += "</a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>"
        return x
    }()
}
