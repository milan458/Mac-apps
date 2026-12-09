import FitCore
import FitTools
import Foundation

// `filecaddy`: every FileCaddy tool from Terminal, scripts and AI apps. Same engine, job pipeline
// and guarantees as the app (originals never changed, never larger, never silent).
//
//   filecaddy list --json
//   filecaddy describe compress-video --json
//   filecaddy run compress-video --fit-under discord ~/Movies/clip.mov --json
//   filecaddy mcp                      (MCP server over stdio for AI apps)
//   filecaddy connect cursor           (add FileCaddy to an AI app's MCP settings)

let usage = """
filecaddy: fit any file under any limit, on your Mac.

USAGE
  filecaddy list                         List tools
  filecaddy describe <tool>              Presets, defaults and the input schema of a tool (also: help <tool>)
  filecaddy targets                      Size targets usable with --fit-under
  filecaddy suggest <files…>             Tools that fit these files
  filecaddy run <tool> [options] <files or folders…>
                                         (download-video and web-to-pdf take web addresses too)
      --preset <name>                   Start from a named preset
      --fit-under <target>              discord, email, whatsapp, 25mb, 8MB …
      --set <key=value>                 Override one option (repeatable; dotted keys reach nested options)
      --options <json | @file.json>     Override several options at once
      --out <folder>                    Save results there (default: next to each original;
                                        Downloads for web addresses and downloaded videos)
      --jobs <n>                        Files processed in parallel
      --print                           Also print text results (OCR) to stdout
  filecaddy rename [options] <files or folders…>
      --template <t>                    Tokens: {name} {n} {n:3} {date} {date:yyyyMMdd} {folder}
      --find <text> --replace <text>    Find and replace in names (--regex, --match-case)
      --case <style>                    unchanged, lower, upper, title, kebab, snake
      --start <n>  --sort <name|date|given>  --lowercase-ext
      --apply                           Actually rename (default: preview only)

AI APPS
  filecaddy mcp                          Run the MCP server on stdin/stdout (AI apps start this)
  filecaddy status                       Version, licence, AI access and where AI results are saved
  filecaddy connect                      Which AI apps are on this Mac and connected
  filecaddy connect <app> | --all        Add FileCaddy to an AI app's MCP settings
  filecaddy disconnect <app>             Remove it again

Add --json to any command for machine-readable output (one JSON value on stdout).
Exit codes: 0 done, 1 a file or the command failed, 2 usage error, 3 FileCaddy isn't activated and its free trial has ended.
Originals are never modified. Results that aren't smaller are not saved for compress tools.
"""

enum Exit {
    static let ok: Int32 = 0
    static let failed: Int32 = 1
    static let usage: Int32 = 2
    static let locked: Int32 = 3
}

var arguments = Array(CommandLine.arguments.dropFirst())
let json = arguments.contains("--json")
arguments.removeAll { $0 == "--json" }

func emit(_ value: JSONValue) {
    print(value.string())
}

func fail(_ message: String, suggestion: String? = nil, code: Int32 = Exit.usage) -> Never {
    if json {
        var o: [String: JSONValue] = ["ok": false, "error": .string(message)]
        if let suggestion { o["suggestion"] = .string(suggestion) }
        emit(.object(o))
    } else {
        FileHandle.standardError.write(Data("filecaddy: \(message)\(suggestion.map { " \($0)" } ?? "")\n".utf8))
    }
    exit(code)
}

func expand(_ paths: [String], accepting accepts: ((URL) -> Bool)? = nil, links: Bool = false) -> [URL] {
    do {
        return try AgentBridge.expand(paths, accepting: accepts, links: links)
    } catch {
        let f = ToolFailure.from(error)
        fail(f.message, suggestion: f.suggestion)
    }
}

func number(_ text: String, for flag: String) -> Int {
    guard let n = Int(text) else { fail("\(flag) needs a whole number") }
    return n
}

func agentToolOrFail(_ id: String?) -> AgentTool {
    guard let id else { fail("which tool? Run `filecaddy list`.") }
    guard let t = AgentCatalog.tool(named: id) else {
        let guesses = ToolSearch.search(id, tools: ToolRegistry.descriptors).prefix(3).map(\.id)
        fail("unknown tool “\(id)”.", suggestion: guesses.isEmpty ? nil : "Did you mean: \(guesses.joined(separator: ", "))?")
    }
    return t
}

