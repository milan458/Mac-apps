import FitCore
import Foundation

/// Convert Data Formats: JSON, YAML, XML, property lists and CSV into each other. Every format
/// is read into one tree (`DataNode`) and written back out by `DataConvert` (FitCore): our own
/// JSON and YAML code (key order kept, line and column on errors), Foundation's XML parser and
/// property list writer.
public struct ConvertDataFormatsTool: FileTool {
    public struct Options: ToolOptions {
        /// "json", "yaml", "xml", "plist" or "csv".
        public var format: String = "yaml"
        /// JSON: indented over several lines (off writes it on one line).
        public var prettyPrint: Bool = true
        public var sortKeys: Bool = false
        /// Property list: "xml" (readable) or "binary" (smaller).
        public var plistFormat: String = "xml"
        /// XML: the outer element's name.
        public var rootName: String = "root"
        /// From CSV: "12" becomes a number and "true" true.
        public var detectTypes: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var json = Options(); json.format = "json"
            var xml = Options(); xml.format = "xml"
            var plist = Options(); plist.format = "plist"
            var csv = Options(); csv.format = "csv"
            return [
                ToolPreset("YAML", detail: "Readable config files", Options()),
                ToolPreset("JSON", detail: "Indented, key order kept", json),
                ToolPreset("XML", detail: "Elements named after keys", xml),
                ToolPreset("Property list", detail: "Apple's .plist", plist),
                ToolPreset("CSV", detail: "A list of records as a table", csv),
            ]
        }
    }

    public static let extensions: Set<String> = ["json", "geojson", "yaml", "yml", "xml", "plist", "csv", "tsv"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "convert-data-formats", name: "Convert Data Formats",
                       summary: "Turn JSON, YAML, XML, property lists and CSV into each other.",
                       categories: [.files], accepts: [.other],
                       keywords: ["json", "yaml", "yml", "xml", "plist", "property list", "csv", "convert", "json to yaml",
                                  "yaml to json", "xml to json", "json to csv", "config", "data"],
                       pickerRank: 66)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard let from = DataFormat.of(extension: input.pathExtension) else {
            throw ToolFailure("Convert Data Formats takes .json, .yaml, .xml, .plist and .csv files, and “\(input.lastPathComponent)” isn't one.",
                              suggestion: "For spreadsheets, use Convert Spreadsheets.")
        }
        guard let to = DataFormat(rawValue: o.format.lowercased()) else {
            throw ToolFailure("“\(o.format)” isn't a format this tool makes.", suggestion: "Use json, yaml, xml, plist or csv.")
        }
        guard ["xml", "binary"].contains(o.plistFormat.lowercased()) else {
            throw ToolFailure("“\(o.plistFormat)” isn't a property list format.", suggestion: "Use xml or binary.")
        }
        var options = DataConvert.Options()
        options.jsonIndent = o.prettyPrint ? "  " : nil
        options.sortKeys = o.sortKeys
        options.binaryPlist = o.plistFormat.lowercased() == "binary"
        options.detectTypes = o.detectTypes
        let root = o.rootName.trimmingCharacters(in: .whitespaces)
        options.xmlRoot = root.isEmpty ? "root" : root

        let data = try DataTools.read(input)
        // The same format is still useful for JSON (re-indent), plists (XML ⇄ binary) and sorting keys.
        if from == to && !(to == .plist || to == .json || o.sortKeys) {
            throw ToolSkip("It's already \(to.title). Choose a different format to convert to.")
        }
        let node: DataNode
        do { node = try DataConvert.read(data, as: from, options: options) } catch let e as DataFormatError {
            throw DataTools.failure(e, file: input, format: from.title)
        }
        job.progress(0.5)
        try Task.checkCancellation()
        var notes: [String] = []
        let out = try DataConvert.write(node, as: to, options: options, notes: &notes)
        let suffix = from == to ? "-converted" : ""
        let file = job.output(for: input, suffix: suffix, ext: to.fileExtension)
        try DataTools.write(out, to: file)
        if from == .xml && to != .xml && Self.hasMarkedKeys(node) {
            notes.append("XML attributes became keys starting with @, and text beside elements a #text key.")
        }
        job.progress(1)
        let detail = to == .plist ? (options.binaryPlist ? "Binary property list" : "XML property list") : to.title
        return ToolProduct(file: file, notes: notes, detail: detail)
    }

    /// Whether any key came from an XML attribute ("@id") or mixed text ("#text").
    static func hasMarkedKeys(_ node: DataNode) -> Bool {
        switch node {
        case .object(let members):
            return members.contains { $0.key.hasPrefix("@") || $0.key == "#text" || hasMarkedKeys($0.value) }
        case .array(let items):
            return items.contains(where: hasMarkedKeys)
        default:
            return false
        }
    }
}
