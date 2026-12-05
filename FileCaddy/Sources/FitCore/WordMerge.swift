import Foundation

/// Merge Word Documents: our own .docx merge on the package readers. The first document is the
/// base (its styles, settings, theme and page setup win on clashes); each later document's body is
/// appended after a page or section break, with its pictures, links, headers and footers copied in
/// under new relationship ids, its missing styles and its list definitions added (renumbered), and
/// its footnotes and endnotes carried over.
public enum WordMerge {
    public enum Break: String, Sendable, CaseIterable {
        /// A new section on a new page: each document keeps its own page size, margins, headers and footers.
        case section
        /// A page break: one section, laid out like the first document.
        case page
        /// Run on without a break.
        case none
    }

    public struct Result: Sendable {
        public var data: Data
        public var paragraphs: Int
        public var pictures: Int
        public var notes: [String]
    }

    public enum Failure: Error, Equatable {
        case notWord(String)
        case unsupported(String, String)
        case damaged(String, String)
    }

    static let wNamespace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let relNamespace = "http://schemas.openxmlformats.org/package/2006/relationships"
    static let relTypeBase = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"

    struct Relationship: Equatable {
        var id: String
        var type: String
        var target: String
        var external: Bool

        var shortType: String { type.split(separator: "/").last.map(String.init) ?? type }
    }

    /// One input package, opened.
    struct Source {
        let name: String
        let zip: PackageZipReader
        let mainPath: String
        let relsPath: String
        let rels: [Relationship]
        let document: String
        let contentTypes: ContentTypes

        func part(_ path: String) throws -> Data? {
            do { return try zip.data(named: path) } catch { throw Failure.damaged(name, "a part couldn't be read") }
        }

        func text(_ path: String) throws -> String? {
            try part(path).map { String(decoding: $0, as: UTF8.self) }
        }

        func target(ofType type: String) -> String? {
            rels.first { !$0.external && $0.shortType == type }.flatMap { OfficePackage.resolve(target: $0.target, relationshipsPath: relsPath) }
        }

        init(name: String, zip: PackageZipReader) throws {
            self.name = name
            self.zip = zip
            guard zip.contains("[Content_Types].xml") else { throw Failure.notWord(name) }
            func read(_ path: String) throws -> Data? {
                do { return try zip.data(named: path) } catch { throw Failure.damaged(name, "a part couldn't be read") }
            }
            var main = "word/document.xml"
            if let data = try read("_rels/.rels") {
                let top = WordMerge.parseRelationships(data)
                if let office = top.first(where: { $0.shortType == "officeDocument" && !$0.external }),
                   let path = OfficePackage.resolve(target: office.target, relationshipsPath: "_rels/.rels") {
                    main = path
                }
            }
            guard let docData = try read(main) else { throw Failure.notWord(name) }
            let doc = String(decoding: docData, as: UTF8.self)
            guard doc.contains(WordMerge.wNamespace), doc.contains("<w:body") else {
                if doc.contains("purl.oclc.org/ooxml") {
                    throw Failure.unsupported(name, "it's saved as Strict Open XML")
                }
                throw Failure.notWord(name)
            }
            mainPath = main
            relsPath = WordMerge.relationshipsPath(for: main)
            rels = try read(relsPath).map(WordMerge.parseRelationships) ?? []
            document = doc
            contentTypes = ContentTypes(try read("[Content_Types].xml") ?? Data())
        }
    }

    // MARK: Merging

    public static func merge(_ inputs: [(name: String, data: Data)], breakType: Break) throws -> Result {
        var sources: [Source] = []
        for input in inputs {
            let zip: PackageZipReader
            do { zip = try PackageZipReader(data: input.data) } catch { throw Failure.notWord(input.name) }
            sources.append(try Source(name: input.name, zip: zip))
        }
        guard let base = sources.first else { throw Failure.notWord("") }

        var state = try State(base: base)
        for (k, source) in sources.enumerated().dropFirst() {
            try state.append(source, index: k, breakType: breakType)
        }
        return try state.finish(breakType: breakType)
    }

    /// The document being built: the first package with changes.
    struct State {
        let base: Source
        var parts: [String: Data] = [:]
        var order: [String] = []
        var types: ContentTypes
        var docRels: [Relationship]
        var rootTag: String
        var body: String
        var finalSection: String
        var stylesPath: String?
        var styles: String?
        var numberingPath: String?
        var numbering: String?
        var notes: [String: (path: String, xml: String)] = [:]
        var noteRels: [String: [Relationship]] = [:]
        var tail: String
        var leftOutComments = false
        var leftOutOther = Set<String>()
        var nextRelID = 1
        /// Parts already copied from the document being appended (old name → new name).
        var copied: [String: String] = [:]
        var copiedIndex = -1

