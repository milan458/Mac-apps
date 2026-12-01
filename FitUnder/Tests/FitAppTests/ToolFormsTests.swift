import FitCore
import FitTools
import Foundation
import SwiftUI
import XCTest
@testable import FitApp

/// Keeps the option forms honest against the real tools: every key exists, every value the UI
/// can write decodes into the tool's Options, and editing never turns ints into doubles.
@MainActor
final class ToolFormsTests: XCTestCase {
    private func defaults(_ tool: AnyTool) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: tool.defaultOptionsJSON())
    }

    private func path(_ key: String) -> ArraySlice<String> {
        key.split(separator: ".").map(String.init)[...]
    }

    /// Kinds whose key may be absent from the defaults (unset optionals).
    private func mayBeAbsent(_ kind: OptionField.Kind) -> Bool {
        switch kind {
        case .integer(_, _, let optional): return optional
        case .text(_, let optional): return optional
        case .sizeTarget: return true
        default: return false
        }
    }

    func testEveryToolHasAForm() {
        for tool in ToolRegistry.all {
            XCTAssertFalse(ToolForms.fields(for: tool.id).isEmpty, "\(tool.id) has no form fields")
        }
    }

    func testFieldKeysExistAndAreUnique() throws {
        for tool in ToolRegistry.all {
            let root = try defaults(tool)
            let fields = ToolForms.fields(for: tool.id)
            let keys = fields.map(\.key)
            XCTAssertEqual(Set(keys).count, keys.count, "\(tool.id) has a duplicate field key")
            for field in fields where !mayBeAbsent(field.kind) {
                XCTAssertNotNil(root.value(at: path(field.key)), "\(tool.id): “\(field.key)” isn't in the tool's options")
            }
            for field in fields {
                guard let condition = field.visibleWhen else { continue }
                XCTAssertTrue(keys.contains(condition.key), "\(tool.id).\(field.key) depends on unknown key \(condition.key)")
            }
        }
    }

    func testEveryChoiceValueDecodes() throws {
        for tool in ToolRegistry.all {
            let base = try tool.defaultOptionsJSON()
            for field in ToolForms.fields(for: tool.id) {
                guard case .choice(let choices) = field.kind else { continue }
                for choice in choices {
                    let data = try OptionsCoding.overlay(base, assignments: ["\(field.key)=\"\(choice.value)\""])
                    XCTAssertNoThrow(try tool.validateOptions(data), "\(tool.id).\(field.key) = \(choice.value)")
                }
            }
        }
    }

    /// Writes a sample of every value each control can produce through OptionsDocument,
    /// exactly as the UI would, and checks the tool accepts it.
    func testEveryControlWritesDecodableValues() throws {
        for tool in ToolRegistry.all {
            let base = try tool.defaultOptionsJSON()
            for field in ToolForms.fields(for: tool.id) {
                var values: [JSONValue] = []
                var includeUnset = false
                switch field.kind {
                case .toggle: values = [.bool(true), .bool(false)]
                case .choice(let choices): values = choices.map { JSONValue.string($0.value) }
                case .integer(let range, _, let optional):
                    values = [.int(range.lowerBound), .int(range.upperBound)]
                    includeUnset = optional
                case .slider(let range, _, _, _): values = [.double(range.lowerBound), .double(range.upperBound)]
                case .text(_, let optional):
                    values = [.string("1"), .string("")]
                    includeUnset = optional
                case .secret: values = [.string("secret"), .string("")]
                case .sizeTarget(let targets):
                    values = targets.map { JSONValue.string($0.id) } + [.string(""), .string("8 MB")]
                case .file: values = [.string("/tmp/signature.png"), .string("")]
                case .color: values = [.string("#FF8800")]
                }
                var samples: [JSONValue?] = values.map { Optional($0) }
                if includeUnset { samples.append(nil) }
                for sample in samples {
                    let doc = OptionsDocument(data: base)
                    doc.set(field.key, sample)
                    XCTAssertNoThrow(try tool.validateOptions(doc.data()),
                                     "\(tool.id).\(field.key) = \(String(describing: sample))")
                }
            }
        }
    }

    func testPresetsLoadAndValidate() throws {
        for tool in ToolRegistry.all {
            for name in tool.presetNames {
                let data = try XCTUnwrap(tool.presetJSON(named: name), "\(tool.id) preset \(name)")
                XCTAssertNoThrow(try tool.validateOptions(data), "\(tool.id) preset \(name)")
                let doc = OptionsDocument(data: try tool.defaultOptionsJSON())
                doc.replace(with: data, presetName: name)
                XCTAssertEqual(doc.presetName, name)
                XCTAssertNoThrow(try tool.validateOptions(doc.data()))
            }
        }
    }

    func testOptionsDocumentRoundTripKeepsTypes() throws {
        for tool in ToolRegistry.all {
            let original = try defaults(tool)
            let doc = OptionsDocument(data: try tool.defaultOptionsJSON())
            let again = try JSONDecoder().decode(JSONValue.self, from: doc.data())
            XCTAssertEqual(original, again, "\(tool.id) options changed shape after a round trip")
            XCTAssertNoThrow(try tool.validateOptions(doc.data()))
        }
    }

    func testJSONValueKeepsIntegersAndDoublesApart() throws {
        let v = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"a":1600,"b":0.5,"c":true,"d":"x"}"#.utf8))
        XCTAssertEqual(v.value(at: ["a"]), .int(1600))
        XCTAssertEqual(v.value(at: ["b"]), .double(0.5))
        XCTAssertEqual(v.value(at: ["c"]), .bool(true))
        XCTAssertEqual(v.value(at: ["d"]), .string("x"))
    }

    func testEditingClearsPresetNameAndOptionalRemovesKey() throws {
        let tool = try XCTUnwrap(ToolRegistry.tool(id: "compress-video"))
        let preset = try XCTUnwrap(tool.presetNames.first)
        let doc = OptionsDocument(data: try XCTUnwrap(tool.presetJSON(named: preset)), presetName: preset)
        XCTAssertEqual(doc.presetName, preset)
        doc.stringBinding("fitUnder", optional: true).wrappedValue = ""
        XCTAssertNil(doc["fitUnder"])
        XCTAssertNil(doc.presetName)
        XCTAssertNoThrow(try tool.validateOptions(doc.data()))
    }

    func testColorHexRoundTrip() {
        let color = Color(optionHex: "#FF8800")
        XCTAssertNotNil(color)
        XCTAssertEqual(color?.optionHexString, "#FF8800")
        XCTAssertEqual(Color(optionHex: "white")?.optionHexString, "#FFFFFF")
        XCTAssertNil(Color(optionHex: "nonsense"))
    }
}