func pad(_ s: String, _ n: Int) -> String { s.padding(toLength: max(n, s.count), withPad: " ", startingAt: 0) }

// MARK: - Commands

func listTools() {
    if json { return emit(AgentBridge.listJSON(AgentCatalog.tools)) }
    for category in ToolCategory.allCases {
        let tools = ToolRegistry.tools(in: category)
        guard !tools.isEmpty else { continue }
        print("\n\(category.title)")
        for t in tools {
            let d = t.descriptor
            print("  \(pad(d.id, 20)) \(d.name): \(d.summary)")
        }
    }
    print("\nShortcuts")
    for s in ToolRegistry.shortcuts {
        print("  \(pad(s.id, 20)) \(s.name) (\(s.toolID), preset “\(s.presetName)”)")
    }
}

func describe(_ t: AgentTool) throws {
    if json { return emit(AgentBridge.describeJSON(t)) }
    let d = t.tool.descriptor
    print("\(t.title) (\(t.name))")
    print(t.summary)
    print("Accepts: \(d.accepts.map(\.title).sorted().joined(separator: ", "))\(d.mode == .combine ? " · combines all files into one result" : "")")
    if d.outputMustBeSmaller { print("Never larger: results that aren't smaller are not saved.") }
    if !t.tool.presets.isEmpty {
        print("Presets:")
        for p in t.tool.presets { print("  “\(p.name)”\(p.detail.isEmpty ? "" : ": \(p.detail)")") }
    }
    print("Default options:")
    print(t.defaults.string(pretty: true))
    print("Add --json for the full input schema.")
}

func targets() {
    if json {
        return emit(.array(SizeTargets.all.map {
            ["id": .string($0.id), "name": .string($0.name), "bytes": .int(Int($0.bytes)), "label": .string($0.label), "detail": .string($0.detail)]
        }))
    }
    for t in SizeTargets.all { print("  \(pad(t.id, 22)) \(t.label)\(t.detail.isEmpty ? "" : " (\(t.detail))")") }
}

func suggest(_ paths: [String]) {
    if json {
        let r = AgentBridge.suggest(["files": .array(paths.map { .string($0) })], tools: AgentCatalog.tools)
        if r.isError { fail(r.text, code: Exit.failed) }
        return emit(r.structured ?? [:])
    }
    let tools = ToolRegistry.suggestions(for: expand(paths))
    if tools.isEmpty { print("No tool takes all of these files together.") }
    for t in tools { print("  \(pad(t.id, 20)) \(t.descriptor.name)") }
}

