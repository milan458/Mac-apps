import Foundation

/// A paragraph's alignment in a Word file.
public enum DOCXAlignment: String, Sendable, Equatable {
    case left, center, right
}

/// One block of a Word document written by `DOCXWriter`.
public enum DOCXBlock: Sendable, Equatable {
    case heading(Int, [MarkdownRun])
    case paragraph([MarkdownRun], DOCXAlignment)
    /// depth 0 is the outer list.
    case listItem(ordered: Bool, depth: Int, [MarkdownRun])
    case code(String)
    /// Rows of cells, every row the same length. The first row is drawn like the others.
    case table([[[MarkdownRun]]])
    /// `DOCXDocument.pictures[index]`, shown `width` × `height` points.
    case picture(Int, width: Double, height: Double)
    case pageBreak
}

/// A picture stored in a Word file.
public struct DOCXPicture: Sendable, Equatable {
    public var data: Data
    /// "png" or "jpeg".
    public var ext: String

    public init(data: Data, ext: String) {
        self.data = data
        self.ext = ext.lowercased() == "jpg" ? "jpeg" : ext.lowercased()
    }
}

/// What goes into a Word file: blocks, the pictures they point at, and the page.
public struct DOCXDocument: Sendable, Equatable {
    public var blocks: [DOCXBlock]
    public var pictures: [DOCXPicture]
    public var title: String
    /// Page size and margins in points.
    public var pageWidth: Double
    public var pageHeight: Double
    public var margin: Double
    /// Body text size in points.
    public var bodySize: Double

    public init(blocks: [DOCXBlock], pictures: [DOCXPicture] = [], title: String = "", pageWidth: Double = 595.28,
                pageHeight: Double = 841.89, margin: Double = 72, bodySize: Double = 11) {
        self.blocks = blocks
        self.pictures = pictures
        self.title = title
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.margin = margin
        self.bodySize = bodySize
    }

    /// The width text and pictures can use, in points.
    public var textWidth: Double { max(72, pageWidth - 2 * margin) }
}

/// Writes Word (.docx) files ourselves, on `PackageZipWriter`: the document, its styles (Normal,
/// Title, Heading 1–6, List Paragraph, code, Table Grid, Hyperlink), numbering for bullets and
/// numbered lists, pictures in `word/media`, links, and the document properties. Only the parts
/// Word needs, written in the element order its schema asks for. AppKit's own Word writer drops
/// pictures, which is why this exists.
public enum DOCXWriter {
    static let wNS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let rNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let relNS = "http://schemas.openxmlformats.org/package/2006/relationships"
    static let relType = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let font = "Arial"
    static let codeFont = "Courier New"

    /// The finished .docx file.
    public static func package(_ doc: DOCXDocument, created: Date = Date()) throws -> Data {
        var parts = Parts(doc: doc)
        let body = parts.body()
        var zip = PackageZipWriter()
        try zip.add("[Content_Types].xml", data: Data(contentTypes(doc).utf8))
        try zip.add("_rels/.rels", data: Data(rootRelationships.utf8))
        try zip.add("docProps/core.xml", data: Data(coreProperties(title: doc.title, created: created).utf8))
        try zip.add("docProps/app.xml", data: Data(appProperties.utf8))
        try zip.add("word/document.xml", data: Data(body.utf8))
        try zip.add("word/styles.xml", data: Data(styles(bodySize: doc.bodySize).utf8))
        try zip.add("word/numbering.xml", data: Data(parts.numbering().utf8))
        try zip.add("word/_rels/document.xml.rels", data: Data(parts.relationships().utf8))
        for (i, picture) in doc.pictures.enumerated() where parts.usedPictures.contains(i) {
            try zip.add("word/media/image\(i + 1).\(picture.ext)", data: picture.data, compress: false)
        }
        return zip.finish()
    }

    // MARK: Text

