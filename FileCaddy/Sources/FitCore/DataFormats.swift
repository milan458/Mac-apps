import Foundation

/// Convert Data Formats: JSON, YAML, XML, property lists and CSV, all through `DataNode`.
public enum DataFormat: String, Sendable, CaseIterable {
    case json, yaml, xml, plist, csv

    public var title: String {
        switch self {
        case .json: return "JSON"
        case .yaml: return "YAML"
        case .xml: return "XML"
        case .plist: return "property list"
        case .csv: return "CSV"
        }
    }

    public var fileExtension: String { rawValue }

    public static func of(extension ext: String) -> DataFormat? {
        switch ext.lowercased() {
        case "json", "geojson", "jsonc": return .json
        case "yaml", "yml": return .yaml
        case "xml": return .xml
        case "plist": return .plist
        case "csv", "tsv": return .csv
        default: return nil
        }
    }
}

public enum DataConvert {
    public struct Options: Sendable {
        /// JSON: indented (nil writes it on one line).
        public var jsonIndent: String? = "  "
        public var sortKeys = false
        /// XML: the outer element's name when the data doesn't name one.
        public var xmlRoot = "root"
        public var binaryPlist = false
        /// CSV in: the first row names the columns. Out: always written.
        public var csvHeader = true
        /// CSV in: "12" becomes a number and "true" a boolean.
        public var detectTypes = true
        public var csvDelimiter: Character = ","
        public init() {}
    }

    /// Reads a file's bytes in the given format.
    public static func read(_ data: Data, as format: DataFormat, options: Options = Options()) throws -> DataNode {
        switch format {
        case .json: return try JSONText.parse(data)
        case .yaml: return try YAMLText.parse(data)
        case .xml:
            let tree = try XMLTree.parse(data)
            if tree.name == "plist" { return try PlistData.node(from: tree) }
            return XMLTree.node(from: tree)
        case .plist: return try PlistData.read(data)
        case .csv:
            guard let decoded = CSV.decode(data) else { throw DataFormatError("This CSV file isn't readable text.") }
            let table = CSV.parse(decoded.text)
            return CSVData.node(from: [table.header] + table.rows, header: options.csvHeader, detectTypes: options.detectTypes)
        }
    }

    /// Writes a tree in the given format. `notes` collects anything that couldn't be kept exactly.
    public static func write(_ node: DataNode, as format: DataFormat, options: Options = Options(), notes: inout [String]) throws -> Data {
        switch format {
        case .json: return Data(JSONText.format(node, indent: options.jsonIndent, sortKeys: options.sortKeys).utf8)
        case .yaml: return Data(YAMLText.format(options.sortKeys ? sorted(node) : node).utf8)
        case .xml: return Data(XMLTree.document(from: options.sortKeys ? sorted(node) : node, rootName: options.xmlRoot).utf8)
        case .plist: return try PlistData.write(options.sortKeys ? sorted(node) : node, binary: options.binaryPlist, notes: &notes)
        case .csv:
            let rows = CSVData.rows(from: node)
            if rows.flattened { notes.append("Nested values became columns named like “address.city”.") }
            return Data(CSV.format(rows.table, delimiter: options.csvDelimiter).utf8)
        }
    }

    static func sorted(_ node: DataNode) -> DataNode {
        switch node {
        case .object(let m): return .object(m.sorted { $0.key < $1.key }.map { DataMember($0.key, sorted($0.value)) })
        case .array(let a): return .array(a.map(sorted))
        default: return node
        }
    }
}

// MARK: - XML

/// An XML element and what's inside it, read with Foundation's parser.
public final class XMLTree {
    public let name: String
    public var attributes: [(String, String)]
    public var children: [XMLTree] = []
    public var text = ""

    init(name: String, attributes: [(String, String)]) {
        self.name = name
        self.attributes = attributes
    }

