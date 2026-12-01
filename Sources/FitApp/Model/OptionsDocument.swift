import FitCore
import Foundation
import Observation
import SwiftUI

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

    func value(at path: ArraySlice<String>) -> JSONValue? {
        guard let head = path.first else { return self }
        guard case .object(let dict) = self, let child = dict[head] else { return nil }
        return child.value(at: path.dropFirst())
    }

    /// Returns a copy with `newValue` at `path`; `nil` removes the key (an unset optional).
    func setting(_ newValue: JSONValue?, at path: ArraySlice<String>) -> JSONValue {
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

/// The options a tool screen is editing: a JSON tree with typed bindings by key path
/// ("quality", "resize.longEdge"). Encodes back to the Data the job runner expects.
@MainActor
@Observable
public final class OptionsDocument {
    public private(set) var root: JSONValue
    /// Name of the preset the options came from, cleared on any manual edit.
    public var presetName: String?

    public init(data: Data, presetName: String? = nil) {
        root = (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .object([:])
        self.presetName = presetName
    }

    public func data() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(root)
    }

    public func replace(with data: Data, presetName: String?) {
        if let v = try? JSONDecoder().decode(JSONValue.self, from: data) { root = v }
        self.presetName = presetName
    }

    public subscript(path: String) -> JSONValue? {
        root.value(at: Self.split(path))
    }

    public func set(_ path: String, _ value: JSONValue?) {
        root = root.setting(value, at: Self.split(path))
        presetName = nil
    }

    public func string(_ path: String) -> String { self[path]?.stringValue ?? "" }
    public func bool(_ path: String) -> Bool { self[path]?.boolValue ?? false }
    public func double(_ path: String) -> Double? { self[path]?.doubleValue }
    public func int(_ path: String) -> Int? { self[path]?.intValue }

    // MARK: Bindings for SwiftUI controls

    public func boolBinding(_ path: String) -> Binding<Bool> {
        Binding(get: { self.bool(path) }, set: { self.set(path, .bool($0)) })
    }

    /// Empty text removes the key when `optional` (so `String?` options decode as nil).
    public func stringBinding(_ path: String, optional: Bool = false) -> Binding<String> {
        Binding(get: { self.string(path) }, set: { v in
            self.set(path, optional && v.isEmpty ? nil : .string(v))
        })
    }

    public func doubleBinding(_ path: String, default fallback: Double) -> Binding<Double> {
        Binding(get: { self.double(path) ?? fallback }, set: { self.set(path, .double($0)) })
    }

    public func intBinding(_ path: String, default fallback: Int) -> Binding<Int> {
        Binding(get: { self.int(path) ?? fallback }, set: { self.set(path, .int($0)) })
    }

    /// For `Int?` options: nil (key removed) means "no limit".
    public func optionalIntBinding(_ path: String) -> Binding<Int?> {
        Binding(get: { self.int(path) }, set: { self.set(path, $0.map { .int($0) }) })
    }

    static func split(_ path: String) -> ArraySlice<String> {
        path.split(separator: ".").map(String.init)[...]
    }
}
