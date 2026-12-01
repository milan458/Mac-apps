import Foundation

/// A JSON value that keeps integers and doubles apart, so editing an options form and
/// encoding it again never turns `"longEdge": 1600` into `1600.0`.
public enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let i = try? c.decode(Int.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        self = .object(try c.decode([String: JSONValue].self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    public var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .int(let i): return Double(i)
        case .double(let d): return d
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        case .string(let s): return Int(s)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public func value(at path: ArraySlice<String>) -> JSONValue? {
        guard let head = path.first else { return self }
        guard case .object(let dict) = self, let child = dict[head] else { return nil }
        return child.value(at: path.dropFirst())
    }

    /// Returns a copy with `newValue` at `path`; `nil` removes the key (an unset optional).
    public func setting(_ newValue: JSONValue?, at path: ArraySlice<String>) -> JSONValue {
        guard let head = path.first else { return newValue ?? .null }
        var dict: [String: JSONValue] = [:]
        if case .object(let d) = self { dict = d }
        if path.count == 1 {
            dict[head] = newValue
        } else {
            dict[head] = (dict[head] ?? .object([:])).setting(newValue, at: path.dropFirst())
        }
        return .object(dict)
    }
}