        init(base: Source) throws {
            self.base = base
            for e in base.zip.entries where !e.isDirectory { order.append(e.name) }
            types = base.contentTypes
            docRels = base.rels
            let split = try WordMerge.splitDocument(base.document, name: base.name)
            rootTag = split.root
            body = split.body
            finalSection = split.section
            tail = split.tail
            stylesPath = base.target(ofType: "styles")
            styles = try stylesPath.flatMap { try base.text($0) }
            numberingPath = base.target(ofType: "numbering")
            numbering = try numberingPath.flatMap { try base.text($0) }
            for kind in ["footnotes", "endnotes"] {
                if let path = base.target(ofType: kind), let xml = try base.text(path) {
                    notes[kind] = (path, xml)
                    noteRels[kind] = try base.part(WordMerge.relationshipsPath(for: path)).map(WordMerge.parseRelationships) ?? []
                }
            }
        }

        mutating func newRelID() -> String {
            defer { nextRelID += 1 }
            return "rIdFCm\(nextRelID)"
        }

        var mainDirectory: String { (base.mainPath as NSString).deletingLastPathComponent }

        mutating func append(_ source: Source, index k: Int, breakType: Break) throws {
            let split = try WordMerge.splitDocument(source.document, name: source.name)
            rootTag = WordMerge.mergeNamespaces(into: rootTag, from: split.root)
            var content = split.body
            if breakType == .section { content += split.section }

            // Comments aren't carried over: their marks are taken out so nothing points nowhere.
            let withoutComments = WordMerge.removingComments(content)
            if withoutComments != content { leftOutComments = true }
            content = withoutComments

            // Lists, then styles (styles can refer to lists).
            let numberingMap = try mergeNumbering(from: source)
            content = WordMerge.replacingNumbers(in: content, pattern: "(<w:numId w:val=\")(\\d+)(\")", map: numberingMap)
            try mergeStyles(from: source, numberingMap: numberingMap)

            // Footnotes and endnotes.
            for (kind, element, reference) in [("footnotes", "footnote", "footnoteReference"), ("endnotes", "endnote", "endnoteReference")] {
                let map = try mergeNotes(kind: kind, element: element, from: source, index: k)
                content = WordMerge.replacingNumbers(in: content, pattern: "(<w:\(reference)\\b[^>]*\\bw:id=\")(-?\\d+)(\")", map: map)
            }

            // Ids that must stay unique: bookmarks and drawing object ids.
            content = WordMerge.offsetNumbers(in: content, pattern: "(<w:bookmark(?:Start|End)\\b[^>]*\\bw:id=\")(\\d+)(\")", by: k * 100_000)
            content = WordMerge.offsetNumbers(in: content, pattern: "(<wp:docPr\\b[^>]*\\sid=\")(\\d+)(\")", by: k * 100_000)

            // Pictures, links, headers and footers: copied in under new relationship ids.
            var rels = docRels
            content = try importReferences(in: content, source: source, sourceRels: source.rels, sourceRelsPath: source.relsPath,
                                           into: &rels, fromDirectory: mainDirectory, index: k)
            docRels = rels

            switch breakType {
            case .section:
                body += "<w:p><w:pPr>\(WordMerge.nextPageSection(finalSection))</w:pPr></w:p>"
                body += WordMerge.stripTrailingSection(content, section: split.section)
                finalSection = WordMerge.trailingSection(of: content, original: split.section) ?? finalSection
            case .page:
                body += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>" + content
            case .none:
                body += content
            }
        }

        // MARK: Parts

