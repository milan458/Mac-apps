import Foundation

/// JSON helpers for tool options: encoding defaults, overlaying user overrides
/// (`--set quality=0.6`, `--set resize.longEdge=1600`), and explaining decode errors.
public enum OptionsCoding {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(value)
    }

    /// Applies "key=value" overrides onto an options JSON object. Dotted keys reach into
    /// nested objects. Values are read as JSON when they parse (numbers, true/false, null,
    /// quoted strings, arrays) and as plain strings otherwise.
    public static func overlay(_ base: Data, assignments: [String]) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: base) as? [String: Any] else {
            throw ToolFailure("Options must be a JSON object.")
        }
        for assignment in assignments {
            guard let eq = assignment.firstIndex(of: "=") else {
                throw ToolFailure("“\(assignment)” isn't a setting.", suggestion: "Use key=value, e.g. quality=0.7")
            }
            let key = String(assignment[..<eq]).trimmingCharacters(in: .whitespaces)
            let raw = String(assignment[assignment.index(after: eq)...])
            let path = key.split(separator: ".").map(String.init)
            guard !path.isEmpty else { throw ToolFailure("Empty setting name in “\(assignment)”.") }
            // Keep the option's existing type: "page=2" stays the string "2" when page is a string option.
            let value: Any = existing(root, path: path[...]) is String ? unquoted(raw) : parseValue(raw)
            root = set(root, path: path[...], value: value)
        }
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// Merges a JSON object's top-level keys (and nested objects, recursively) over the base.
    public static func merge(_ base: Data, with overrides: Data) throws -> Data {
        guard let a = try JSONSerialization.jsonObject(with: base) as? [String: Any],
              let b = try JSONSerialization.jsonObject(with: overrides) as? [String: Any]
        else { throw ToolFailure("Options must be a JSON object.") }
        return try JSONSerialization.data(withJSONObject: deepMerge(a, b), options: [.sortedKeys])
    }

    static func parseValue(_ raw: String) -> Any {
        if let data = raw.data(using: .utf8),
           let v = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return v
        }
        return raw
    }

    private static func existing(_ dict: [String: Any], path: ArraySlice<String>) -> Any? {
        guard let head = path.first else { return nil }
        if path.count == 1 { return dict[head] }
        guard let child = dict[head] as? [String: Any] else { return nil }
        return existing(child, path: path.dropFirst())
    }

    static func unquoted(_ raw: String) -> String {
        if raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\""),
           let data = raw.data(using: .utf8),
           let s = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? String {
            return s
        }
        return raw
    }

    private static func set(_ dict: [String: Any], path: ArraySlice<String>, value: Any) -> [String: Any] {
        var d = dict
        guard let head = path.first else { return d }
        if path.count == 1 {
            d[head] = value
        } else {
            let child = d[head] as? [String: Any] ?? [:]
            d[head] = set(child, path: path.dropFirst(), value: value)
        }
        return d
    }

    private static func deepMerge(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] {
        var out = a
        for (k, v) in b {
            if let av = out[k] as? [String: Any], let bv = v as? [String: Any] {
                out[k] = deepMerge(av, bv)
            } else {
                out[k] = v
            }
        }
        return out
    }

    /// Turns a DecodingError into one readable line.
    public static func explain(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return error.localizedDescription }
        func path(_ ctx: DecodingError.Context) -> String {
            let p = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            return p.isEmpty ? "options" : "“\(p)”"
        }
        switch e {
        case .typeMismatch(_, let ctx): return "\(path(ctx)) has the wrong type."
        case .valueNotFound(_, let ctx): return "\(path(ctx)) is missing a value."
        case .keyNotFound(let key, _): return "“\(key.stringValue)” is missing."
        case .dataCorrupted(let ctx): return "\(path(ctx)): \(ctx.debugDescription)"
        @unknown default: return error.localizedDescription
        }
    }
}
