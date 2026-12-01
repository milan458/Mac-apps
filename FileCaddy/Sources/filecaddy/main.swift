import FitCore
import FitTools
import Foundation

// `filecaddy`: run any tool from Terminal. Same engine and job pipeline as the app.
//
//   filecaddy list
//   filecaddy info compress-video
//   filecaddy run compress-video --fit-under discord ~/Movies/clip.mov
//   filecaddy run convert-images --preset JPG --out ~/Desktop/jpgs ~/Pictures/*.heic
//   filecaddy run resize-images --set longEdge=1600 photos/
//   filecaddy rename --template "{date}-{n:3}" --apply ~/Pictures/trip
//   filecaddy suggest file.pdf photo.png

let usage = """
filecaddy: fit any file under any limit, on your Mac.

USAGE
  filecaddy list                         List tools (★ = free tier)
  filecaddy info <tool>                  Presets and default options of a tool
  filecaddy targets                      Size targets usable with --fit-under
  filecaddy suggest <files…>             Tools that fit these files
  filecaddy run <tool> [options] <files or folders…>
      --preset <name>                   Start from a named preset
      --fit-under <target>              discord, email, whatsapp, 25mb, 8MB …
      --set <key=value>                 Override one option (repeatable; dotted keys reach nested options)
      --options <json | @file.json>     Override several options at once
      --out <folder>                    Save results there (default: next to each original)
      --jobs <n>                        Files processed in parallel
      --print                           Also print text results (OCR) to stdout
  filecaddy rename [options] <files or folders…>
      --template <t>                    Tokens: {name} {n} {n:3} {date} {date:yyyyMMdd} {folder}
      --find <text> --replace <text>    Find and replace in names (--regex, --match-case)
      --case <style>                    unchanged, lower, upper, title, kebab, snake
      --start <n>  --sort <name|date|given>  --lowercase-ext
      --apply                           Actually rename (default: preview only)

Originals are never modified. Results that aren't smaller are not saved for compress tools.
"""

struct UsageError: Error { let message: String }

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data("filecaddy: \(message)\n".utf8))
    exit(code)
}

/// Expands folders (recursively, skipping hidden files) and keeps the given order for files.
func expand(_ paths: [String], accepting accepts: ((URL) -> Bool)? = nil) -> [URL] {
    let fm = FileManager.default
    var out: [URL] = []
    for path in paths {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { fail("no such file: \(path)") }
        if isDir.boolValue {
            let items = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])?
                .compactMap { $0 as? URL }
                .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } ?? []
            out += items.filter { accepts?($0) ?? true }
        } else {
            out.append(url)
        }
    }
    return out
}

func number(_ text: String, for flag: String) -> Int {
    guard let n = Int(text) else { fail("\(flag) needs a whole number") }
    return n
}

func toolOrFail(_ id: String?) -> AnyTool {
    guard let id else { fail("which tool? Run `filecaddy list`.") }
    guard let tool = ToolRegistry.tool(id: id) else {
        let guesses = ToolSearch.search(id, tools: ToolRegistry.descriptors).prefix(3).map(\.id)
        fail("unknown tool “\(id)”." + (guesses.isEmpty ? "" : " Did you mean: \(guesses.joined(separator: ", "))?"))
    }
    return tool
}

func printJSON(_ data: Data) {
    print(String(decoding: data, as: UTF8.self))
}

// MARK: - Commands

func listTools() {
    for category in ToolCategory.allCases {
        let tools = ToolRegistry.tools(in: category)
        guard !tools.isEmpty else { continue }
        print("\n\(category.title)")
        for t in tools {
            let d = t.descriptor
            let star = d.isFree ? "★" : " "
            print("  \(star) \(d.id.padding(toLength: 20, withPad: " ", startingAt: 0)) \(d.name): \(d.summary)")
        }
    }
    print("\nShortcuts")
    for s in ToolRegistry.shortcuts {
        print("    \(s.id.padding(toLength: 20, withPad: " ", startingAt: 0)) \(s.name) (\(s.toolID), preset “\(s.presetName)”)")
    }
}

func info(_ tool: AnyTool) throws {
    let d = tool.descriptor
    print("\(d.name) (\(d.id))\(d.isFree ? " ★ free" : "")")
    print(d.summary)
    print("Accepts: \(d.accepts.map(\.title).sorted().joined(separator: ", "))\(d.mode == .combine ? " · combines all files into one result" : "")")
    if d.outputMustBeSmaller { print("Never larger: results that aren't smaller are not saved.") }
    if !tool.presetNames.isEmpty { print("Presets: \(tool.presetNames.map { "“\($0)”" }.joined(separator: ", "))") }
    print("Default options:")
    printJSON(try tool.defaultOptionsJSON())
}

