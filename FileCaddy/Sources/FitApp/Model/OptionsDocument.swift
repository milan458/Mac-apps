import FitCore
import Foundation
import Observation
import SwiftUI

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
