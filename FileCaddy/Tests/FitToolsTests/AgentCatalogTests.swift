import FitCore
import FitTools
import Foundation
import XCTest

/// Every real tool is usable by AI apps: it has a schema, its options don't clash with the
/// CLI/MCP arguments, and every MCP tool name is unique and valid.
final class AgentCatalogTests: XCTestCase {
    func testEveryToolIsInTheCatalog() {
        let names = Set(AgentCatalog.tools.map(\.name))
        for tool in ToolRegistry.all { XCTAssertTrue(names.contains(tool.id), tool.id) }
        for s in ToolRegistry.shortcuts { XCTAssertTrue(names.contains(s.id), s.id) }
    }

    func testSchemasAreCompleteAndArgumentsDontClash() throws {
        for t in AgentCatalog.tools {
            let schema = t.inputSchema
            XCTAssertEqual(schema["required"], ["files"], t.name)
            let props = try XCTUnwrap(schema["properties"]?.objectValue, t.name)
            XCTAssertNotNil(props["files"], t.name)
            for key in (t.defaults.objectValue ?? [:]).keys {
                XCTAssertFalse(ToolSchema.reservedKeys.contains(key), "\(t.name) uses reserved option key \(key)")
            }
            for f in t.fields {
                XCTAssertFalse(ToolSchema.reservedKeys.contains(String(f.key.split(separator: ".")[0])), "\(t.name): \(f.key)")
            }
            XCTAssertNoThrow(try t.tool.validateOptions(try AgentBridge.options(for: t, arguments: [:])), t.name)
        }
    }

    func testMCPToolNamesAreUniqueAndValid() {
        let host = FileCaddyMCPHost(tools: AgentCatalog.tools, license: { .notStarted })
        let names = host.listTools().map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
        for n in names { XCTAssertNotNil(n.range(of: "^[a-zA-Z0-9_-]{1,64}$", options: .regularExpression), n) }
    }

    func testFreeToolsWorkWithoutALicence() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try Fixtures.image(in: dir, name: "photo.png", width: 320, height: 240)
        let convert = try XCTUnwrap(AgentCatalog.tool(named: "heic-to-jpg"))
        let r = await AgentBridge.run(convert, arguments: ["files": .string(png.path)], license: .notStarted)
        XCTAssertFalse(r.isError, r.text)
        XCTAssertEqual(r.structured?["items"]?.arrayValue?.first?["status"], "done")
        let paid = try XCTUnwrap(AgentCatalog.tools.first { !$0.tool.descriptor.isFree })
        let locked = await AgentBridge.run(paid, arguments: ["files": .string(png.path)], license: .trialEnded)
        XCTAssertTrue(locked.isError)
    }
}