    public static func parse(_ data: Data) throws -> XMLTree {
        var stack: [XMLTree] = []
        var root: XMLTree?
        // Some XMLParser builds (Linux) recover from a wrong closing tag instead of failing, so
        // check the nesting here too.
        var mismatched = false
        let reader = XMLEventReader(start: { name, attrs in
            let node = XMLTree(name: name, attributes: attrs.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
            if let parent = stack.last { parent.children.append(node) } else if root == nil { root = node }
            stack.append(node)
        }, end: { name in
            if stack.last?.name != name { mismatched = true }
            _ = stack.popLast()
        }, text: { s in
            stack.last?.text += s
        })
        let ok = reader.parse(data)
        guard ok, !mismatched, stack.isEmpty, let root else {
            let detail = reader.error?.localizedDescription ?? ""
            let message = detail.isEmpty || detail.contains("error") ? "This XML isn't well formed (a tag may be missing or mistyped)." : "This XML isn't well formed: \(detail)."
            throw DataFormatError(message, line: reader.errorLine, column: reader.errorColumn)
        }
        return root
    }

    /// Attributes become "@name", repeated elements become a list, text next to elements is "#text".
    /// An element with only text is that text.
    public static func node(from root: XMLTree) -> DataNode {
        .object([DataMember(root.name, value(of: root))])
    }

    static func value(of e: XMLTree) -> DataNode {
        let text = e.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if e.attributes.isEmpty && e.children.isEmpty { return .string(text) }
        var members = e.attributes.map { DataMember("@" + $0.0, .string($0.1)) }
        var order: [String] = []
        var groups: [String: [XMLTree]] = [:]
        for child in e.children {
            if groups[child.name] == nil { order.append(child.name) }
            groups[child.name, default: []].append(child)
        }
        for name in order {
            let list = groups[name] ?? []
            members.append(DataMember(name, list.count == 1 ? value(of: list[0]) : .array(list.map(value(of:)))))
        }
        if !text.isEmpty { members.append(DataMember("#text", .string(text))) }
        return .object(members)
    }

    /// The opposite of `node(from:)`: an object with one key is the root element; anything else
    /// goes inside `rootName`.
    public static func document(from node: DataNode, rootName: String) -> String {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        if case .object(let m) = node, m.count == 1, !m[0].key.hasPrefix("@"), m[0].key != "#text" {
            if case .array = m[0].value {
                element(elementName(rootName), .object(m), level: 0, into: &out)
            } else {
                element(elementName(m[0].key), m[0].value, level: 0, into: &out)
            }
        } else if case .array(let items) = node {
            element(elementName(rootName), .object([DataMember("item", .array(items))]), level: 0, into: &out)
        } else {
            element(elementName(rootName), node, level: 0, into: &out)
        }
        return out
    }

    private static func element(_ name: String, _ value: DataNode, level: Int, into out: inout String) {
        let pad = String(repeating: "  ", count: level)
        switch value {
        case .array(let items):
            for item in items {
                if case .array = item {
                    element(name, .object([DataMember("item", item)]), level: level, into: &out)
                } else {
                    element(name, item, level: level, into: &out)
                }
            }
        case .object(let members):
            var attrs = ""
            var text: String?
            var children: [DataMember] = []
            for m in members {
                if m.key.hasPrefix("@"), m.value.isScalar, m.key.count > 1 {
                    attrs += " \(elementName(String(m.key.dropFirst())))=\"\(XLSXWorkbook.xmlEscape(m.value.cellText))\""
                } else if m.key == "#text", m.value.isScalar {
                    text = m.value.cellText
                } else {
                    children.append(m)
                }
            }
            if children.isEmpty {
                if let text, !text.isEmpty {
                    out += "\(pad)<\(name)\(attrs)>\(XLSXWorkbook.xmlEscape(text))</\(name)>\n"
                } else {
                    out += "\(pad)<\(name)\(attrs)/>\n"
                }
                return
            }
            out += "\(pad)<\(name)\(attrs)>\n"
            if let text, !text.isEmpty { out += "\(pad)  \(XLSXWorkbook.xmlEscape(text))\n" }
            for child in children {
                element(elementName(child.key), child.value, level: level + 1, into: &out)
            }
            out += "\(pad)</\(name)>\n"
        case .null:
            out += "\(pad)<\(name)/>\n"
        default:
            let t = value.cellText
            out += t.isEmpty ? "\(pad)<\(name)/>\n" : "\(pad)<\(name)>\(XLSXWorkbook.xmlEscape(t))</\(name)>\n"
        }
    }

    /// A key made into a valid element name: "first name" → "first_name", "2024" → "_2024".
    public static func elementName(_ key: String) -> String {
        var out = ""
        for ch in key {
            if ch.isLetter || ch.isNumber || "_-.:".contains(ch) { out.append(ch) } else { out.append("_") }
        }
        if out.isEmpty { return "item" }
        if let first = out.first, !(first.isLetter || first == "_") { out = "_" + out }
        return out
    }
}

// MARK: - Property lists

public enum PlistData {
    /// Reads an XML or binary property list. Dictionaries keep the order they're written in.
    public static func read(_ data: Data) throws -> DataNode {
        var xml = data
        if data.starts(with: Array("bplist".utf8)) {
            do {
                var format = PropertyListSerialization.PropertyListFormat.binary
                let object = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
                xml = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
            } catch {
                throw DataFormatError("This property list is damaged and can't be read.")
            }
        }
        return try node(from: XMLTree.parse(xml))
    }

