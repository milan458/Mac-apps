@testable import FitCore
import Foundation
import XCTest

// AI access: the MCP server, tool schemas, the agent bridge, licence rules and the AI app catalog.
// All plain Foundation, so they run on Linux in CI as well as on macOS.

// MARK: - Helpers

final class Lines: @unchecked Sendable {
    private var items: [String] = []
    private let lock = NSLock()
    func append(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
    var all: [JSONValue] { lock.lock(); defer { lock.unlock() }; return items.compactMap { try? JSONValue(data: Data($0.utf8)) } }
    var raw: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

struct PresetOptions: ToolOptions {
    var outputBytes = 10
    var quality = "balanced"
    var fitUnder: String?
    var fail = false
    var skip = false
    var outputs = 1
    init() {}
    static var presets: [ToolPreset<PresetOptions>] {
        var tiny = PresetOptions(); tiny.outputBytes = 1; tiny.quality = "strong"
        return [ToolPreset("Tiny", detail: "Smallest", tiny)]
    }
}

struct PresetTool: FileTool {
    var descriptor: ToolDescriptor
    func run(_ job: ToolJob<PresetOptions>) async throws -> ToolProduct {
        if job.options.fail { throw ToolFailure("Planned failure.", suggestion: "Do nothing.") }
        job.progress(0.5)
        let url = job.output(for: job.input, suffix: "-\(job.options.quality)", ext: "bin")
        try Data(count: job.options.outputBytes).write(to: url)
        return ToolProduct(file: url, notes: ["target: \(job.options.fitUnder ?? "none")"])
    }
}

private func makeAgentTool() -> AgentTool {
    let tool = AnyTool(PresetTool(descriptor: ToolDescriptor(id: "shrink", name: "Shrink", summary: "Makes files smaller.",
                                                             categories: [.images], accepts: [.image], outputMustBeSmaller: true)))
    let fields = [
        OptionField("fitUnder", "Fit under", .sizeTarget([SizeTargets.discord])),
        OptionField("quality", "Strength", .choice([.init("balanced", "Balanced"), .init("strong", "Strong")])),
        OptionField("outputBytes", "Bytes", .integer(range: 1...1000, unit: "bytes", optional: false), advanced: true),
    ]
    return AgentTool(tool, fields: fields)
}

struct FakeHost: MCPToolHost {
    func listTools() -> [MCPTool] {
        [MCPTool(name: "echo", title: "Echo", description: "Echoes.", inputSchema: ["type": "object"]),
         MCPTool(name: "slow", title: "Slow", description: "Takes a while.", inputSchema: ["type": "object"])]
    }

    func callTool(name: String, arguments: [String: JSONValue],
                  progress: @escaping @Sendable (Double, String?) async -> Void) async -> MCPToolResult {
        if name == "slow" {
            for i in 1...50 {
                if Task.isCancelled { return .failure("cancelled") }
                await progress(Double(i) / 50, "step \(i)")
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        await progress(1, nil)
        return .success(["echo": .object(arguments)])
    }
}

// MARK: - MCP server

final class MCPServerTests: XCTestCase {
    func server() -> (MCPServer, Lines) {
        let out = Lines()
        let s = MCPServer(info: .init(name: "filecaddy", title: "FileCaddy", version: "1.0", instructions: "Use absolute paths."),
                          host: FakeHost(), send: { out.append($0) })
        return (s, out)
    }

    func testInitializeNegotiatesVersion() async {
        let (s, out) = server()
        await s.receive(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#)
        await s.receive(#"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        let r = out.all
        XCTAssertEqual(r[0]["result"]?["protocolVersion"], "2025-06-18")
        XCTAssertEqual(r[0]["result"]?["serverInfo"]?["name"], "filecaddy")
        XCTAssertNotNil(r[0]["result"]?["capabilities"]?["tools"])
        XCTAssertEqual(r[1]["result"]?["protocolVersion"], .string(MCPServer.supportedProtocolVersions[0]))
    }

    func testListAndCallReturnStructuredContent() async {
        let (s, out) = server()
        await s.receive(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#)
        await s.receive(#"{"jsonrpc":"2.0","id":"b","method":"tools/call","params":{"name":"echo","arguments":{"x":1}}}"#)
        await s.drain()
        let r = out.all
        XCTAssertEqual(r[0]["result"]?["tools"]?.arrayValue?.count, 2)
        let call = r.first { $0["id"] == "b" }
        XCTAssertEqual(call?["result"]?["isError"], false)
        XCTAssertEqual(call?["result"]?["structuredContent"]?["echo"]?["x"], 1)
        XCTAssertEqual(call?["result"]?["content"]?.arrayValue?.first?["type"], "text")
    }

    func testErrorsAndNotifications() async {
        let (s, out) = server()
        await s.receive("not json")
        await s.receive(#"{"jsonrpc":"2.0","id":3,"method":"nope"}"#)
        await s.receive(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        await s.receive(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"missing"}}"#)
        await s.receive(#"{"jsonrpc":"2.0","id":5,"method":"ping"}"#)
        let r = out.all
        XCTAssertEqual(r.count, 4, "notifications get no reply")
        XCTAssertEqual(r[0]["error"]?["code"], -32700)
        XCTAssertEqual(r[1]["error"]?["code"], -32601)
        XCTAssertEqual(r[2]["error"]?["code"], -32602)
        XCTAssertEqual(r[3]["result"], [:])
    }

    func testProgressAndCancellation() async throws {
        let (s, out) = server()
        await s.receive(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"slow","_meta":{"progressToken":"p1"}}}"#)
        try await Task.sleep(nanoseconds: 120_000_000)
        await s.receive(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":7,"reason":"user"}}"#)
        await s.drain()
        let r = out.all
        XCTAssertTrue(r.contains { $0["method"] == "notifications/progress" && $0["params"]?["progressToken"] == "p1" })
        XCTAssertFalse(r.contains { $0["id"] == 7 }, "a cancelled request gets no response")
    }
}

// MARK: - Schemas and the bridge

final class AgentBridgeTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func image(_ name: String, bytes: Int = 100) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try Data(count: bytes).write(to: u)
        return u
    }

    func testInputSchemaDescribesFilesPresetsAndOptions() {
        let schema = makeAgentTool().inputSchema
        XCTAssertEqual(schema["required"], ["files"])
        let props = schema["properties"]!
        XCTAssertEqual(props["files"]?["type"], "array")
        XCTAssertEqual(props["preset"]?["enum"], ["Tiny"])
        XCTAssertEqual(props["quality"]?["enum"], ["balanced", "strong"])
        XCTAssertEqual(props["quality"]?["default"], "balanced")
        XCTAssertEqual(props["outputBytes"]?["type"], "integer")
        XCTAssertEqual(props["outputBytes"]?["maximum"], 1000)
        XCTAssertEqual(props["fitUnder"]?["type"], "string", "optional keys absent from defaults still appear via their field")
        XCTAssertEqual(props["fail"]?["type"], "boolean", "keys without a form field are typed from their default")
        XCTAssertNotNil(props["outputFolder"])
    }

    func testRunSavesNextToOriginalAndReportsJSON() async throws {
        let a = try image("a.png"), b = try image("b.png")
        let r = await AgentBridge.run(makeAgentTool(), arguments: ["files": [.string(a.path), .string(b.path)]], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertFalse(r.isError, r.text)
        let s = try XCTUnwrap(r.structured)
        XCTAssertEqual(s["ok"], true)
        XCTAssertEqual(s["items"]?.arrayValue?.count, 2)
        let out = try XCTUnwrap(s["items"]?.arrayValue?.first?["outputs"]?.arrayValue?.first?.stringValue)
        XCTAssertEqual(out, dir.appendingPathComponent("a-balanced.bin").path)
        XCTAssertEqual(try Data(contentsOf: a).count, 100, "original untouched")
    }

    func testPresetOverridesFolderAndProgress() async throws {
        let a = try image("a.png")
        let outDir = dir.appendingPathComponent("out/sub")
        let seen = Lines()
        let r = await AgentBridge.run(makeAgentTool(), arguments: [
            "files": .string(dir.path), "preset": "Tiny", "fitUnder": "discord", "outputFolder": .string(outDir.path),
        ], license: .licensed(maskedKey: "••••TEST")) { f, _ in seen.append(String(f)) }
        XCTAssertFalse(r.isError, r.text)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("a-strong.bin").path))
        XCTAssertEqual(r.structured?["items"]?.arrayValue?.first?["notes"], ["target: discord"])
        XCTAssertEqual(seen.raw.last.flatMap(Double.init), 1, "progress ends at 100%")
        _ = a
    }

    func testBadArgumentsComeBackAsErrors() async throws {
        let a = try image("a.png")
        let t = makeAgentTool()
        let noFiles = await AgentBridge.run(t, arguments: [:], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertTrue(noFiles.isError)
        let missing = await AgentBridge.run(t, arguments: ["files": "/nope/x.png"], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertTrue(missing.text.contains("No such file"))
        let badSize = await AgentBridge.run(t, arguments: ["files": .string(a.path), "fitUnder": "huge"], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertTrue(badSize.text.contains("isn't a size"))
        let badPreset = await AgentBridge.run(t, arguments: ["files": .string(a.path), "preset": "Nope"], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertTrue(badPreset.text.contains("Tiny"))
        let badType = await AgentBridge.run(t, arguments: ["files": .string(a.path), "outputBytes": "lots"], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertTrue(badType.isError)
    }

    func testEveryToolNeedsALicence() async throws {
        let a = try image("a.png")
        let tool = makeAgentTool()
        let locked = await AgentBridge.run(tool, arguments: ["files": .string(a.path)], license: .unlicensed)
        XCTAssertTrue(locked.isError)
        XCTAssertTrue(locked.text.contains("filecaddy.app/pricing"))
        let ok = await AgentBridge.run(tool, arguments: ["files": .string(a.path)], license: .licensed(maskedKey: "••••TEST"))
        XCTAssertFalse(ok.isError, ok.text)
        let host = FileCaddyMCPHost(tools: [tool], license: { .unlicensed }, settings: { AgentSettings() }, home: dir)
        let rename = await host.callTool(name: AgentBridge.renameTool.name, arguments: ["files": .string(a.path)], progress: { _, _ in })
        XCTAssertTrue(rename.isError && rename.text.contains("licence"), rename.text)
    }

    func testRenamePreviewsThenApplies() throws {
        _ = try image("IMG_1.png"); _ = try image("IMG_2.png")
        let preview = AgentBridge.rename(["files": .string(dir.path), "template": "trip-{n:2}"], dateFor: { _ in nil })
        XCTAssertEqual(preview.structured?["applied"], false)
        XCTAssertEqual(preview.structured?["wouldRename"], 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("IMG_1.png").path))
        let applied = AgentBridge.rename(["files": .string(dir.path), "template": "trip-{n:2}", "apply": true], dateFor: { _ in nil })
        XCTAssertEqual(applied.structured?["renamed"], 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("trip-01.png").path))
    }

    func testHostServesToolsSuggestAndRenameOverMCP() async throws {
        let a = try image("a.png")
        let host = FileCaddyMCPHost(tools: [makeAgentTool()], license: { .licensed(maskedKey: "••••TEST") }, settings: { AgentSettings(output: .nextToOriginal) })
        XCTAssertEqual(host.listTools().map(\.name), ["filecaddy_status", "suggest_tools", "shrink", "rename_files"])
        let out = Lines()
        let s = MCPServer(info: .init(name: "filecaddy", title: "FileCaddy", version: "1", instructions: FileCaddyMCPHost.instructions),
                          host: host, send: { out.append($0) })
        await s.receive(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"shrink","arguments":{"files":["\#(a.path)"]}}}"#)
        await s.receive(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"suggest_tools","arguments":{"files":["\#(a.path)"]}}}"#)
        await s.drain()
        let r = out.all
        XCTAssertEqual(r.first { $0["id"] == 1 }?["result"]?["structuredContent"]?["ok"], true)
        XCTAssertEqual(r.first { $0["id"] == 2 }?["result"]?["structuredContent"]?["files"]?.arrayValue?.first?["kind"], "image")
    }
}

// MARK: - Settings, status and the run gate

final class AgentSettingsTests: XCTestCase {
    var home: URL!
    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("agents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    func image() throws -> URL {
        let u = home.appendingPathComponent("Desktop/a.png")
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: 100).write(to: u)
        return u
    }

    func testSettingsRoundTripAndDefaults() throws {
        XCTAssertEqual(AgentSettings.load(home: home), AgentSettings())
        try AgentSettings(enabled: false, disabledTools: ["shrink"], output: .nextToOriginal).save(home: home)
        let s = AgentSettings.load(home: home)
        XCTAssertFalse(s.enabled)
        XCTAssertEqual(s.disabledTools, ["shrink"])
        XCTAssertEqual(try JSONDecoder().decode(AgentSettings.self, from: Data("{}".utf8)), AgentSettings(), "missing keys use defaults")
        let day = AgentSettings().resultsFolder(home: home, now: Date(timeIntervalSince1970: 1_800_000_000))?.path
        XCTAssertTrue(day?.hasSuffix("Downloads/FileCaddy/2027-01-15") == true, day ?? "")
    }

    func testSwitchesApplyWithoutRestart() async throws {
        let a = try image()
        let box = SettingsBox()
        let host = FileCaddyMCPHost(tools: [makeAgentTool()], license: { .licensed(maskedKey: "••••TEST") }, settings: { box.value }, home: home)
        box.value = AgentSettings(disabledTools: ["shrink"])
        XCTAssertFalse(host.listTools().map(\.name).contains("shrink"))
        XCTAssertTrue(host.recognizes("shrink"))
        let off = await host.callTool(name: "shrink", arguments: ["files": .string(a.path)], progress: { _, _ in })
        XCTAssertTrue(off.isError && off.text.contains("turned off"))
        box.value = AgentSettings(enabled: false)
        XCTAssertEqual(host.listTools().map(\.name), ["filecaddy_status"])
        let status = await host.callTool(name: "filecaddy_status", arguments: [:], progress: { _, _ in })
        XCTAssertEqual(status.structured?["aiAccess"], false)
        XCTAssertEqual(status.structured?["licence"]?["state"], "licensed")
        box.value = AgentSettings()
        let on = await host.callTool(name: "shrink", arguments: ["files": .string(a.path)], progress: { _, _ in })
        XCTAssertFalse(on.isError, on.text)
        let out = on.structured?["items"]?.arrayValue?.first?["outputs"]?.arrayValue?.first?.stringValue ?? ""
        XCTAssertTrue(out.contains("/Downloads/FileCaddy/"), "AI results default to a dated folder in Downloads: \(out)")
    }

    func testRunGateLimitsConcurrency() async {
        let gate = RunGate(limit: 2)
        let counter = Counter()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<6 {
                group.addTask {
                    await gate.acquire()
                    await counter.enter()
                    try? await Task.sleep(nanoseconds: 20_000_000)
                    await counter.leave()
                    await gate.release()
                }
            }
        }
        let peak = await counter.peak
        XCTAssertEqual(peak, 2)
    }
}

final class SettingsBox: @unchecked Sendable {
    private var v = AgentSettings()
    private let lock = NSLock()
    var value: AgentSettings {
        get { lock.lock(); defer { lock.unlock() }; return v }
        set { lock.lock(); v = newValue; lock.unlock() }
    }
}

actor Counter {
    var now = 0, peak = 0
    func enter() { now += 1; peak = max(peak, now) }
    func leave() { now -= 1 }
}

// MARK: - Licence rules

final class LicenseRulesTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }

    func testStates() {
        XCTAssertEqual(LicenseRules.state(licenseKey: nil, lastValidated: nil, now: now), .unlicensed)
        XCTAssertEqual(LicenseRules.state(licenseKey: "", lastValidated: nil, now: now), .unlicensed)
        XCTAssertEqual(LicenseRules.state(licenseKey: "ABCD-1234", lastValidated: days(59), now: now), .licensed(maskedKey: "••••1234"))
        XCTAssertEqual(LicenseRules.state(licenseKey: "ABCD-1234", lastValidated: days(61), now: now), .unlicensed)
        let tool = ToolDescriptor(id: "t", name: "T", summary: "", categories: [.images], accepts: [.image])
        XCTAssertFalse(LicenseRules.canUse(tool, in: .unlicensed))
        XCTAssertTrue(LicenseRules.canUse(tool, in: .licensed(maskedKey: "••••1234")))
        XCTAssertFalse(LicenseRules.canUse(tool, in: .unreadable))
        XCTAssertTrue(LicenseRules.lockedReason(tool, in: .unreadable).suggestion?.contains("Open the FileCaddy app") == true,
                      "a licence the helper can't read says how to fix it, not that FileCaddy isn't activated")
        XCTAssertTrue(LicenseRules.lockedReason(tool, in: .unlicensed).message.contains("isn't activated"))
    }

    func testFreeTrial() {
        let tool = ToolDescriptor(id: "t", name: "T", summary: "", categories: [.images], accepts: [.image])
        func state(started: Date?, key: String? = nil, trialDays: Int = 7) -> LicenseState {
            LicenseRules.state(licenseKey: key, lastValidated: nil, trialStarted: started, now: now, trialDays: trialDays)
        }
        XCTAssertEqual(state(started: now), .trial(daysLeft: 7))
        XCTAssertEqual(state(started: days(0.5)), .trial(daysLeft: 7))
        XCTAssertEqual(state(started: days(6.9)), .trial(daysLeft: 1))
        XCTAssertEqual(state(started: days(7)), .unlicensed)
        XCTAssertEqual(state(started: nil), .unlicensed, "the CLI never starts a trial by itself")
        XCTAssertEqual(state(started: now.addingTimeInterval(10 * 86_400)), .unlicensed, "a start date in the future doesn't count")
        XCTAssertEqual(state(started: now, trialDays: 0), .unlicensed, "trialDays 0 turns the trial off")
        XCTAssertEqual(state(started: now, key: "ABCD-1234"), .licensed(maskedKey: "••••1234"), "a licence wins over the trial")
        XCTAssertTrue(LicenseRules.canUse(tool, in: .trial(daysLeft: 3)))
    }
}

// MARK: - AI app catalog

final class AIClientsTests: XCTestCase {
    var home: URL!
    let cmd = "/Applications/FileCaddy.app/Contents/Helpers/filecaddy"

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    func write(_ rel: String, _ text: String) throws {
        let u = home.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }

    func read(_ rel: String) throws -> String { try String(contentsOf: home.appendingPathComponent(rel), encoding: .utf8) }

    func testCatalogIsWellFormed() {
        XCTAssertEqual(Set(AIClients.all.map(\.id)).count, AIClients.all.count, "ids are unique")
        XCTAssertGreaterThanOrEqual(AIClients.all.filter(\.canConnectAutomatically).count, 20)
        for c in AIClients.all { XCTAssertFalse(c.detect.isEmpty, c.id) }
    }

    func testJSONKeepsOtherServersAndBacksUp() throws {
        let claude = AIClients.client(id: "claude-desktop")!
        let rel = "Library/Application Support/Claude/claude_desktop_config.json"
        try write(rel, #"{"mcpServers":{"other":{"command":"x"}},"theme":"dark"}"#)
        XCTAssertEqual(AIClients.status(claude, command: cmd, home: home), .notConnected)
        guard case .added(_, let backup?) = try AIClients.connect(claude, command: cmd, home: home) else { return XCTFail("expected backup") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup))
        let root = try JSONValue(data: Data(try read(rel).utf8))
        XCTAssertEqual(root["theme"], "dark")
        XCTAssertEqual(root["mcpServers"]?["other"]?["command"], "x")
        XCTAssertEqual(root["mcpServers"]?["filecaddy"]?["args"], ["mcp"])
        XCTAssertEqual(AIClients.status(claude, command: cmd, home: home), .connected)
        XCTAssertEqual(try AIClients.connect(claude, command: cmd, home: home), .alreadyConnected(path: home.appendingPathComponent(rel).path))
        XCTAssertEqual(AIClients.status(claude, command: "/elsewhere/filecaddy", home: home), .outdated)
        try AIClients.disconnect(claude, home: home)
        XCTAssertNil(try JSONValue(data: Data(try read(rel).utf8))["mcpServers"]?["filecaddy"])
    }

    func testEachJSONFormatUsesItsOwnShape() throws {
        let cases: [(String, String, (JSONValue) -> JSONValue?)] = [
            ("cursor", ".cursor/mcp.json", { $0["mcpServers"]?["filecaddy"]?["type"] }),
            ("vscode-copilot", ".copilot/mcp-config.json", { $0["mcpServers"]?["filecaddy"]?["tools"] }),
            ("zed", ".config/zed/settings.json", { $0["context_servers"]?["filecaddy"]?["command"] }),
            ("opencode", ".config/opencode/opencode.json", { $0["mcp"]?["filecaddy"]?["command"] }),
            ("amp", ".config/amp/settings.json", { $0["amp.mcpServers"]?["filecaddy"]?["args"] }),
            ("cline", ".cline/data/settings/cline_mcp_settings.json", { $0["mcpServers"]?["filecaddy"]?["disabled"] }),
        ]
        for (id, rel, probe) in cases {
            _ = try AIClients.connect(AIClients.client(id: id)!, command: cmd, home: home)
            let root = try JSONValue(data: Data(try read(rel).utf8))
            XCTAssertNotNil(probe(root), id)
        }
        let copilot = try JSONValue(data: Data(try read(".copilot/mcp-config.json").utf8))
        XCTAssertEqual(copilot["mcpServers"]?["filecaddy"]?["tools"], ["*"])
        let opencode = try JSONValue(data: Data(try read(".config/opencode/opencode.json").utf8))
        XCTAssertEqual(opencode["mcp"]?["filecaddy"]?["command"], [.string(cmd), "mcp"])
    }

    func testCommentedJSONIsLeftAlone() throws {
        try write(".config/zed/settings.json", "// my settings\n{ \"theme\": \"One Dark\" }\n")
        XCTAssertThrowsError(try AIClients.connect(AIClients.client(id: "zed")!, command: cmd, home: home))
        XCTAssertTrue(try read(".config/zed/settings.json").hasPrefix("// my settings"))
    }

    func testCodexTOML() throws {
        let codex = AIClients.client(id: "chatgpt-codex")!
        try write(".codex/config.toml", "model = \"gpt-5\"\n\n[mcp_servers.other]\ncommand = \"x\"\n")
        _ = try AIClients.connect(codex, command: cmd, home: home)
        var text = try read(".codex/config.toml")
        XCTAssertTrue(text.contains("model = \"gpt-5\""))
        XCTAssertTrue(text.contains("[mcp_servers.other]"))
        XCTAssertTrue(text.contains("[mcp_servers.filecaddy]\ncommand = \"\(cmd)\"\nargs = [\"mcp\"]"))
        XCTAssertEqual(AIClients.status(codex, command: cmd, home: home), .connected)
        _ = try AIClients.connect(codex, command: "/new/path/filecaddy", home: home)
        text = try read(".codex/config.toml")
        XCTAssertEqual(text.components(separatedBy: "[mcp_servers.filecaddy]").count, 2, "replaced, not duplicated")
        XCTAssertTrue(text.contains("/new/path/filecaddy"))
        try AIClients.disconnect(codex, home: home)
        XCTAssertFalse(try read(".codex/config.toml").contains("filecaddy"))
    }

    func testContinueAndGooseYAML() throws {
        try write(".continue/config.yaml", "name: Mine\nversion: 1.0.0\nschema: v1\nmcpServers:\n    - name: other\n      command: x\nmodels: []\n")
        _ = try AIClients.connect(AIClients.client(id: "continue")!, command: cmd, home: home)
        let cont = try read(".continue/config.yaml")
        XCTAssertTrue(cont.contains("mcpServers:\n    - name: filecaddy\n      type: stdio"), cont)
        XCTAssertTrue(cont.contains("    - name: other"))
        XCTAssertTrue(cont.contains("models: []"))

        _ = try AIClients.connect(AIClients.client(id: "goose")!, command: cmd, home: home)
        let goose = try read(".config/goose/config.yaml")
        XCTAssertTrue(goose.hasPrefix("extensions:\n  filecaddy:\n    type: stdio"), goose)
        XCTAssertEqual(AIClients.status(AIClients.client(id: "goose")!, command: cmd, home: home), .connected)
    }

    func testManualAndUnsupportedClients() {
        let msty = AIClients.client(id: "msty")!
        XCTAssertEqual(AIClients.status(msty, command: cmd, home: home), .manualOnly)
        XCTAssertTrue(AIClients.snippet(for: msty, command: cmd).contains("\"command\""))
        XCTAssertFalse(AIClients.snippet(for: msty, command: cmd).contains("mcpServers"))
        XCTAssertEqual(AIClients.status(AIClients.client(id: "perplexity")!, command: cmd, home: home), .unsupported)
        XCTAssertThrowsError(try AIClients.connect(msty, command: cmd, home: home))
    }
}