        /// Copies the parts the content's relationship ids point at, and returns the content using new ids.
        mutating func importReferences(in content: String, source: Source, sourceRels: [Relationship], sourceRelsPath: String,
                                       into rels: inout [Relationship], fromDirectory: String, index k: Int) throws -> String {
            let used = WordMerge.relationshipIDs(in: content)
            guard !used.isEmpty else { return content }
            var map: [String: String] = [:]
            let shared: Set<String> = ["styles", "numbering", "settings", "webSettings", "fontTable", "theme", "footnotes", "endnotes",
                                       "comments", "commentsExtended", "commentsIds", "people", "customXml", "glossaryDocument"]
            for id in used {
                guard let rel = sourceRels.first(where: { $0.id == id }) else { continue }
                if rel.external {
                    let newID = newRelID()
                    rels.append(Relationship(id: newID, type: rel.type, target: rel.target, external: true))
                    map[id] = newID
                    continue
                }
                if shared.contains(rel.shortType) {
                    if let mine = docRels.first(where: { $0.shortType == rel.shortType }) { map[id] = mine.id } else { leftOutOther.insert(rel.shortType) }
                    continue
                }
                guard let path = OfficePackage.resolve(target: rel.target, relationshipsPath: sourceRelsPath) else { continue }
                if copiedIndex != k { copied = [:]; copiedIndex = k }
                var memo = copied
                let copiedPath = try copyPart(path, from: source, index: k, copied: &memo)
                copied = memo
                guard let newPath = copiedPath else { continue }
                let newID = newRelID()
                rels.append(Relationship(id: newID, type: rel.type, target: WordMerge.relativePath(from: fromDirectory, to: newPath), external: false))
                map[id] = newID
            }
            return WordMerge.replacingRelationshipIDs(in: content, map: map)
        }

        /// Copies a part (and the parts it points at) under a new name. Returns the new name.
        mutating func copyPart(_ path: String, from source: Source, index k: Int, copied: inout [String: String]) throws -> String? {
            if let done = copied[path] { return done }
            guard let data = try source.part(path) else { return nil }
            let ns = path as NSString
            let dir = ns.deletingLastPathComponent
            var candidate = (dir.isEmpty ? "" : dir + "/") + "fc\(k)-" + ns.lastPathComponent
            var n = 2
            while parts[candidate] != nil || order.contains(candidate) {
                candidate = (dir.isEmpty ? "" : dir + "/") + "fc\(k)-\(n)-" + ns.lastPathComponent
                n += 1
            }
            copied[path] = candidate
            parts[candidate] = data
            order.append(candidate)
            if let type = source.contentTypes.overrides["/" + path] {
                types.overrides["/" + candidate] = type
            }
            let ext = ns.pathExtension.lowercased()
            if !ext.isEmpty, types.overrides["/" + candidate] == nil, types.defaults[ext] == nil {
                types.defaults[ext] = source.contentTypes.defaults[ext] ?? OfficePackage.mimeType(forExtension: ext)
            }
            // The part's own relationships (a header's pictures).
            let relsPath = WordMerge.relationshipsPath(for: path)
            if let relsData = try source.part(relsPath) {
                var rels: [Relationship] = []
                for rel in WordMerge.parseRelationships(relsData) {
                    if rel.external { rels.append(rel); continue }
                    guard let target = OfficePackage.resolve(target: rel.target, relationshipsPath: relsPath),
                          let newTarget = try copyPart(target, from: source, index: k, copied: &copied) else { continue }
                    rels.append(Relationship(id: rel.id, type: rel.type, target: WordMerge.relativePath(from: (candidate as NSString).deletingLastPathComponent, to: newTarget), external: false))
                }
                let newRels = WordMerge.relationshipsPath(for: candidate)
                parts[newRels] = Data(WordMerge.renderRelationships(rels).utf8)
                order.append(newRels)
            }
            return candidate
        }

        // MARK: Styles and lists

        mutating func mergeStyles(from source: Source, numberingMap: [Int: Int]) throws {
            guard let path = source.target(ofType: "styles"), let theirs = try source.text(path) else { return }
            guard var mine = styles else {
                // The first document has no styles part: take the other one's whole.
                let newPath = stylesPath ?? "word/styles.xml"
                styles = WordMerge.replacingNumbers(in: theirs, pattern: "(<w:numId w:val=\")(\\d+)(\")", map: numberingMap)
                stylesPath = newPath
                addSharedPart(newPath, type: "styles", contentType: "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml")
                return
            }
            let have = Set(WordMerge.blocks("style", in: mine).compactMap { WordMerge.attribute("w:styleId", inTagOf: $0) })
            var added = ""
            for block in WordMerge.blocks("style", in: theirs) {
                guard let id = WordMerge.attribute("w:styleId", inTagOf: block), !have.contains(id) else { continue }
                added += WordMerge.replacingNumbers(in: block, pattern: "(<w:numId w:val=\")(\\d+)(\")", map: numberingMap)
            }
            guard !added.isEmpty, let end = mine.range(of: "</w:styles>", options: .backwards) else { return }
            mine.insert(contentsOf: added, at: end.lowerBound)
            if let open = WordMerge.rootTag(of: mine), let theirOpen = WordMerge.rootTag(of: theirs) {
                mine = mine.replacingOccurrences(of: open, with: WordMerge.mergeNamespaces(into: open, from: theirOpen))
            }
            styles = mine
        }