    static func node(from tree: XMLTree) throws -> DataNode {
        guard tree.name == "plist" else {
            throw DataFormatError("This isn't a property list (it has no <plist> at the top).")
        }
        guard let top = tree.children.first else { return .null }
        return try value(top)
    }

    static func value(_ e: XMLTree) throws -> DataNode {
        let text = e.text
        switch e.name {
        case "dict":
            var members: [DataMember] = []
            var key: String?
            for child in e.children {
                if child.name == "key" {
                    key = child.text
                } else {
                    members.append(DataMember(key ?? "", try value(child)))
                    key = nil
                }
            }
            return .object(members)
        case "array": return .array(try e.children.map(value))
        case "string": return .string(text)
        case "integer", "real":
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return DataNode.jsonNumber(t).map(DataNode.number) ?? .string(t)
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "date": return .string(text.trimmingCharacters(in: .whitespacesAndNewlines))
        case "data": return .string(text.filter { !$0.isWhitespace })
        default: throw DataFormatError("This property list has an unknown <\(e.name)> value.")
        }
    }

    /// Writes an XML property list, or binary (converted by Foundation). Plists can't hold null,
    /// so empty values are written as empty text.
    public static func write(_ node: DataNode, binary: Bool, notes: inout [String]) throws -> Data {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        out += "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        out += "<plist version=\"1.0\">\n"
        var nulls = 0
        element(node, level: 0, nulls: &nulls, into: &out)
        out += "</plist>\n"
        if nulls > 0 { notes.append("Property lists can't hold empty (null) values, so \(nulls) became empty text.") }
        let xml = Data(out.utf8)
        guard binary else { return xml }
        do {
            var format = PropertyListSerialization.PropertyListFormat.xml
            let object = try PropertyListSerialization.propertyList(from: xml, options: [], format: &format)
            return try PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0)
        } catch {
            throw DataFormatError("Couldn't make a binary property list from this data.")
        }
    }

    private static func element(_ node: DataNode, level: Int, nulls: inout Int, into out: inout String) {
        let pad = String(repeating: "\t", count: level)
        switch node {
        case .null:
            nulls += 1
            out += "\(pad)<string></string>\n"
        case .bool(let b): out += "\(pad)<\(b ? "true" : "false")/>\n"
        case .number(let n):
            let isInteger = !n.contains(".") && !n.contains("e") && !n.contains("E")
            out += isInteger ? "\(pad)<integer>\(n)</integer>\n" : "\(pad)<real>\(n)</real>\n"
        case .string(let s): out += "\(pad)<string>\(XLSXWorkbook.xmlEscape(s))</string>\n"
        case .array(let items):
            if items.isEmpty { out += "\(pad)<array/>\n"; return }
            out += "\(pad)<array>\n"
            for item in items { element(item, level: level + 1, nulls: &nulls, into: &out) }
            out += "\(pad)</array>\n"
        case .object(let members):
            if members.isEmpty { out += "\(pad)<dict/>\n"; return }
            out += "\(pad)<dict>\n"
            for m in members {
                out += "\(pad)\t<key>\(XLSXWorkbook.xmlEscape(m.key))</key>\n"
                element(m.value, level: level + 1, nulls: &nulls, into: &out)
            }
            out += "\(pad)</dict>\n"
        }
    }
}

// MARK: - CSV