func run(_ args: [String]) async throws -> Int32 {
    var rest = args[...]
    let agentTool = agentToolOrFail(rest.popFirst())
    let tool = agentTool.tool
    var preset: String? = agentTool.preset
    var fitUnder: String?
    var sets: [String] = []
    var optionsJSON: Data?
    var out: URL?
    var jobs: Int?
    var printText = false
    var paths: [String] = []

    while let a = rest.popFirst() {
        func value() -> String {
            guard let v = rest.popFirst() else { fail("\(a) needs a value") }
            return v
        }
        switch a {
        case "--preset": preset = value()
        case "--fit-under": fitUnder = value()
        case "--set": sets.append(value())
        case "--options":
            let v = value()
            if v.hasPrefix("@") {
                guard let d = FileManager.default.contents(atPath: (String(v.dropFirst()) as NSString).expandingTildeInPath) else { fail("can't read \(v)") }
                optionsJSON = d
            } else {
                optionsJSON = Data(v.utf8)
            }
        case "--out": out = URL(fileURLWithPath: (value() as NSString).expandingTildeInPath, isDirectory: true)
        case "--jobs": jobs = number(value(), for: a)
        case "--print": printText = true
        case "--help", "-h": print(usage); return Exit.ok
        default:
            if a.hasPrefix("--") { fail("unknown option \(a)") }
            paths.append(a)
        }
    }

    let license = AgentCatalog.licenseState()
    guard LicenseRules.canUse(tool.descriptor, in: license) else {
        let f = LicenseRules.lockedReason(tool.descriptor, in: license)
        fail(f.message, suggestion: f.suggestion, code: Exit.locked)
    }

    var options: Data
    if let preset {
        guard let p = try tool.presetJSON(named: preset) else {
            fail("\(tool.descriptor.name) has no preset “\(preset)”.", suggestion: "Presets: \(tool.presetNames.joined(separator: ", ")).")
        }
        options = p
    } else {
        options = try tool.defaultOptionsJSON()
    }
    if let optionsJSON { options = try OptionsCoding.merge(options, with: optionsJSON) }
    if let fitUnder {
        guard ToolForms.fields(for: tool.id).contains(where: { $0.key == "fitUnder" }) else {
            fail("\(tool.descriptor.name) doesn't have a fit-under option.")
        }
        guard SizeTargets.resolve(fitUnder) != nil else {
            fail("“\(fitUnder)” isn't a size.", suggestion: "Try 10MB, 500KB or a target from `filecaddy targets`.")
        }
        sets.insert("fitUnder=\"\(fitUnder)\"", at: 0)
    }
    if !sets.isEmpty { options = try OptionsCoding.overlay(options, assignments: sets) }
    try tool.validateOptions(options)

    let links = tool.descriptor.acceptsLinks
    let inputs = expand(paths, accepting: tool.descriptor.accepts, links: links)
    guard !inputs.isEmpty else {
        if links { fail("no web address given.", suggestion: "e.g. filecaddy run \(agentTool.name) https://example.com/page") }
        fail("no \(tool.descriptor.accepts.map(\.title).sorted().joined(separator: "/")) files given.")
    }
    if let out { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }

    let location: OutputLocation = out.map { .folder($0) } ?? WebLinks.location(for: inputs, tool: tool.descriptor, preferred: .nextToOriginal)
    let start = Date()
    let (result, summary) = await AgentBridge.execute(tool, name: agentTool.name, inputs: inputs, options: options,
                                                       location: location, maxParallel: jobs, onStatus: { _, text in
        // Stderr, so --json output stays one JSON value.
        FileHandle.standardError.write(Data("\(text)\n".utf8))
    }) { _, items, outcome in
        guard !json else { return }
        let name = items.count == 1 ? items[0].lastPathComponent : "\(items.count) files"
        switch outcome {
        case .done(let r):
            print("✓ \(name)  \(r.sizeSummary)")
            for url in r.saved { print("    → \(url.path)") }
            if let d = r.detail { print("    \(d)") }
            for n in r.notes { print("    note: \(n)") }
            if printText, let t = r.text { print(t) }
        case .skipped(let reason):
            print("– \(name)  skipped: \(reason)")
        case .failed(let f):
            print("✗ \(name)  \(f.message)" + (f.suggestion.map { " \($0)" } ?? ""))
        case .cancelled:
            print("· \(name)  cancelled")
        }
    }
    if json {
        emit(result)
    } else {
        print(String(format: "\n%@ in %.1fs", summary.headline, Date().timeIntervalSince(start)))
    }
    return summary.failed > 0 ? Exit.failed : Exit.ok
}

