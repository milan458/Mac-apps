import Foundation

/// Reads a Word (.docx) file's text straight from its XML: headings from Word's heading styles,
/// numbered and bulleted lists from its numbering, bold, italic, strike-through, code fonts,
/// links, quotes and tables. Pictures are counted, not kept (Markdown is one text file).
public struct DOCXMarkdown {
    public struct Result: Sendable {
        public var blocks: [MarkdownBlock]
        public var pictures: Int
        public var title: String?
    }

    public static func read(_ zip: PackageZipReader) throws -> Result {
        let mainPath = mainDocumentPath(zip)
        guard let docData = try zip.data(named: mainPath), let doc = PackageXML.parse(docData) else {
            throw ToolFailure("This doesn't look like a Word document.", suggestion: "Open it in Word or Pages and save it as .docx again.")
        }
        var reader = DOCXMarkdown(zip: zip, mainPath: mainPath)
        try reader.loadStyles()
        guard let body = doc.first("body") else { return Result(blocks: [], pictures: 0, title: nil) }
        reader.walkBody(body)
        reader.flushCode()
        let title = try? zip.data(named: "docProps/core.xml").flatMap({ PackageXML.parse($0) })?.first("title")?.text
        return Result(blocks: reader.blocks, pictures: reader.pictures, title: title?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func mainDocumentPath(_ zip: PackageZipReader) -> String {
        if let rels = try? zip.data(named: "_rels/.rels").flatMap({ PackageXML.parse($0) }) {
            for r in rels.all("Relationship") where (r.attribute("Type") ?? "").hasSuffix("/officeDocument") {
                if let target = r.attribute("Target") {
                    return OfficePackage.resolve(target: target, relationshipsPath: "_rels/.rels") ?? "word/document.xml"
                }
            }
        }
        return "word/document.xml"
    }

    // MARK: State

    let zip: PackageZipReader
    let mainPath: String
    var links: [String: String] = [:]
    var styles: [String: Style] = [:]
    var numberFormats: [String: [Int: String]] = [:] // numId → level → numFmt
    var blocks: [MarkdownBlock] = []
    var pictures = 0
    var codeLines: [String] = []

    struct Style {
        var name: String
        var basedOn: String?
        var outlineLevel: Int?
        var numID: String?
        var numLevel: Int?
        var bold = false
        var italic = false
        var monospace = false
    }

    init(zip: PackageZipReader, mainPath: String) {
        self.zip = zip
        self.mainPath = mainPath
    }

    mutating func loadStyles() throws {
        let dir = (mainPath as NSString).deletingLastPathComponent
        let relsPath = (dir.isEmpty ? "" : dir + "/") + "_rels/" + (mainPath as NSString).lastPathComponent + ".rels"
        if let rels = try zip.data(named: relsPath).flatMap({ PackageXML.parse($0) }) {
            for r in rels.all("Relationship") {
                guard let id = r.attribute("Id"), let target = r.attribute("Target") else { continue }
                links[id] = target
            }
        }
        if let xml = try zip.data(named: (dir.isEmpty ? "" : dir + "/") + "styles.xml").flatMap({ PackageXML.parse($0) }) {
            for s in xml.all("style") {
                guard let id = s.attribute("w:styleId") else { continue }
                var style = Style(name: s.first("name")?.attribute("w:val")?.lowercased() ?? id.lowercased())
                style.basedOn = s.first("basedOn")?.attribute("w:val")
                if let ppr = s.first("pPr") {
                    style.outlineLevel = ppr.first("outlineLvl")?.attribute("w:val").flatMap(Int.init)
                    if let num = ppr.first("numPr") {
                        style.numID = num.first("numId")?.attribute("w:val")
                        style.numLevel = num.first("ilvl")?.attribute("w:val").flatMap(Int.init)
                    }
                }
                if let rpr = s.first("rPr") {
                    style.bold = Self.isOn(rpr.first("b"))
                    style.italic = Self.isOn(rpr.first("i"))
                    style.monospace = Self.isMonospace(rpr)
                }
                styles[id] = style
            }
        }
        if let xml = try zip.data(named: (dir.isEmpty ? "" : dir + "/") + "numbering.xml").flatMap({ PackageXML.parse($0) }) {
            var abstract: [String: [Int: String]] = [:]
            for a in xml.all("abstractNum") {
                guard let id = a.attribute("w:abstractNumId") else { continue }
                var levels: [Int: String] = [:]
                for lvl in a.all("lvl") {
                    guard let k = lvl.attribute("w:ilvl").flatMap(Int.init) else { continue }
                    levels[k] = lvl.first("numFmt")?.attribute("w:val") ?? "decimal"
                }
                abstract[id] = levels
            }
            for num in xml.all("num") {
                guard let id = num.attribute("w:numId"), let a = num.first("abstractNumId")?.attribute("w:val") else { continue }
                numberFormats[id] = abstract[a] ?? [:]
            }
        }
    }

    /// A style and the styles it's based on, nearest first.
    func chain(_ id: String?) -> [Style] {
        var out: [Style] = []
        var next = id
        var seen = Set<String>()
        while let n = next, let s = styles[n], seen.insert(n).inserted {
            out.append(s)
            next = s.basedOn
        }
        return out
    }

    // MARK: Body

    mutating func walkBody(_ element: PackageXMLElement) {
        for child in element.elements {
            switch child.localName {
            case "p": paragraph(child)
            case "tbl": flushCode(); table(child)
            case "sdt": if let content = child.first("sdtContent") { walkBody(content) }
            case "customXml", "ins", "moveTo": walkBody(child)
            default: break
            }
        }
    }

    mutating func flushCode() {
        guard !codeLines.isEmpty else { return }
        blocks.append(.code(codeLines.joined(separator: "\n"), language: nil))
        codeLines = []
    }

    mutating func paragraph(_ p: PackageXMLElement) {
        let ppr = p.first("pPr")
        let styleID = ppr?.first("pStyle")?.attribute("w:val")
        let styleChain = chain(styleID)
        var runs: [MarkdownRun] = []
        collectRuns(p, into: &runs, link: nil, base: styleChain.first)
        let text = runs.map(\.text).joined()
        let names = styleChain.map(\.name)

        let isCode = names.contains { ["html preformatted", "code", "source code", "macro text", "plain text"].contains($0) || $0.hasPrefix("code") }
            || (!runs.isEmpty && runs.allSatisfy { $0.code || $0.text.trimmingCharacters(in: .whitespaces).isEmpty })
                && !text.trimmingCharacters(in: .whitespaces).isEmpty
        if isCode {
            codeLines.append(text)
            return
        }
        flushCode()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        // Heading level: Word's heading styles, Title, or an outline level.
        var level: Int?
        for name in names {
            if name == "title" { level = 1; break }
            if name == "subtitle" { level = 2; break }
            if name.hasPrefix("heading "), let n = Int(name.dropFirst(8)), (1...9).contains(n) { level = min(n, 6); break }
        }
        if level == nil, let outline = ppr?.first("outlineLvl")?.attribute("w:val").flatMap(Int.init) ?? styleChain.lazy.compactMap(\.outlineLevel).first,
           outline < 9 {
            level = min(outline + 1, 6)
        }
        if let level {
            // Headings are bold already; keep the text plain.
            blocks.append(.heading(level, runs.map { var r = $0; r.bold = false; return r }))
            return
        }

        let numPr = ppr?.first("numPr")
        let numID = numPr?.first("numId")?.attribute("w:val") ?? styleChain.lazy.compactMap(\.numID).first
        if let numID, numID != "0" {
            let depth = numPr?.first("ilvl")?.attribute("w:val").flatMap(Int.init) ?? styleChain.lazy.compactMap(\.numLevel).first ?? 0
            let format = numberFormats[numID]?[depth] ?? "bullet"
            blocks.append(.listItem(ordered: format != "bullet" && format != "none", depth: depth, number: nil, runs))
            return
        }
        if names.contains(where: { $0.contains("quote") }) {
            blocks.append(.quote(runs))
            return
        }
        if names.contains(where: { $0.hasPrefix("list bullet") }) {
            blocks.append(.listItem(ordered: false, depth: 0, number: nil, runs))
            return
        }
        if names.contains(where: { $0.hasPrefix("list number") }) {
            blocks.append(.listItem(ordered: true, depth: 0, number: nil, runs))
            return
        }
        blocks.append(.paragraph(runs))
    }

    mutating func collectRuns(_ element: PackageXMLElement, into runs: inout [MarkdownRun], link: String?, base: Style?) {
        for child in element.elements {
            switch child.localName {
            case "r":
                run(child, into: &runs, link: link, base: base)
            case "hyperlink":
                var target: String?
                if let id = child.attribute("r:id") { target = links[id] }
                if target == nil, let anchor = child.attribute("w:anchor") { target = "#" + anchor }
                collectRuns(child, into: &runs, link: target ?? link, base: base)
            case "ins", "smartTag", "customXml", "fldSimple", "moveTo", "bdo", "dir":
                collectRuns(child, into: &runs, link: link, base: base)
            case "sdt":
                if let content = child.first("sdtContent") { collectRuns(content, into: &runs, link: link, base: base) }
            case "AlternateContent":
                if !child.descendants("blip").isEmpty { pictures += 1 }
            default:
                break
            }
        }
    }

    mutating func run(_ r: PackageXMLElement, into runs: inout [MarkdownRun], link: String?, base: Style?) {
        let rpr = r.first("rPr")
        let charStyle = chain(rpr?.first("rStyle")?.attribute("w:val"))
        let charNames = charStyle.map(\.name)
        var style = MarkdownRun("")
        style.bold = rpr?.first("b").map { Self.isOn($0) } ?? (charStyle.contains { $0.bold } || charNames.contains("strong") || base?.bold == true)
        style.italic = rpr?.first("i").map { Self.isOn($0) } ?? (charStyle.contains { $0.italic } || charNames.contains("emphasis") || base?.italic == true)
        style.strike = Self.isOn(rpr?.first("strike")) || Self.isOn(rpr?.first("dstrike"))
        style.code = (rpr.map(Self.isMonospace) ?? false) || charStyle.contains { $0.monospace } || charNames.contains { $0.contains("code") }
            || (rpr?.first("rFonts") == nil && base?.monospace == true)
        style.link = link
        var text = ""
        for child in r.elements {
            switch child.localName {
            case "t": text += child.text
            case "tab", "ptab": text += " "
            case "br", "cr":
                if child.attribute("w:type") != "page" { text += "\n" }
            case "noBreakHyphen": text += "-"
            case "drawing", "pict", "object":
                if !child.descendants("blip").isEmpty || !child.descendants("imagedata").isEmpty || child.localName == "pict" { pictures += 1 }
            case "AlternateContent":
                if !child.descendants("blip").isEmpty { pictures += 1 }
            default: break
            }
        }
        guard !text.isEmpty else { return }
        style.text = text
        runs.append(style)
    }

    mutating func table(_ tbl: PackageXMLElement) {
        var rows: [[[MarkdownRun]]] = []
        for tr in tbl.all("tr") {
            var row: [[MarkdownRun]] = []
            for tc in tr.all("tc") {
                var cell: [MarkdownRun] = []
                for p in tc.descendants("p") {
                    var runs: [MarkdownRun] = []
                    collectRuns(p, into: &runs, link: nil, base: nil)
                    guard !runs.isEmpty else { continue }
                    if !cell.isEmpty { cell.append(MarkdownRun(" ")) }
                    cell += runs.map { var r = $0; r.text = r.text.replacingOccurrences(of: "\n", with: " "); return r }
                }
                row.append(cell)
                let span = tc.first("tcPr")?.first("gridSpan")?.attribute("w:val").flatMap(Int.init) ?? 1
                if span > 1 { row += Array(repeating: [], count: min(span - 1, 50)) }
            }
            rows.append(row)
        }
        if !rows.isEmpty { blocks.append(.table(rows)) }
    }

    // MARK: Helpers

    static func isOn(_ e: PackageXMLElement?) -> Bool {
        guard let e else { return false }
        guard let v = e.attribute("w:val")?.lowercased() else { return true }
        return !["0", "false", "off", "none"].contains(v)
    }

    static let monospaceFonts = ["courier", "consolas", "menlo", "monaco", "source code", "lucida console", "sf mono", "fira code",
                                 "jetbrains mono", "andale mono", "dejavu sans mono", "liberation mono", "roboto mono", "cascadia"]

    static func isMonospace(_ rpr: PackageXMLElement) -> Bool {
        guard let fonts = rpr.first("rFonts") else { return false }
        let name = (fonts.attribute("w:ascii") ?? fonts.attribute("w:hAnsi") ?? "").lowercased()
        return monospaceFonts.contains { name.contains($0) }
    }
}
