import FitCore
import Foundation

/// JSON Formatter: indents JSON so it's readable, squeezes it onto one line, or just checks it.
/// Uses our own parser (`JSONText`, FitCore), which keeps keys in their order, keeps numbers
/// exactly as written, and says the line and column of the first mistake in plain words.
public struct JSONFormatterTool: FileTool {
    public struct Options: ToolOptions {
        /// "pretty", "minify" or "check".
        public var action: String = "pretty"
        /// Pretty: "2", "4" or "tab".
        public var indent: String = "2"
        public var sortKeys: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var four = Options(); four.indent = "4"
            var sorted = Options(); sorted.sortKeys = true
            var minify = Options(); minify.action = "minify"
            var check = Options(); check.action = "check"
            return [
                ToolPreset("Pretty", detail: "Indented by 2 spaces", Options()),
                ToolPreset("Pretty, 4 spaces", detail: "Indented by 4 spaces", four),
                ToolPreset("Sorted keys", detail: "Indented, keys A to Z", sorted),
                ToolPreset("Minify", detail: "One line, no spaces", minify),
                ToolPreset("Check only", detail: "Says whether it's valid", check),
            ]
        }
    }

    public static let extensions: Set<String> = ["json", "geojson", "txt"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "json-formatter", name: "JSON Formatter",
                       summary: "Pretty-print, minify or check JSON, with the line and column of any mistake.",
                       categories: [.files], accepts: [.other],
                       keywords: ["json", "pretty print", "beautify", "format", "minify", "compact", "validate", "lint", "check",
                                  "sort keys", "indent", "geojson"],
                       pickerRank: 66)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard Self.extensions.contains(input.pathExtension.lowercased()) else {
            throw ToolFailure("JSON Formatter takes .json files, and “\(input.lastPathComponent)” isn't one.")
        }
        let action = o.action.lowercased()
        guard ["pretty", "minify", "check"].contains(action) else {
            throw ToolFailure("“\(o.action)” isn't something this tool does.", suggestion: "Use pretty, minify or check.")
        }
        let indent: String
        switch o.indent.lowercased() {
        case "2": indent = "  "
        case "4": indent = "    "
        case "tab": indent = "\t"
        default: throw ToolFailure("“\(o.indent)” isn't an indent.", suggestion: "Use 2, 4 or tab.")
        }

        let data = try DataTools.read(input)
        let parsed: JSONText.Parsed
        do { parsed = try JSONText.parseReport(data) } catch let e as DataFormatError {
            throw ToolFailure("“\(input.lastPathComponent)” isn't valid JSON. \(e.description)",
                              suggestion: "Fix that spot in a text editor, then try again.")
        }
        job.progress(0.6)
        var notes: [String] = []
        if !parsed.duplicateKeys.isEmpty {
            let shown = parsed.duplicateKeys.prefix(5).map { "“\($0)”" }.joined(separator: ", ")
            notes.append("Some keys appear twice in the same object, so most apps keep only the last: \(shown).")
        }

        if action == "check" {
            let summary = Self.describe(parsed.node)
            job.progress(1)
            return ToolProduct(notes: ["Valid JSON: \(summary)."] + notes, text: "Valid JSON: \(summary).", detail: "Valid")
        }

        let text = JSONText.format(parsed.node, indent: action == "minify" ? nil : indent, sortKeys: o.sortKeys)
        let out = Data(text.utf8)
        if out == data {
            throw ToolSkip(action == "minify" ? "It's already minified." : "It's already formatted this way.")
        }
        let file = job.output(for: input, suffix: action == "minify" ? "-min" : "-formatted")
        try DataTools.write(out, to: file)
        notes.insert(action == "minify"
                     ? "Minified from \(Self.bytes(data.count)) to \(Self.bytes(out.count))."
                     : "Indented \(Self.describe(parsed.node)).", at: 0)
        job.progress(1)
        let detail: String
        if action == "minify" {
            detail = "Minified"
        } else {
            detail = (o.indent == "tab" ? "Tabs" : "\(o.indent) spaces") + (o.sortKeys ? " · Keys sorted" : "")
        }
        return ToolProduct(file: file, notes: notes, detail: detail)
    }

    /// "an object with 4 keys", "a list of 120 items".
    static func describe(_ node: DataNode) -> String {
        switch node {
        case .object(let m): return "an object with \(DataTools.count(m.count, "key"))"
        case .array(let a): return "a list of \(DataTools.count(a.count, "item"))"
        case .string: return "a single string"
        case .number: return "a single number"
        case .bool: return "a single true or false"
        case .null: return "null"
        }
    }

    static func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }
}