        /// Adds the other document's list definitions under new numbers. Returns old → new list ids.
        mutating func mergeNumbering(from source: Source) throws -> [Int: Int] {
            guard let path = source.target(ofType: "numbering"), let theirs = try source.text(path) else { return [:] }
            if numbering == nil {
                guard let open = WordMerge.rootTag(of: theirs) else { return [:] }
                let closing = open.hasPrefix("<w:numbering") ? "</w:numbering>" : "</numbering>"
                numbering = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" + open + closing
                let newPath = numberingPath ?? "word/numbering.xml"
                numberingPath = newPath
                addSharedPart(newPath, type: "numbering", contentType: "application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml")
            }
            guard var mine = numbering else { return [:] }
            let abstractPattern = "<w:abstractNum\\b[\\s\\S]*?</w:abstractNum>"
            let numPattern = "<w:num\\b[^>]*?(?:/>|>[\\s\\S]*?</w:num>)"
            let myAbstract = WordMerge.matches(abstractPattern, in: mine).compactMap { WordMerge.attribute("w:abstractNumId", inTagOf: $0).flatMap(Int.init) }
            let myNums = WordMerge.matches(numPattern, in: mine).compactMap { WordMerge.attribute("w:numId", inTagOf: $0).flatMap(Int.init) }
            var nextAbstract = (myAbstract.max() ?? -1) + 1
            var nextNum = (myNums.max() ?? 0) + 1

            var abstractMap: [Int: Int] = [:]
            var newAbstract = ""
            for block in WordMerge.matches(abstractPattern, in: theirs) {
                guard let old = WordMerge.attribute("w:abstractNumId", inTagOf: block).flatMap(Int.init) else { continue }
                abstractMap[old] = nextAbstract
                var b = WordMerge.replacingFirstAttribute("w:abstractNumId", in: block, with: String(nextAbstract))
                // nsid ties lists together across documents; a fresh list doesn't need one.
                b = b.replacingOccurrences(of: "<w:nsid\\b[^>]*/>", with: "", options: .regularExpression)
                newAbstract += b
                nextAbstract += 1
            }
            var numMap: [Int: Int] = [:]
            var newNums = ""
            for block in WordMerge.matches(numPattern, in: theirs) {
                guard let old = WordMerge.attribute("w:numId", inTagOf: block).flatMap(Int.init) else { continue }
                numMap[old] = nextNum
                var b = WordMerge.replacingFirstAttribute("w:numId", in: block, with: String(nextNum))
                b = WordMerge.replacingNumbers(in: b, pattern: "(<w:abstractNumId w:val=\")(\\d+)(\")", map: abstractMap)
                newNums += b
                nextNum += 1
            }
            if !newAbstract.isEmpty {
                if let lastAbstract = mine.range(of: "</w:abstractNum>", options: .backwards) {
                    mine.insert(contentsOf: newAbstract, at: lastAbstract.upperBound)
                } else if let open = WordMerge.rootTag(of: mine), let r = mine.range(of: open) {
                    mine.insert(contentsOf: newAbstract, at: r.upperBound)
                }
            }
            if !newNums.isEmpty {
                if let cleanup = mine.range(of: "<w:numIdMacAtCleanup") {
                    mine.insert(contentsOf: newNums, at: cleanup.lowerBound)
                } else if let end = mine.range(of: "</w:numbering>", options: .backwards) {
                    mine.insert(contentsOf: newNums, at: end.lowerBound)
                }
            }
            if let open = WordMerge.rootTag(of: mine), let theirOpen = WordMerge.rootTag(of: theirs) {
                mine = mine.replacingOccurrences(of: open, with: WordMerge.mergeNamespaces(into: open, from: theirOpen))
            }
            numbering = mine
            numMap[0] = 0
            return numMap
        }

