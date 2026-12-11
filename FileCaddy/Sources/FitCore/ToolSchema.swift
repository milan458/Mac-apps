import Foundation

// One description of every tool feeds the app's forms, `filecaddy describe --json` and the MCP
// server, so a new tool or option shows up everywhere at once.

// MARK: - Building JSON by hand

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
    ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .int(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

extension JSONValue {
    public init(data: Data) throws { self = try JSONDecoder().decode(JSONValue.self, from: data) }

    /// Compact JSON with sorted keys, so output is stable for tests and diffs.
    public func data(pretty: Bool = false) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)) ?? Data("null".utf8)
    }

    public func string(pretty: Bool = false) -> String { String(decoding: data(pretty: pretty), as: UTF8.self) }

    public subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    public var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
}

// MARK: - Schemas

public struct PresetInfo: Sendable, Hashable, Codable {
    public let name: String
    public let detail: String
    public init(name: String, detail: String) {
        self.name = name
        self.detail = detail
    }
}

public enum ToolSchema {
    /// Argument names the CLI and MCP use next to a tool's own options. No option key may use them
    /// (ToolSchemaTests checks every tool).
    public static let reservedKeys: Set<String> = ["files", "preset", "outputFolder"]

    /// JSON Schema for a tool's options: every key in its defaults (typed from the default value),
    /// refined by its form fields (labels, choices, ranges, help).
    public static func optionsSchema(fields: [OptionField], defaults: JSONValue) -> JSONValue {
        var schema = inferred(from: defaults)
        for field in fields {
            let path = field.key.split(separator: ".").map(String.init)
            let existing = defaults.value(at: path[...])
            schema = placing(fieldSchema(field, default: existing), at: path[...], in: schema)
        }
        return schema
    }

    /// The input schema of a tool as an MCP tool: files, optional preset and output folder,
    /// plus every option at the top level ("fitUnder", "quality", "resize": {…}).
    public static func inputSchema(fields: [OptionField], defaults: JSONValue, presets: [PresetInfo],
                                   accepts: [FileKind], combines: Bool, links: Bool = false) -> JSONValue {
        var props = optionsSchema(fields: fields, defaults: defaults)["properties"]?.objectValue ?? [:]
        let kinds = accepts.map(\.title).sorted().joined(separator: ", ")
        let files = links
            ? "Web addresses (https://…), or absolute paths of .webloc or .url link files. Each gets its own result."
            : "Absolute paths of the input files or folders (\(kinds)). Folders are searched recursively."
                + (combines ? " All files go into one result, in the order given." : " Each file gets its own result.")
        props["files"] = ["type": "array", "minItems": 1, "items": ["type": "string"], "description": .string(files)]
        if !presets.isEmpty {
            props["preset"] = [
                "type": "string", "enum": .array(presets.map { .string($0.name) }),
                "description": .string("Start from a named preset; other arguments override it. "
                    + presets.map { $0.detail.isEmpty ? $0.name : "\($0.name): \($0.detail)" }.joined(separator: "; ") + "."),
            ]
        }
        props["outputFolder"] = [
            "type": "string",
            "description": .string(links
                ? "Absolute path of a folder for the results. Default: the Downloads folder. Nothing is ever overwritten."
                : "Absolute path of a folder for the results. Default: next to each original. Originals are never changed or overwritten."),
        ]
        return ["type": "object", "properties": .object(props), "required": ["files"]]
    }