public enum CSVData {
    /// Rows (header first) as a list of objects, or a list of lists without a header.
    public static func node(from rows: [[String]], header: Bool, detectTypes: Bool) -> DataNode {
        func typed(_ s: String) -> DataNode {
            guard detectTypes else { return .string(s) }
            if XLSXWorkbook.looksLikeNumber(s) { return .number(s) }
            switch s.lowercased() {
            case "true": return .bool(true)
            case "false": return .bool(false)
            default: return .string(s)
            }
        }
        guard header, let names = rows.first else {
            return .array(rows.map { .array($0.map(typed)) })
        }
        var keys: [String] = []
        var seen: [String: Int] = [:]
        let width = max(names.count, rows.dropFirst().map(\.count).max() ?? 0)
        for i in 0..<width {
            var k = i < names.count ? names[i].trimmingCharacters(in: .whitespaces) : ""
            if k.isEmpty { k = "Column \(i + 1)" }
            let n = (seen[k] ?? 0) + 1
            seen[k] = n
            keys.append(n > 1 ? "\(k) \(n)" : k)
        }
        return .array(rows.dropFirst().map { row in
            .object(keys.enumerated().map { i, k in DataMember(k, i < row.count ? typed(row[i]) : .string("")) })
        })
    }

    /// A tree as rows with a header. Lists of objects give one row each, with nested values
    /// flattened into "parent.child" columns; a list of lists is written as it is.
    public static func rows(from node: DataNode) -> (table: [[String]], flattened: Bool) {
        let items = records(node)
        if !items.isEmpty, items.allSatisfy({ if case .array(let a) = $0 { return a.allSatisfy(\.isScalar) } else { return false } }) {
            let table = items.map { item -> [String] in
                if case .array(let a) = item { return a.map(\.cellText) }
                return []
            }
            return (table, false)
        }
        var columns: [String] = []
        var index: [String: Int] = [:]
        var flattened = false
        var flatRows: [[(String, String)]] = []
        for item in items {
            var pairs: [(String, String)] = []
            flatten(item, prefix: "", into: &pairs, nested: &flattened)
            for (k, _) in pairs where index[k] == nil {
                index[k] = columns.count
                columns.append(k)
            }
            flatRows.append(pairs)
        }
        var table = [columns]
        for pairs in flatRows {
            var row = [String](repeating: "", count: columns.count)
            for (k, v) in pairs { row[index[k]!] = v }
            table.append(row)
        }
        return (table, flattened)
    }

    /// The list of records in a tree: the tree itself when it's a list, else the list it wraps
    /// ({"users": [...]} or <root><item/><item/></root>), else the tree as one record.
    static func records(_ node: DataNode) -> [DataNode] {
        var n = node
        while true {
            switch n {
            case .array(let a): return a
            case .object(let m):
                let content = m.filter { !$0.key.hasPrefix("@") }
                if content.count == 1 {
                    if case .array(let a) = content[0].value { return a }
                    if case .object = content[0].value { n = content[0].value; continue }
                }
                let lists = content.filter { member in
                    guard case .array(let a) = member.value, !a.isEmpty else { return false }
                    return a.allSatisfy { item in
                        if case .object = item { return true }
                        return false
                    }
                }
                if lists.count == 1, case .array(let a) = lists[0].value { return a }
                return [n]
            default:
                return [n]
            }
        }
    }

    private static func flatten(_ node: DataNode, prefix: String, into pairs: inout [(String, String)], nested: inout Bool) {
        switch node {
        case .object(let m):
            if !prefix.isEmpty { nested = true }
            if m.isEmpty, !prefix.isEmpty { pairs.append((prefix, "")) }
            for member in m {
                flatten(member.value, prefix: prefix.isEmpty ? member.key : "\(prefix).\(member.key)", into: &pairs, nested: &nested)
            }
        case .array(let a):
            nested = true
            if a.isEmpty { pairs.append((prefix.isEmpty ? "value" : prefix, "")) }
            for (i, item) in a.enumerated() {
                flatten(item, prefix: prefix.isEmpty ? String(i) : "\(prefix).\(i)", into: &pairs, nested: &nested)
            }
        default:
            pairs.append((prefix.isEmpty ? "value" : prefix, node.cellText))
        }
    }
}