func rename(_ args: [String]) -> Int32 {
    let license = AgentCatalog.licenseState()
    guard LicenseRules.canUse(FileCaddyMCPHost.renameDescriptor, in: license) else {
        let f = LicenseRules.lockedReason(FileCaddyMCPHost.renameDescriptor, in: license)
        fail(f.message, suggestion: f.suggestion, code: Exit.locked)
    }
    var a: [String: JSONValue] = [:]
    var paths: [String] = []
    var rest = args[...]
    while let flag = rest.popFirst() {
        func value() -> String {
            guard let v = rest.popFirst() else { fail("\(flag) needs a value") }
            return v
        }
        switch flag {
        case "--template": a["template"] = .string(value())
        case "--find": a["find"] = .string(value())
        case "--replace": a["replace"] = .string(value())
        case "--regex": a["regex"] = true
        case "--match-case": a["matchCase"] = true
        case "--case": a["case"] = .string(value())
        case "--start": a["start"] = .int(number(value(), for: flag))
        case "--sort": a["sort"] = .string(value())
        case "--lowercase-ext": a["lowercaseExtension"] = true
        case "--apply": a["apply"] = true
        default:
            if flag.hasPrefix("--") { fail("unknown option \(flag)") }
            paths.append(flag)
        }
    }
    guard !paths.isEmpty else { fail("no files given") }
    a["files"] = .array(paths.map { .string($0) })
    let r = AgentBridge.rename(a, dateFor: { ImageIOSupport.captureDate($0) })
    guard !r.isError, let s = r.structured else { fail(r.text, code: Exit.failed) }
    if json { emit(s); return Exit.ok }
    for e in s["entries"]?.arrayValue ?? [] {
        let from = URL(fileURLWithPath: e["from"]?.stringValue ?? "").lastPathComponent
        let to = URL(fileURLWithPath: e["to"]?.stringValue ?? "").lastPathComponent
        let problem = e["problem"]?.stringValue
        let mark = problem != nil ? "✗" : (e["change"] == true ? "→" : "=")
        print("\(mark) \(from)  \(e["change"] == true ? to : "")" + (problem.map { "  (\($0))" } ?? ""))
    }
    if s["applied"] == true {
        print("\nRenamed \(s["renamed"]?.intValue ?? 0) file\(s["renamed"]?.intValue == 1 ? "" : "s").")
    } else {
        print("\nPreview only: \(s["wouldRename"]?.intValue ?? 0) would be renamed. Add --apply to rename.")
    }
    return Exit.ok
}

// MARK: - AI apps

func mcpHost() -> FileCaddyMCPHost {
    let home = AgentCatalog.home
    return FileCaddyMCPHost(tools: AgentCatalog.tools, license: { AgentCatalog.licenseState() },
                            dateFor: { ImageIOSupport.captureDate($0) },
                            settings: { AgentSettings.load(home: home) }, home: home,
                            about: { (AgentCatalog.version(), AgentCatalog.commandPath()) })
}

func serveMCP() async -> Never {
    let stdout = FileHandle.standardOutput
    let host = mcpHost()
    let server = MCPServer(info: .init(name: "filecaddy", title: "FileCaddy", version: AgentCatalog.version(),
                                       instructions: FileCaddyMCPHost.instructions),
                           host: host, send: { stdout.write(Data(($0 + "\n").utf8)) })
    do {
        for try await line in FileHandle.standardInput.bytes.lines {
            await server.receive(line)
        }
    } catch {
        FileHandle.standardError.write(Data("filecaddy mcp: \(error.localizedDescription)\n".utf8))
    }
    await server.drain()
    exit(Exit.ok)
}

func statusWord(_ s: AIClients.Status) -> String {
    switch s {
    case .connected: return "connected"
    case .notConnected: return "not connected"
    case .outdated: return "connected to an old FileCaddy path"
    case .manualOnly: return "set up in the app's own settings"
    case .unsupported: return "can't use local MCP servers"
    }
}