    /// What every tool run returns (`filecaddy run --json` and MCP structured content).
    public static let runResultSchema: JSONValue = [
        "type": "object",
        "properties": [
            "ok": ["type": "boolean", "description": "False if any file failed."],
            "tool": ["type": "string"],
            "summary": ["type": "string", "description": "One line, e.g. “3 done, 1 skipped · 120 MB → 18 MB”."],
            "items": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "inputs": ["type": "array", "items": ["type": "string"]],
                        "status": ["type": "string", "enum": ["done", "skipped", "failed", "cancelled"]],
                        "outputs": ["type": "array", "items": ["type": "string"], "description": "Absolute paths of the saved results."],
                        "inputBytes": ["type": "integer"],
                        "outputBytes": ["type": "integer"],
                        "notes": ["type": "array", "items": ["type": "string"]],
                        "detail": ["type": "string"],
                        "text": ["type": "string", "description": "Text result (OCR)."],
                        "reason": ["type": "string", "description": "Why it was skipped or failed."],
                        "suggestion": ["type": "string", "description": "What to try next after a failure."],
                    ],
                    "required": ["inputs", "status"],
                ],
            ],
        ],
        "required": ["ok", "tool", "summary", "items"],
    ]

    // MARK: Helpers

    static func inferred(from value: JSONValue) -> JSONValue {
        switch value {
        case .string: return ["type": "string", "default": value]
        case .int: return ["type": "integer", "default": value]
        case .double: return ["type": "number", "default": value]
        case .bool: return ["type": "boolean", "default": value]
        case .array(let a):
            var s: JSONValue = ["type": "array", "default": value]
            if let first = a.first, case .object(var o) = s {
                var item = inferred(from: first).objectValue ?? [:]
                item["default"] = nil
                o["items"] = .object(item)
                s = .object(o)
            }
            return s
        case .object(let o):
            var props: [String: JSONValue] = [:]
            for (k, v) in o where v != .null { props[k] = inferred(from: v) }
            return ["type": "object", "properties": .object(props)]
        case .null:
            return [:]
        }
    }

    static func placing(_ field: JSONValue, at path: ArraySlice<String>, in schema: JSONValue) -> JSONValue {
        guard let head = path.first else { return field }
        var s = schema.objectValue ?? ["type": "object"]
        var props = s["properties"]?.objectValue ?? [:]
        props[head] = path.count == 1 ? field : placing(field, at: path.dropFirst(), in: props[head] ?? ["type": "object"])
        s["properties"] = .object(props)
        return .object(s)
    }

    static func fieldSchema(_ f: OptionField, default value: JSONValue?) -> JSONValue {
        var s: [String: JSONValue] = ["title": .string(f.label)]
        var notes: [String] = []
        if let help = f.help { notes.append(help) }
        switch f.kind {
        case .toggle:
            s["type"] = "boolean"
        case .choice(let choices):
            s["type"] = "string"
            s["enum"] = .array(choices.map { .string($0.value) })
            notes.append("Values: " + choices.map { "\($0.value) (\($0.label))" }.joined(separator: ", ") + ".")
        case .integer(let range, let unit, let optional):
            s["type"] = "integer"
            s["minimum"] = .int(range.lowerBound)
            s["maximum"] = .int(range.upperBound)
            if let unit { notes.append("In \(unit).") }
            if optional { notes.append("Leave out to keep the original.") }
        case .slider(let range, _, let low, let high):
            s["type"] = "number"
            s["minimum"] = .double(range.lowerBound)
            s["maximum"] = .double(range.upperBound)
            notes.append("\(range.lowerBound) = \(low), \(range.upperBound) = \(high).")
        case .text(let placeholder, let optional):
            s["type"] = "string"
            if !placeholder.isEmpty { notes.append("For example: \(placeholder).") }
            if optional { notes.append("Optional.") }
        case .secret(let placeholder):
            s["type"] = "string"
            notes.append("\(placeholder.isEmpty ? "A password" : placeholder). Used for this run only, never stored.")
        case .sizeTarget(let targets):
            s["type"] = "string"
            s["examples"] = .array(targets.prefix(3).map { .string($0.id) } + ["8 MB", "500 KB"])
            notes.append("A size such as “8 MB” or “500 KB”, or a destination: "
                + targets.map { "\($0.id) (\($0.label))" }.joined(separator: ", ") + ". The result is guaranteed to be under it, or the file is reported as failed with the smallest size reached.")
        case .file(let exts):
            s["type"] = "string"
            notes.append("Absolute path to a file" + (exts.isEmpty ? "." : " (\(exts.joined(separator: ", ")))."))
        case .color:
            s["type"] = "string"
            s["pattern"] = "^#[0-9A-Fa-f]{6}$"
            notes.append("A colour as #RRGGBB.")
        }
        if let c = f.visibleWhen {
            notes.append("Only used when \(c.key) is \(c.values.joined(separator: " or ")).")
        }
        if let value, value != .null { s["default"] = value }
        if !notes.isEmpty { s["description"] = .string(notes.joined(separator: " ")) }
        return .object(s)
    }
}