        /// Adds the other document's footnotes (or endnotes) under new ids. Returns old → new ids.
        mutating func mergeNotes(kind: String, element: String, from source: Source, index k: Int) throws -> [Int: Int] {
            guard let path = source.target(ofType: kind), let theirs = try source.text(path) else { return [:] }
            let pattern = "<w:\(element)\\b[^>]*?(?:/>|>[\\s\\S]*?</w:\(element)>)"
            let theirBlocks = WordMerge.matches(pattern, in: theirs)
            if notes[kind] == nil {
                // Start from their file with only the separators (notes with a w:type) in it.
                guard let open = WordMerge.rootTag(of: theirs) else { return [:] }
                let separators = theirBlocks.filter { WordMerge.attribute("w:type", inTagOf: $0) != nil }.joined()
                let newPath = "word/" + kind + ".xml"
                notes[kind] = (newPath, "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" + open + separators + "</w:\(kind)>")
                noteRels[kind] = []
                addSharedPart(newPath, type: kind, contentType: "application/vnd.openxmlformats-officedocument.wordprocessingml.\(kind)+xml")
            }
            guard let note = notes[kind] else { return [:] }
            var mine = note.xml
            let myPath = note.path
            var next = (WordMerge.matches(pattern, in: mine).compactMap { WordMerge.attribute("w:id", inTagOf: $0).flatMap(Int.init) }.max() ?? 0) + 1
            var map: [Int: Int] = [:]
            var added = ""
            let theirRelsPath = WordMerge.relationshipsPath(for: path)
            let theirRels = try source.part(theirRelsPath).map(WordMerge.parseRelationships) ?? []
            var rels = noteRels[kind] ?? []
            for block in theirBlocks where WordMerge.attribute("w:type", inTagOf: block) == nil {
                guard let old = WordMerge.attribute("w:id", inTagOf: block).flatMap(Int.init) else { continue }
                map[old] = next
                var b = WordMerge.replacingFirstAttribute("w:id", in: block, with: String(next))
                b = WordMerge.removingComments(b)
                b = try importReferences(in: b, source: source, sourceRels: theirRels, sourceRelsPath: theirRelsPath, into: &rels,
                                         fromDirectory: (myPath as NSString).deletingLastPathComponent, index: k)
                added += b
                next += 1
            }
            noteRels[kind] = rels
            if !added.isEmpty, let end = mine.range(of: "</w:\(kind)>", options: .backwards) {
                mine.insert(contentsOf: added, at: end.lowerBound)
            }
            if let open = WordMerge.rootTag(of: mine), let theirOpen = WordMerge.rootTag(of: theirs) {
                mine = mine.replacingOccurrences(of: open, with: WordMerge.mergeNamespaces(into: open, from: theirOpen))
            }
            notes[kind] = (myPath, mine)
            return map
        }

        /// A styles, numbering or notes part the first document didn't have.
        mutating func addSharedPart(_ path: String, type: String, contentType: String) {
            if !order.contains(path) { order.append(path) }
            types.overrides["/" + path] = contentType
            if !docRels.contains(where: { $0.shortType == type }) {
                docRels.append(Relationship(id: newRelID(), type: WordMerge.relTypeBase + type,
                                            target: WordMerge.relativePath(from: mainDirectory, to: path), external: false))
            }
        }

        // MARK: Writing

        func finish(breakType: Break) throws -> Result {
            let document = rootTag + "<w:body>" + body + finalSection + "</w:body>" + tail
            let xmlDeclaration = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            var out = parts
            out[base.mainPath] = Data((xmlDeclaration + document).utf8)
            out[base.relsPath] = Data(WordMerge.renderRelationships(docRels).utf8)
            if let stylesPath, let styles { out[stylesPath] = Data(styles.utf8) }
            if let numberingPath, let numbering { out[numberingPath] = Data(numbering.utf8) }
            for (kind, note) in notes {
                out[note.path] = Data(note.xml.utf8)
                if let rels = noteRels[kind], !rels.isEmpty { out[WordMerge.relationshipsPath(for: note.path)] = Data(WordMerge.renderRelationships(rels).utf8) }
            }
            var types = self.types
            // A template's main part becomes an ordinary document.
            if let main = types.overrides["/" + base.mainPath], main.contains("template.main") {
                types.overrides["/" + base.mainPath] = main.replacingOccurrences(of: "template.main", with: "document.main")
            }
            out["[Content_Types].xml"] = Data(types.rendered.utf8)

            // Everything written must still be well-formed XML.
            for (name, data) in out where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
                guard PackageXML.parse(data) != nil else { throw Failure.damaged(base.name, "the merged “\(name)” didn't come out as valid XML") }
            }