    /// XML text with the characters XML 1.0 can't hold left out.
    public static func xmlText(_ s: String) -> String {
        var allowed = String.UnicodeScalarView()
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if v < 0x20 && v != 0x9 && v != 0xA && v != 0xD { continue }
            if v == 0xFFFE || v == 0xFFFF { continue }
            allowed.append(scalar)
        }
        return PackageXML.escape(String(allowed))
    }

    static func twips(_ points: Double) -> Int { Int((points * 20).rounded()) }
    static func emu(_ points: Double) -> Int { Int((points * 12_700).rounded()) }

    // MARK: Building the document

    struct Parts {
        let doc: DOCXDocument
        var links: [String] = []
        var usedPictures = Set<Int>()
        /// numIds of numbered lists after the first (each restarts at 1).
        var orderedLists: [Int] = []
        var drawingID = 0

        init(doc: DOCXDocument) { self.doc = doc }

        mutating func body() -> String {
            var out = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            out += "<w:document xmlns:w=\"\(wNS)\" xmlns:r=\"\(rNS)\""
            out += " xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\""
            out += " xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\""
            out += " xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><w:body>"
            var currentOrdered: Int?
            var previousWasList = false
            for block in doc.blocks {
                var isList = false
                switch block {
                case .heading(let level, let runs):
                    let style = level <= 0 ? "Title" : "Heading\(min(level, 6))"
                    out += paragraph(runs, properties: "<w:pStyle w:val=\"\(style)\"/>")
                case .paragraph(let runs, let alignment):
                    let jc = alignment == .left ? "" : "<w:jc w:val=\"\(alignment == .center ? "center" : "right")\"/>"
                    out += paragraph(runs, properties: jc)
                case .listItem(let ordered, let depth, let runs):
                    isList = true
                    let numID: Int
                    if ordered {
                        if !previousWasList || currentOrdered == nil {
                            orderedLists.append(orderedLists.count + 2)
                            currentOrdered = orderedLists.last
                        }
                        numID = currentOrdered ?? 2
                    } else {
                        numID = 1
                    }
                    let level = max(0, min(depth, 8))
                    out += paragraph(runs, properties: "<w:pStyle w:val=\"ListParagraph\"/><w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(numID)\"/></w:numPr>")
                case .code(let text):
                    for line in text.components(separatedBy: "\n") {
                        out += paragraph([MarkdownRun(line, code: true)], properties: "<w:pStyle w:val=\"HTMLPreformatted\"/>")
                    }
                case .table(let rows):
                    out += table(rows)
                case .picture(let index, let width, let height):
                    guard doc.pictures.indices.contains(index) else { continue }
                    out += "<w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r>" + drawing(index, width: width, height: height) + "</w:r></w:p>"
                case .pageBreak:
                    out += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"
                }
                if !isList { currentOrdered = nil }
                previousWasList = isList
            }
            // Word wants a paragraph after a table at the end of the document.
            if case .table? = doc.blocks.last { out += "<w:p/>" }
            if doc.blocks.isEmpty { out += "<w:p/>" }
            out += "<w:sectPr><w:pgSz w:w=\"\(twips(doc.pageWidth))\" w:h=\"\(twips(doc.pageHeight))\""
            if doc.pageWidth > doc.pageHeight { out += " w:orient=\"landscape\"" }
            let m = twips(doc.margin)
            out += "/><w:pgMar w:top=\"\(m)\" w:right=\"\(m)\" w:bottom=\"\(m)\" w:left=\"\(m)\" w:header=\"708\" w:footer=\"708\" w:gutter=\"0\"/></w:sectPr>"
            out += "</w:body></w:document>"
            return out
        }

        mutating func paragraph(_ runs: [MarkdownRun], properties: String) -> String {
            var out = "<w:p>"
            if !properties.isEmpty { out += "<w:pPr>\(properties)</w:pPr>" }
            out += self.runs(runs)
            return out + "</w:p>"
        }

        mutating func runs(_ runs: [MarkdownRun]) -> String {
            var out = ""
            var i = 0
            while i < runs.count {
                if let link = runs[i].link, !link.isEmpty {
                    // Neighbouring runs with the same link share one hyperlink.
                    var j = i
                    var inner = ""
                    while j < runs.count, runs[j].link == link {
                        inner += run(runs[j], linked: true)
                        j += 1
                    }
                    links.append(link)
                    out += "<w:hyperlink r:id=\"rIdLink\(links.count)\">\(inner)</w:hyperlink>"
                    i = j
                } else {
                    out += run(runs[i], linked: false)
                    i += 1
                }
            }
            return out
        }

        func run(_ r: MarkdownRun, linked: Bool) -> String {
            guard !r.text.isEmpty else { return "" }
            var props = ""
            if linked { props += "<w:rStyle w:val=\"Hyperlink\"/>" }
            if r.code { props += "<w:rFonts w:ascii=\"\(codeFont)\" w:hAnsi=\"\(codeFont)\" w:cs=\"\(codeFont)\"/>" }
            if r.bold { props += "<w:b/>" }
            if r.italic { props += "<w:i/>" }
            if r.strike { props += "<w:strike/>" }
            var out = "<w:r>"
            if !props.isEmpty { out += "<w:rPr>\(props)</w:rPr>" }
            // Tabs and line breaks are elements of their own in Word.
            var piece = ""
            func flush() {
                if !piece.isEmpty { out += "<w:t xml:space=\"preserve\">\(xmlText(piece))</w:t>" }
                piece = ""
            }
            for ch in r.text {
                switch ch {
                case "\t": flush(); out += "<w:tab/>"
                case "\n", "\r\n", "\r", "\u{2028}": flush(); out += "<w:br/>"
                default: piece.append(ch)
                }
            }
            flush()
            return out + "</w:r>"
        }

        mutating func table(_ rows: [[[MarkdownRun]]]) -> String {
            let columns = rows.map(\.count).max() ?? 0
            guard columns > 0 else { return "" }
            let width = twips(doc.textWidth) / columns
            var out = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableGrid\"/><w:tblW w:w=\"\(width * columns)\" w:type=\"dxa\"/></w:tblPr><w:tblGrid>"
            out += String(repeating: "<w:gridCol w:w=\"\(width)\"/>", count: columns)
            out += "</w:tblGrid>"
            for row in rows {
                out += "<w:tr>"
                for c in 0..<columns {
                    let cell = c < row.count ? row[c] : []
                    out += "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/></w:tcPr>" + paragraph(cell, properties: "") + "</w:tc>"
                }
                out += "</w:tr>"
            }
            return out + "</w:tbl>"
        }

        mutating func drawing(_ index: Int, width: Double, height: Double) -> String {
            usedPictures.insert(index)
            drawingID += 1
            let cx = emu(max(1, width)), cy = emu(max(1, height))
            let name = "Picture \(drawingID)"
            return "<w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"\(cx)\" cy=\"\(cy)\"/>"
                + "<wp:docPr id=\"\(drawingID)\" name=\"\(name)\"/>"
                + "<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect=\"1\"/></wp:cNvGraphicFramePr>"
                + "<a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\">"
                + "<pic:pic><pic:nvPicPr><pic:cNvPr id=\"\(drawingID)\" name=\"image\(index + 1).\(doc.pictures[index].ext)\"/><pic:cNvPicPr/></pic:nvPicPr>"
                + "<pic:blipFill><a:blip r:embed=\"rIdImage\(index + 1)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>"
                + "<pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(cx)\" cy=\"\(cy)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr>"
                + "</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing>"
        }

        func relationships() -> String {
            var out = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Relationships xmlns=\"\(relNS)\">"
            out += "<Relationship Id=\"rIdStyles\" Type=\"\(relType)/styles\" Target=\"styles.xml\"/>"
            out += "<Relationship Id=\"rIdNumbering\" Type=\"\(relType)/numbering\" Target=\"numbering.xml\"/>"
            for i in usedPictures.sorted() {
                out += "<Relationship Id=\"rIdImage\(i + 1)\" Type=\"\(relType)/image\" Target=\"media/image\(i + 1).\(doc.pictures[i].ext)\"/>"
            }
            for (i, link) in links.enumerated() {
                out += "<Relationship Id=\"rIdLink\(i + 1)\" Type=\"\(relType)/hyperlink\" Target=\"\(xmlText(link))\" TargetMode=\"External\"/>"
            }
            return out + "</Relationships>"
        }

        func numbering() -> String {
            func levels(bullet: Bool) -> String {
                (0..<9).map { l in
                    let text = bullet ? (["•", "◦", "▪"][l % 3]) : "%\(l + 1)."
                    return "<w:lvl w:ilvl=\"\(l)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(bullet ? "bullet" : (l % 3 == 1 ? "lowerLetter" : l % 3 == 2 ? "lowerRoman" : "decimal"))\"/>"
                        + "<w:lvlText w:val=\"\(text)\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"\(720 * (l + 1))\" w:hanging=\"360\"/></w:pPr></w:lvl>"
                }.joined()
            }
            var out = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<w:numbering xmlns:w=\"\(wNS)\">"
            out += "<w:abstractNum w:abstractNumId=\"0\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(levels(bullet: true))</w:abstractNum>"
            out += "<w:abstractNum w:abstractNumId=\"1\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(levels(bullet: false))</w:abstractNum>"
            out += "<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num>"
            // Each numbered list counts from 1 again.
            for id in (orderedLists.isEmpty ? [2] : orderedLists) {
                out += "<w:num w:numId=\"\(id)\"><w:abstractNumId w:val=\"1\"/><w:lvlOverride w:ilvl=\"0\"><w:startOverride w:val=\"1\"/></w:lvlOverride></w:num>"
            }
            return out + "</w:numbering>"
        }
    }

    // MARK: Fixed parts

    static func contentTypes(_ doc: DOCXDocument) -> String {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        out += "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
        out += "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        for ext in Set(doc.pictures.map(\.ext)).sorted() {
            out += "<Default Extension=\"\(ext)\" ContentType=\"\(OfficePackage.mimeType(forExtension: ext))\"/>"
        }
        let main = "application/vnd.openxmlformats-officedocument.wordprocessingml"
        out += "<Override PartName=\"/word/document.xml\" ContentType=\"\(main).document.main+xml\"/>"
        out += "<Override PartName=\"/word/styles.xml\" ContentType=\"\(main).styles+xml\"/>"
        out += "<Override PartName=\"/word/numbering.xml\" ContentType=\"\(main).numbering+xml\"/>"
        out += "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>"
        out += "<Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/>"
        return out + "</Types>"
    }

    static let rootRelationships = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>\
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>\
    <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>\
    </Relationships>
    """

    static let appProperties = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>FileCaddy</Application></Properties>
    """

    static func coreProperties(title: String, created: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let date = formatter.string(from: created)
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        out += "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\""
        out += " xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\""
        out += " xmlns:dcmitype=\"http://purl.org/dc/dcmitype/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">"
        if !title.isEmpty { out += "<dc:title>\(xmlText(title))</dc:title>" }
        out += "<dcterms:created xsi:type=\"dcterms:W3CDTF\">\(date)</dcterms:created>"
        out += "<dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(date)</dcterms:modified>"
        return out + "</cp:coreProperties>"
    }

    static func styles(bodySize: Double) -> String {
        let body = Int((max(6, min(bodySize, 72)) * 2).rounded())
        func heading(_ level: Int) -> String {
            let sizes = [0, 32, 28, 26, 24, 22, 22]
            let size = max(sizes[level], body + (level <= 2 ? 6 : 2))
            return "<w:style w:type=\"paragraph\" w:styleId=\"Heading\(level)\"><w:name w:val=\"heading \(level)\"/><w:basedOn w:val=\"Normal\"/>"
                + "<w:next w:val=\"Normal\"/><w:uiPriority w:val=\"9\"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before=\"\(level <= 2 ? 360 : 240)\" w:after=\"120\"/>"
                + "<w:outlineLvl w:val=\"\(level - 1)\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"\(size)\"/><w:szCs w:val=\"\(size)\"/></w:rPr></w:style>"
        }
        let border = "w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\""
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<w:styles xmlns:w=\"\(wNS)\">"
            + "<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"\(font)\" w:eastAsia=\"\(font)\" w:hAnsi=\"\(font)\" w:cs=\"\(font)\"/>"
            + "<w:sz w:val=\"\(body)\"/><w:szCs w:val=\"\(body)\"/><w:lang w:val=\"en-US\"/></w:rPr></w:rPrDefault>"
            + "<w:pPrDefault><w:pPr><w:spacing w:after=\"160\" w:line=\"264\" w:lineRule=\"auto\"/></w:pPr></w:pPrDefault></w:docDefaults>"
            + "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/><w:qFormat/></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"Title\"><w:name w:val=\"Title\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/>"
            + "<w:qFormat/><w:pPr><w:spacing w:after=\"240\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"48\"/><w:szCs w:val=\"48\"/></w:rPr></w:style>"
            + (1...6).map(heading).joined()
            + "<w:style w:type=\"paragraph\" w:styleId=\"ListParagraph\"><w:name w:val=\"List Paragraph\"/><w:basedOn w:val=\"Normal\"/>"
            + "<w:qFormat/><w:pPr><w:spacing w:after=\"60\"/><w:ind w:left=\"720\"/></w:pPr></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"HTMLPreformatted\"><w:name w:val=\"HTML Preformatted\"/><w:basedOn w:val=\"Normal\"/>"
            + "<w:pPr><w:spacing w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr><w:rPr><w:rFonts w:ascii=\"\(codeFont)\" w:hAnsi=\"\(codeFont)\" w:cs=\"\(codeFont)\"/>"
            + "<w:sz w:val=\"20\"/><w:szCs w:val=\"20\"/></w:rPr></w:style>"
            + "<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/><w:rPr><w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/></w:rPr></w:style>"
            + "<w:style w:type=\"table\" w:styleId=\"TableGrid\"><w:name w:val=\"Table Grid\"/><w:pPr><w:spacing w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr>"
            + "<w:tblPr><w:tblBorders><w:top \(border)/><w:left \(border)/><w:bottom \(border)/><w:right \(border)/><w:insideH \(border)/><w:insideV \(border)/></w:tblBorders>"
            + "<w:tblCellMar><w:top w:w=\"40\" w:type=\"dxa\"/><w:left w:w=\"108\" w:type=\"dxa\"/><w:bottom w:w=\"40\" w:type=\"dxa\"/><w:right w:w=\"108\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr></w:style>"
            + "</w:styles>"
    }
}