func run(_ args: [String]) async throws -> Int32 {
    var rest = args[...]
    let tool = toolOrFail(rest.popFirst())
    var preset: String?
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
        case "--help", "-h": print(usage); return 0
        default:
            if a.hasPrefix("--") { fail("unknown option \(a)") }
            paths.append(a)
        }
    }

    var options: Data
    if let preset {
        guard let p = try tool.presetJSON(named: preset) else {
            fail("\(tool.descriptor.name) has no preset “\(preset)”. Presets: \(tool.presetNames.joined(separator: ", "))")
        }
        options = p
    } else if let shortcut = ToolRegistry.shortcuts.first(where: { $0.id == args.first?.lowercased() }),
              let p = try tool.presetJSON(named: shortcut.presetName) {
        options = p
    } else {
        options = try tool.defaultOptionsJSON()
    }
    if let optionsJSON { options = try OptionsCoding.merge(options, with: optionsJSON) }
    if let fitUnder {
        // Optional options are left out of the JSON when unset, so check by id rather than by key.
        let fitTools: Set<String> = ["compress-video", "compress-pdf", "compress-images", "video-to-gif"]
        guard fitTools.contains(tool.id) else { fail("\(tool.descriptor.name) doesn't have a fit-under option.") }
        guard SizeTargets.resolve(fitUnder) != nil else { fail("“\(fitUnder)” isn't a size. Try 10MB, 500KB or a target from `filecaddy targets`.") }
        sets.insert("fitUnder=\"\(fitUnder)\"", at: 0)
    }
    if !sets.isEmpty { options = try OptionsCoding.overlay(options, assignments: sets) }

    let inputs = expand(paths, accepting: tool.descriptor.accepts)
    guard !inputs.isEmpty else { fail("no \(tool.descriptor.accepts.map(\.title).sorted().joined(separator: "/")) files given.") }

    let location: OutputLocation = out.map { .folder($0) } ?? .nextToOriginal
    let items = JobRunner.items(for: tool.descriptor, inputs: inputs)
    let start = Date()
    let shouldPrintText = printText
    let outcomes = await JobRunner().runToCompletion(tool: tool, inputs: inputs, options: options, location: location, maxParallel: jobs) { event in
        guard case .finished(let i, let outcome) = event else { return }
        let name = items[i].count == 1 ? items[i][0].lastPathComponent : "\(items[i].count) files"
        switch outcome {
        case .done(let r):
            print("✓ \(name)  \(r.sizeSummary)")
            for url in r.saved { print("    → \(url.path)") }
            if let d = r.detail { print("    \(d)") }
            for n in r.notes { print("    note: \(n)") }
            if shouldPrintText, let t = r.text { print(t) }
        case .skipped(let reason):
            print("– \(name)  skipped: \(reason)")
        case .failed(let f):
            print("✗ \(name)  \(f.message)" + (f.suggestion.map { " \($0)" } ?? ""))
        case .cancelled:
            print("· \(name)  cancelled")
        }
    }
    let summary = JobSummary(outcomes)
    print(String(format: "\n%@ in %.1fs", summary.headline, Date().timeIntervalSince(start)))
    return summary.failed > 0 ? 1 : 0
}

func rename(_ args: [String]) throws -> Int32 {
    var o = RenameOptions()
    var apply = false
    var paths: [String] = []
    var rest = args[...]
    while let a = rest.popFirst() {
        func value() -> String {
            guard let v = rest.popFirst() else { fail("\(a) needs a value") }
            return v
        }
        switch a {
        case "--template": o.template = value()
        case "--find": o.find = value()
        case "--replace": o.replace = value()
        case "--regex": o.useRegex = true
        case "--match-case": o.matchCase = true
        case "--case":
            let v = value()
            guard let c = RenameOptions.CaseStyle(rawValue: v) else { fail("unknown case style \(v)") }
            o.caseStyle = c
        case "--start": o.startNumber = number(value(), for: a)
        case "--sort": o.sortBy = value()
        case "--lowercase-ext": o.lowercaseExtension = true
        case "--apply": apply = true
        default:
            if a.hasPrefix("--") { fail("unknown option \(a)") }
            paths.append(a)
        }
    }
    let files = expand(paths)
    guard !files.isEmpty else { fail("no files given") }
    let plan = BatchRename.plan(files, options: o, dateFor: ImageIOSupport.captureDate)
    for e in plan.entries {
        let mark = e.problem != nil ? "✗" : (e.isChange ? "→" : "=")
        print("\(mark) \(e.source.lastPathComponent)  \(e.isChange ? e.newName : "")" + (e.problem.map { "  (\($0))" } ?? ""))
    }
    guard apply else {
        print("\nPreview only: \(plan.changes.count) of \(plan.entries.count) would be renamed. Add --apply to rename.")
        return plan.problems.isEmpty ? 0 : 1
    }
    let record = try BatchRename.apply(plan)
    print("\nRenamed \(record.moves.count) file\(record.moves.count == 1 ? "" : "s").")
    return 0
}

// MARK: - Main

var arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.isEmpty ? "--help" : arguments.removeFirst()

do {
    switch command {
    case "list":
        listTools()
    case "info":
        try info(toolOrFail(arguments.first))
    case "targets":
        for t in SizeTargets.all { print("  \(t.id.padding(toLength: 22, withPad: " ", startingAt: 0)) \(t.label)\(t.detail.isEmpty ? "" : " (\(t.detail))")") }
    case "suggest":
        let files = expand(arguments)
        let tools = ToolRegistry.suggestions(for: files)
        if tools.isEmpty { print("No tool takes all of these files together.") }
        for t in tools { print("  \(t.id.padding(toLength: 20, withPad: " ", startingAt: 0)) \(t.descriptor.name)") }
    case "run":
        exit(try await run(arguments))
    case "rename":
        exit(try rename(arguments))
    case "--help", "-h", "help":
        print(usage)
    default:
        // `filecaddy compress-video file.mov` works as a shorthand for `run`.
        if ToolRegistry.tool(id: command) != nil {
            exit(try await run([command] + arguments))
        }
        fail("unknown command “\(command)”.\n\n\(usage)")
    }
} catch let f as ToolFailure {
    fail(f.description, code: 1)
} catch {
    fail(ToolFailure.from(error).description, code: 1)
}