            var writer = PackageZipWriter()
            var names = ["[Content_Types].xml", "_rels/.rels"]
            for n in order where !names.contains(n) { names.append(n) }
            for n in out.keys.sorted() where !names.contains(n) { names.append(n) }
            do {
                for name in names {
                    if let data = out[name] {
                        try writer.add(name, data: data)
                    } else if let entry = base.zip.entry(named: name) {
                        try writer.copy(entry, from: base.zip)
                    }
                }
            } catch let e as PackageZipError {
                throw Failure.damaged(base.name, "\(e)")
            }

            var messages: [String] = []
            if leftOutComments { messages.append("Comments in the later documents were left out.") }
            if breakType != .section {
                messages.append("The page size, margins, headers and footers of the first document are used throughout.")
            }
            let paragraphs = WordMerge.count("<w:p[ >]", in: body)
            let pictures = names.filter { $0.contains("/media/") }.count
            return Result(data: writer.finish(), paragraphs: paragraphs, pictures: pictures, notes: messages)
        }
    }

    // MARK: Document XML

    /// The document's root tag, its body (without the last section), the last section and what follows the body.
    static func splitDocument(_ xml: String, name: String) throws -> (root: String, body: String, section: String, tail: String) {
        guard let root = rootTag(of: xml), let rootRange = xml.range(of: root),
              let bodyOpen = xml.range(of: "<w:body>") ?? xml.range(of: "<w:body "),
              let bodyEnd = xml.range(of: "</w:body>", options: .backwards) else {
            throw Failure.notWord(name)
        }
        _ = rootRange
        guard let bodyStart = xml[bodyOpen.lowerBound...].firstIndex(of: ">") else { throw Failure.notWord(name) }
        var body = String(xml[xml.index(after: bodyStart)..<bodyEnd.lowerBound])
        var section = ""
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("</w:sectPr>"), let start = body.range(of: "<w:sectPr", options: .backwards) {
            section = String(body[start.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            body = String(body[..<start.lowerBound])
        } else if trimmed.hasSuffix("/>"), let start = body.range(of: "<w:sectPr", options: .backwards),
                  body[start.lowerBound...].filter({ $0 == "<" }).count == 1 {
            section = String(body[start.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            body = String(body[..<start.lowerBound])
        }
        let tail = String(xml[bodyEnd.upperBound...])
        return (root, body, section, tail)
    }

    /// The last section of appended content (it carries the new relationship ids), or nil.
    static func trailingSection(of content: String, original: String) -> String? {
        guard !original.isEmpty, let start = content.range(of: "<w:sectPr", options: .backwards) else { return nil }
        return String(content[start.lowerBound...])
    }

    static func stripTrailingSection(_ content: String, section: String) -> String {
        guard !section.isEmpty, let start = content.range(of: "<w:sectPr", options: .backwards) else { return content }
        return String(content[..<start.lowerBound])
    }

    /// A section's properties as a "next page" section break that ends the previous document.
    static func nextPageSection(_ section: String) -> String {
        guard !section.isEmpty else { return "<w:sectPr><w:type w:val=\"nextPage\"/></w:sectPr>" }
        var s = section.replacingOccurrences(of: "<w:type\\b[^>]*/>", with: "", options: .regularExpression)
        if s.hasSuffix("/>") && !s.contains("</w:sectPr>") {
            s = String(s.dropLast(2)) + "></w:sectPr>"
        }
        let type = "<w:type w:val=\"nextPage\"/>"
        // Schema order: header/footer references, footnote and endnote settings, then the type.
        let after = ["<w:pgSz", "<w:pgMar", "<w:paperSrc", "<w:pgBorders", "<w:lnNumType", "<w:pgNumType", "<w:cols",
                     "<w:formProt", "<w:vAlign", "<w:noEndnote", "<w:titlePg", "<w:textDirection", "<w:bidi", "<w:rtlGutter",
                     "<w:docGrid", "<w:printerSettings", "<w:sectPrChange", "</w:sectPr>"]
        for marker in after {
            if let r = s.range(of: marker) {
                s.insert(contentsOf: type, at: r.lowerBound)
                return s
            }
        }
        return s
    }

    static func rootTag(of xml: String) -> String? {
        var rest = xml[...]
        while let lt = rest.firstIndex(of: "<") {
            let next = rest.index(after: lt)
            guard next < rest.endIndex else { return nil }
            let c = rest[next]
            guard let gt = rest[lt...].firstIndex(of: ">") else { return nil }
            if c == "?" || c == "!" {
                rest = rest[rest.index(after: gt)...]
                continue
            }
            return String(rest[lt...gt])
        }
        return nil
    }

    /// `into` with any namespace declarations (and mc:Ignorable prefixes) from `other` that it lacks.
    static func mergeNamespaces(into tag: String, from other: String) -> String {
        func declarations(_ t: String) -> [(String, String)] {
            matches("\\sxmlns(:[A-Za-z0-9_]+)?=\"[^\"]*\"", in: t).compactMap { d in
                let parts = d.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1).map(String.init)
                return parts.count == 2 ? (parts[0], parts[1]) : nil
            }
        }
        let mine = Set(declarations(tag).map(\.0))
        var addition = ""
        for (name, value) in declarations(other) where !mine.contains(name) {
            addition += " \(name)=\(value)"
        }
        var result = tag
        if !addition.isEmpty {
            let insertAt = result.hasSuffix("/>") ? result.index(result.endIndex, offsetBy: -2) : result.index(before: result.endIndex)
            result.insert(contentsOf: addition, at: insertAt)
        }
        // mc:Ignorable lists prefixes an older reader may skip; keep the union.
        if let theirs = attribute("mc:Ignorable", inTagOf: other) {
            let declared = Set(declarations(result).map { $0.0.replacingOccurrences(of: "xmlns:", with: "") })
            let current = attribute("mc:Ignorable", inTagOf: result)
            var list = (current ?? "").split(separator: " ").map(String.init)
            for p in theirs.split(separator: " ").map(String.init) where !list.contains(p) && declared.contains(p) { list.append(p) }
            if let current {
                result = result.replacingOccurrences(of: "mc:Ignorable=\"\(current)\"", with: "mc:Ignorable=\"\(list.joined(separator: " "))\"")
            } else if !list.isEmpty, declared.contains("mc") {
                let insertAt = result.hasSuffix("/>") ? result.index(result.endIndex, offsetBy: -2) : result.index(before: result.endIndex)
                result.insert(contentsOf: " mc:Ignorable=\"\(list.joined(separator: " "))\"", at: insertAt)
            }
        }
        return result
    }

    static func removingComments(_ xml: String) -> String {
        var s = xml.replacingOccurrences(of: "<w:comment(?:RangeStart|RangeEnd|Reference)\\b[^>]*/>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "<w15:commentEx\\b[^>]*/>", with: "", options: .regularExpression)
        return s
    }

    // MARK: Relationships

    static func relationshipsPath(for part: String) -> String {
        let ns = part as NSString
        let dir = ns.deletingLastPathComponent
        return (dir.isEmpty ? "" : dir + "/") + "_rels/" + ns.lastPathComponent + ".rels"
    }

    static func parseRelationships(_ data: Data) -> [Relationship] {
        guard let root = PackageXML.parse(data) else { return [] }
        return root.all("Relationship").compactMap { e in
            guard let id = e.attribute("Id"), let target = e.attribute("Target") else { return nil }
            return Relationship(id: id, type: e.attribute("Type") ?? "", target: target, external: e.attribute("TargetMode") == "External")
        }
    }

    static func renderRelationships(_ rels: [Relationship]) -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Relationships xmlns=\"\(relNamespace)\">"
        for r in rels {
            s += "<Relationship Id=\"\(PackageXML.escape(r.id))\" Type=\"\(PackageXML.escape(r.type))\" Target=\"\(PackageXML.escape(r.target))\""
            if r.external { s += " TargetMode=\"External\"" }
            s += "/>"
        }
        return s + "</Relationships>"
    }

    /// Relationship ids used in a piece of XML (r:id, r:embed, r:link and the like).
    static func relationshipIDs(in xml: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for m in matches("\\br:[A-Za-z]+=\"[^\"]+\"", in: xml) {
            guard let q = m.firstIndex(of: "\"") else { continue }
            let value = String(m[m.index(after: q)...].dropLast())
            if seen.insert(value).inserted { out.append(value) }
        }
        return out
    }

    static func replacingRelationshipIDs(in xml: String, map: [String: String]) -> String {
        guard !map.isEmpty, let re = try? NSRegularExpression(pattern: "(\\br:[A-Za-z]+=\")([^\"]+)(\")") else { return xml }
        return replace(re, in: xml) { groups in
            groups[1] + (map[groups[2]] ?? groups[2]) + groups[3]
        }
    }

    /// Replaces the number in group 2 of every match through `map` (numbers not in it stay).
    static func replacingNumbers(in xml: String, pattern: String, map: [Int: Int]) -> String {
        guard !map.isEmpty, let re = try? NSRegularExpression(pattern: pattern) else { return xml }
        return replace(re, in: xml) { g in
            let n = Int(g[2]).flatMap { map[$0] }.map(String.init) ?? g[2]
            return g[1] + n + g[3]
        }
    }

    static func offsetNumbers(in xml: String, pattern: String, by offset: Int) -> String {
        guard offset != 0, let re = try? NSRegularExpression(pattern: pattern) else { return xml }
        return replace(re, in: xml) { g in g[1] + (Int(g[2]).map { String($0 + offset) } ?? g[2]) + g[3] }
    }

    static func replace(_ re: NSRegularExpression, in s: String, _ make: ([String]) -> String) -> String {
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            var groups: [String] = []
            for g in 0..<m.numberOfRanges {
                let r = m.range(at: g)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            out += make(groups)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    static func count(_ pattern: String, in s: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return re.numberOfMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    /// Every `<w:name …>…</w:name>` (or self-closing) element, for elements that don't nest.
    static func blocks(_ name: String, in xml: String) -> [String] {
        matches("<w:\(name)\\b[^>]*?(?:/>|>[\\s\\S]*?</w:\(name)>)", in: xml)
    }

    /// An attribute of an element's opening tag.
    static func attribute(_ name: String, inTagOf element: String) -> String? {
        guard let end = element.firstIndex(of: ">") else { return nil }
        let tag = element[...end]
        guard let r = tag.range(of: " \(name)=\"") ?? tag.range(of: "\n\(name)=\"") ?? tag.range(of: "\t\(name)=\""),
              let close = tag[r.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(tag[r.upperBound..<close])
    }

    static func replacingFirstAttribute(_ name: String, in element: String, with value: String) -> String {
        guard let end = element.firstIndex(of: ">"), let r = element[...end].range(of: " \(name)=\""),
              let close = element[r.upperBound...].firstIndex(of: "\"") else { return element }
        var s = element
        s.replaceSubrange(r.upperBound..<close, with: value)
        return s
    }

    /// Where `path` is, written relative to the folder `from` ("word" + "word/media/a.png" → "media/a.png").
    static func relativePath(from dir: String, to path: String) -> String {
        let a = dir.split(separator: "/").map(String.init)
        let b = path.split(separator: "/").map(String.init)
        var common = 0
        while common < a.count, common < b.count - 1, a[common] == b[common] { common += 1 }
        let ups = Array(repeating: "..", count: a.count - common)
        return (ups + b[common...]).joined(separator: "/")
    }

    // MARK: Content types

    struct ContentTypes {
        var defaults: [String: String] = [:]
        var overrides: [String: String] = [:]
        var defaultOrder: [String] = []

        init(_ data: Data) {
            guard let root = PackageXML.parse(data) else { return }
            for d in root.all("Default") {
                if let ext = d.attribute("Extension")?.lowercased(), let type = d.attribute("ContentType") {
                    if defaults[ext] == nil { defaultOrder.append(ext) }
                    defaults[ext] = type
                }
            }
            for o in root.all("Override") {
                if let part = o.attribute("PartName"), let type = o.attribute("ContentType") { overrides[part] = type }
            }
        }

        var rendered: String {
            var s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            var exts = defaultOrder.filter { defaults[$0] != nil }
            for e in defaults.keys.sorted() where !exts.contains(e) { exts.append(e) }
            for e in exts { s += "<Default Extension=\"\(PackageXML.escape(e))\" ContentType=\"\(PackageXML.escape(defaults[e] ?? ""))\"/>" }
            for p in overrides.keys.sorted() { s += "<Override PartName=\"\(PackageXML.escape(p))\" ContentType=\"\(PackageXML.escape(overrides[p] ?? ""))\"/>" }
            return s + "</Types>"
        }
    }
}

extension WordMerge.Failure {
    /// The failure in plain words for the tool.
    public var failure: ToolFailure {
        switch self {
        case .notWord(let name):
            return ToolFailure("“\(name)” isn't a Word document (.docx).",
                               suggestion: "Old .doc files and other formats can be turned into .docx with Convert Documents first.")
        case .unsupported(let name, let why):
            return ToolFailure("FileCaddy can't merge “\(name)”: \(why).", suggestion: "Open it in Word or Pages and save it as an ordinary .docx, then try again.")
        case .damaged(let name, let why):
            return ToolFailure("Couldn't merge “\(name)”: \(why).", suggestion: "Open it in Word or Pages and save a fresh copy, then try again.")
        }
    }
}