func connect(_ args: [String], remove: Bool) -> Int32 {
    let home = AgentCatalog.home
    let command = AgentCatalog.commandPath()
    let all = args.contains("--all")
    let ids = args.filter { !$0.hasPrefix("--") }

    if ids.isEmpty && !all {
        let rows = AIClients.all.map { c -> JSONValue in
            [
                "id": .string(c.id), "name": .string(c.name), "group": .string(c.group.rawValue),
                "present": .bool(AIClients.isPresent(c, home: home)),
                "status": .string("\(AIClients.status(c, command: command, home: home))"),
                "config": AIClients.configPath(c, home: home).map { .string($0.path) } ?? .null,
            ]
        }
        if json { emit(["command": .string(command), "apps": .array(rows)]); return Exit.ok }
        print("FileCaddy's MCP command: \(command) mcp\n")
        for group in AIClient.Group.allCases {
            print(group.rawValue)
            for c in AIClients.all where c.group == group {
                let here = AIClients.isPresent(c, home: home) ? "●" : "○"
                print("  \(here) \(pad(c.id, 18)) \(pad(c.name, 30)) \(statusWord(AIClients.status(c, command: command, home: home)))")
            }
        }
        print("\n● on this Mac. Connect one with `filecaddy connect <id>`, or every app found with `filecaddy connect --all`.")
        return Exit.ok
    }

    var targets: [AIClient] = []
    if all {
        targets = AIClients.all.filter { $0.canConnectAutomatically && AIClients.isPresent($0, home: home) }
    }
    for id in ids {
        guard let c = AIClients.client(id: id) else {
            fail("unknown app “\(id)”.", suggestion: "Run `filecaddy connect` to see the list.")
        }
        targets.append(c)
    }

    var results: [JSONValue] = []
    var failed = false
    for c in targets {
        var row: [String: JSONValue] = ["id": .string(c.id), "name": .string(c.name)]
        switch c.setup {
        case .unsupported(let why):
            row["result"] = "unsupported"; row["message"] = .string(why)
        case .manual(let steps):
            row["result"] = "manual"; row["message"] = .string(steps)
            row["snippet"] = .string(AIClients.snippet(for: c, command: command))
        case .file:
            do {
                if remove {
                    try AIClients.disconnect(c, home: home)
                    row["result"] = "removed"
                } else {
                    switch try AIClients.connect(c, command: command, home: home) {
                    case .added(let path, let backup):
                        row["result"] = "added"; row["config"] = .string(path)
                        if let backup { row["backup"] = .string(backup) }
                    case .alreadyConnected(let path):
                        row["result"] = "already connected"; row["config"] = .string(path)
                    }
                }
                if let note = c.note { row["message"] = .string(note) }
            } catch {
                failed = true
                let f = ToolFailure.from(error)
                row["result"] = "failed"; row["message"] = .string(f.message)
                if let s = f.suggestion { row["snippet"] = .string(s) }
            }
        }
        results.append(.object(row))
    }

    if json {
        emit(["command": .string(command), "results": .array(results)])
    } else {
        if targets.isEmpty { print("No AI apps that FileCaddy can set up automatically were found on this Mac.") }
        for r in results {
            print("\(r["name"]?.stringValue ?? ""): \(r["result"]?.stringValue ?? "")\(r["config"]?.stringValue.map { " (\($0))" } ?? "")")
            if let m = r["message"]?.stringValue { print("  \(m)") }
            if let s = r["snippet"]?.stringValue { print(s.split(separator: "\n").map { "    \($0)" }.joined(separator: "\n")) }
        }
    }
    return failed ? Exit.failed : Exit.ok
}

// MARK: - Main

let command = arguments.isEmpty ? "--help" : arguments.removeFirst()

do {
    switch command {
    case "list":
        listTools()
    case "describe", "info":
        try describe(agentToolOrFail(arguments.first))
    case "status":
        let r = await mcpHost().callTool(name: "filecaddy_status", arguments: [:], progress: { _, _ in })
        if json { emit(r.structured ?? [:]) } else { print(r.structured?.string(pretty: true) ?? r.text) }
    case "targets":
        targets()
    case "suggest":
        suggest(arguments)
    case "run":
        exit(try await run(arguments))
    case "rename":
        exit(rename(arguments))
    case "mcp":
        await serveMCP()
    case "connect":
        exit(connect(arguments, remove: false))
    case "disconnect":
        exit(connect(arguments, remove: true))
    case PDFEngineProcess.command:
        // Internal: the app and this command run Compress PDF's PDFKit work in a separate process.
        guard LicenseRules.canUse(CompressPDFTool().descriptor, in: AgentCatalog.licenseState()) else { exit(Exit.locked) }
        PDFEngineProcess.childMain(arguments) { line in
            FileHandle.standardOutput.write(Data((line + "\n").utf8))
        }
    case "version", "--version":
        if json { emit(["version": .string(AgentCatalog.version()), "command": .string(AgentCatalog.commandPath())]) } else { print(AgentCatalog.version()) }
    case "--help", "-h", "help":
        if let id = arguments.first { try describe(agentToolOrFail(id)) } else { print(usage) }
    default:
        // `filecaddy compress-video file.mov` works as a shorthand for `run`.
        if AgentCatalog.tool(named: command) != nil {
            exit(try await run([command] + arguments))
        }
        fail("unknown command “\(command)”.", suggestion: json ? nil : "\n\n\(usage)")
    }
} catch let f as ToolFailure {
    fail(f.message, suggestion: f.suggestion, code: Exit.failed)
} catch {
    let f = ToolFailure.from(error)
    fail(f.message, suggestion: f.suggestion, code: Exit.failed)
}
