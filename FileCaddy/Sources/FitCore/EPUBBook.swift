import Foundation

/// An EPUB's reading order, read from its package file (OPF): the chapters in spine order, the
/// book's title and author, and chapter names from its table of contents.
public struct EPUBBook: Sendable, Equatable {
    public struct Chapter: Sendable, Equatable {
        /// The chapter's entry in the ZIP ("OEBPS/Text/chapter1.xhtml").
        public var path: String
        /// From the table of contents, when it lists this chapter.
        public var title: String?
    }

    public var title: String?
    public var author: String?
    public var chapters: [Chapter]
    /// The folder the package file is in; chapter paths include it.
    public var packageFolder: String
    /// Fixed-layout books (comics, picture books) are laid out page by page by their makers.
    public var isFixedLayout: Bool

    public static func read(_ zip: PackageZipReader) throws -> EPUBBook {
        if let enc = try? zip.data(named: "META-INF/encryption.xml"), let xml = PackageXML.parse(enc) {
            // Font obfuscation is harmless; anything else means the text is locked (DRM).
            let fontOnly = ["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"]
            let methods = xml.descendants("EncryptionMethod").compactMap { $0.attribute("Algorithm") }
            if methods.contains(where: { !fontOnly.contains($0) }) {
                throw ToolFailure("This book is copy-protected (DRM), so its pages can't be read.",
                                  suggestion: "Only books without DRM can be converted, such as ones from Project Gutenberg or bought DRM-free.")
            }
        }
        guard let containerData = try zip.data(named: "META-INF/container.xml"), let container = PackageXML.parse(containerData),
              let opfPath = container.descendants("rootfile").first(where: { ($0.attribute("media-type") ?? "").contains("oebps") })?.attribute("full-path")
                ?? container.descendants("rootfile").first?.attribute("full-path") else {
            throw ToolFailure("This doesn't look like an EPUB ebook.", suggestion: "It may be damaged. Try downloading it again.")
        }
        guard let opfData = try zip.data(named: opfPath), let opf = PackageXML.parse(opfData) else {
            throw ToolFailure("The book's table of contents is damaged.", suggestion: "Try downloading it again.")
        }
        return try parse(opf: opf, opfPath: opfPath, zip: zip)
    }

    static func parse(opf: PackageXMLElement, opfPath: String, zip: PackageZipReader?) throws -> EPUBBook {
        let folder = (opfPath as NSString).deletingLastPathComponent
        func resolve(_ href: String) -> String {
            OfficePackage.resolve(target: href.components(separatedBy: "#")[0], relationshipsPath: folder.isEmpty ? "_/_" : folder + "/_/_")
                ?? href
        }
        let metadata = opf.first("metadata")
        let title = metadata?.first("title")?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = metadata?.first("creator")?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fixed = metadata?.all("meta").contains {
            $0.attribute("property") == "rendition:layout" && $0.text.trimmingCharacters(in: .whitespaces) == "pre-paginated"
        } ?? false

        var manifest: [String: (href: String, type: String, properties: String)] = [:]
        for item in opf.first("manifest")?.all("item") ?? [] {
            guard let id = item.attribute("id"), let href = item.attribute("href") else { continue }
            manifest[id] = (href, item.attribute("media-type") ?? "", item.attribute("properties") ?? "")
        }
        guard let spine = opf.first("spine") else {
            throw ToolFailure("This book has no reading order.", suggestion: "It may be damaged. Try downloading it again.")
        }
        var chapters: [Chapter] = []
        for ref in spine.all("itemref") {
            guard let id = ref.attribute("idref"), let item = manifest[id] else { continue }
            if ref.attribute("linear")?.lowercased() == "no" { continue }
            let type = item.type.lowercased()
            guard type.contains("html") || type.contains("xml") || type.isEmpty else { continue }
            chapters.append(Chapter(path: resolve(item.href), title: nil))
        }
        guard !chapters.isEmpty else {
            throw ToolFailure("This book has no pages to show.", suggestion: "It may be damaged. Try downloading it again.")
        }

        // Chapter names: the EPUB 3 nav document, else the EPUB 2 NCX.
        var names: [String: String] = [:]
        if let zip {
            if let nav = manifest.values.first(where: { $0.properties.split(separator: " ").contains("nav") }),
               let data = try? zip.data(named: resolve(nav.href)) {
                let navPath = resolve(nav.href)
                for (href, label) in navLinks(String(decoding: data, as: UTF8.self)) {
                    let target = OfficePackage.resolve(target: href.components(separatedBy: "#")[0], relationshipsPath: navFolderRels(navPath)) ?? href
                    if names[target] == nil { names[target] = label }
                }
            }
            if names.isEmpty, let tocID = spine.attribute("toc"), let ncx = manifest[tocID],
               let data = try? zip.data(named: resolve(ncx.href)), let xml = PackageXML.parse(data) {
                let ncxPath = resolve(ncx.href)
                for point in xml.descendants("navPoint") {
                    guard let src = point.first("content")?.attribute("src"),
                          let label = point.first("navLabel")?.first("text")?.text.trimmingCharacters(in: .whitespacesAndNewlines),
                          !label.isEmpty else { continue }
                    let target = OfficePackage.resolve(target: src.components(separatedBy: "#")[0], relationshipsPath: navFolderRels(ncxPath)) ?? src
                    if names[target] == nil { names[target] = label }
                }
            }
        }
        for k in chapters.indices { chapters[k].title = names[chapters[k].path] }
        return EPUBBook(title: title?.isEmpty == false ? title : nil, author: author?.isEmpty == false ? author : nil,
                        chapters: chapters, packageFolder: folder, isFixedLayout: fixed)
    }

    /// A made-up .rels path whose targets resolve relative to the folder `file` is in.
    static func navFolderRels(_ file: String) -> String {
        let dir = (file as NSString).deletingLastPathComponent
        return dir.isEmpty ? "_/_" : dir + "/_/_"
    }

    /// (href, text) for every link in the nav document's table of contents.
    static func navLinks(_ xhtml: String) -> [(String, String)] {
        let nodes = HTMLParser.parse(xhtml)
        var out: [(String, String)] = []
        func text(_ nodes: [HTMLNode]) -> String {
            nodes.map { n -> String in
                switch n {
                case .text(let t): return t
                case .element(_, _, let c): return text(c)
                }
            }.joined()
        }
        func walk(_ nodes: [HTMLNode], inTOC: Bool) {
            for n in nodes {
                guard case .element(let name, let attrs, let children) = n else { continue }
                let type = attrs["epub:type"] ?? attrs["role"] ?? ""
                if name == "nav", !type.contains("toc") && !type.isEmpty { continue }
                let toc = inTOC || (name == "nav" && (type.contains("toc") || type.isEmpty))
                if toc, name == "a", let href = attrs["href"] {
                    let label = HTMLMarkdown.collapse(text(children)).trimmingCharacters(in: .whitespaces)
                    if !label.isEmpty { out.append((href, label)) }
                }
                walk(children, inTOC: toc)
            }
        }
        walk(nodes, inTOC: false)
        return out
    }
}
