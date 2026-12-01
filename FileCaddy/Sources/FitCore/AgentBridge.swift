import Foundation

// How AI apps and scripts use FileCaddy: the same tools, options and guarantees as the app,
// described as JSON and run with JSON arguments. Used by `filecaddy … --json` and `filecaddy mcp`.

/// A tool as AI apps see it. Aliases such as "heic-to-jpg" are a tool plus a preset.
public struct AgentTool: Sendable {
    public let name: String
    public let title: String
    public let summary: String
    public let tool: AnyTool
    public let fields: [OptionField]
    public let preset: String?

    public init(name: String, title: String, summary: String, tool: AnyTool, fields: [OptionField], preset: String? = nil) {
        self.name = name
        self.title = title
        self.summary = summary
        self.tool = tool
        self.fields = fields
        self.preset = preset
    }

    public init(_ tool: AnyTool, fields: [OptionField]) {
        self.init(name: tool.id, title: tool.descriptor.name, summary: tool.descriptor.summary, tool: tool, fields: fields)
    }

    public var defaults: JSONValue {
        let data = (try? preset.flatMap { try tool.presetJSON(named: $0) }) ?? (try? tool.defaultOptionsJSON())
        return data.flatMap { try? JSONValue(data: $0) } ?? [:]
    }

    public var inputSchema: JSONValue {
        let d = tool.descriptor
        return ToolSchema.inputSchema(fields: fields, defaults: defaults, presets: tool.presets,
                                      accepts: Array(d.accepts), combines: d.mode == .combine)
    }

    /// The description an AI model reads before choosing the tool.
    public var aiDescription: String {
        let d = tool.descriptor
        var parts = [summary]
        parts.append("Accepts \(d.accepts.map { $0.title.lowercased() }.sorted().joined(separator: ", ")) files"
            + (d.mode == .combine ? " and combines them into one result." : "; each file gets its own result."))
        parts.append("Runs on this Mac; nothing is uploaded. Originals are never changed: results are saved next to each original, or in outputFolder, under a new name.")
        if d.outputMustBeSmaller { parts.append("A result that isn't smaller than its original is not saved (reported as skipped).") }
        if let preset { parts.append("Uses the “\(preset)” preset of \(d.name).") }
        parts.append(d.isFree ? "Free tool." : "Needs FileCaddy's trial or a licence.")
        return parts.joined(separator: " ")
    }
}

public enum AgentBridge {
    // MARK: Describe

    public static func listJSON(_ tools: [AgentTool]) -> JSONValue {
        .array(tools.map { t in
            let d = t.tool.descriptor
            return [
                "id": .string(t.name), "title": .string(t.title), "description": .string(t.summary),
                "categories": .array(d.categories.map { .string($0.rawValue) }),
                "accepts": .array(d.accepts.map(\.rawValue).sorted().map { .string($0) }),
                "free": .bool(d.isFree),
            ]
        })
    }

    public static func describeJSON(_ t: AgentTool) -> JSONValue {
        let d = t.tool.descriptor
        return [
            "id": .string(t.name), "title": .string(t.title), "description": .string(t.summary),
            "aiDescription": .string(t.aiDescription),
            "categories": .array(d.categories.map { .string($0.rawValue) }),
            "accepts": .array(d.accepts.map(\.rawValue).sorted().map { .string($0) }),
            "combinesFiles": .bool(d.mode == .combine), "free": .bool(d.isFree), "neverLarger": .bool(d.outputMustBeSmaller),
            "presets": .array(t.tool.presets.map { ["name": .string($0.name), "detail": .string($0.detail)] }),
            "defaults": t.defaults, "inputSchema": t.inputSchema,
        ]
    }

    public static func mcpTool(_ t: AgentTool) -> MCPTool {
        MCPTool(name: t.name, title: t.title, description: t.aiDescription, inputSchema: t.inputSchema,
                outputSchema: ToolSchema.runResultSchema,
                annotations: ["title": .string(t.title), "readOnlyHint": false, "destructiveHint": false,
                              "idempotentHint": false, "openWorldHint": false])
    }

    // MARK: Arguments

    /// Paths from a JSON argument: one string or an array of strings.
    public static func paths(_ value: JSONValue?) -> [String] {
        switch value {
        case .string(let s)?: return [s]
        case .array(let a)?: return a.compactMap(\.stringValue)
        default: return []
        }
    }

    /// Expands folders (recursively, skipping hidden files) and keeps the given order for files.
    public static func expand(_ paths: [String], accepting accepts: ((URL) -> Bool)? = nil) throws -> [URL] {
        let fm = FileManager.default
        var out: [URL] = []
        for path in paths {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
                throw ToolFailure("No such file or folder: \(path).", suggestion: "Use an absolute path, e.g. /Users/you/Movies/clip.mov.")
            }
            if isDir.boolValue {
                let items = (fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])?
                    .compactMap { $0 as? URL } ?? [])
                    .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                out += items.filter { accepts?($0) ?? true }
            } else {
                out.append(url)
            }
        }
        return out
    }

    /// Options JSON for a run: the preset (or defaults), with every non-reserved argument merged on top.
    public static func options(for t: AgentTool, arguments: [String: JSONValue]) throws -> Data {
        let tool = t.tool
        let presetName = arguments["preset"]?.stringValue ?? t.preset
        var options: Data
        if let presetName {
            guard let p = try tool.presetJSON(named: presetName) else {
                throw ToolFailure("\(tool.descriptor.name) has no preset “\(presetName)”.",
                                  suggestion: "Presets: \(tool.presetNames.joined(separator: ", ")).")
            }
            options = p
        } else {
            options = try tool.defaultOptionsJSON()
        }
        var overrides = arguments
        for key in ToolSchema.reservedKeys { overrides[key] = nil }
        if let target = overrides["fitUnder"]?.stringValue, !target.isEmpty, SizeTargets.resolve(target) == nil {
            throw ToolFailure("“\(target)” isn't a size.", suggestion: "Use a size like 8 MB or 500 KB, or one of: \(SizeTargets.all.map(\.id).joined(separator: ", ")).")
        }
        if !overrides.isEmpty {
            options = try OptionsCoding.merge(options, with: JSONValue.object(overrides).data())
        }
        try tool.validateOptions(options)
        return options
    }

    // MARK: Run

    /// Runs a tool from JSON arguments. Never throws: problems come back as an error result.
    public static func run(_ t: AgentTool, arguments: [String: JSONValue], license: LicenseState,
                           progress: @escaping @Sendable (Double, String?) async -> Void = { _, _ in }) async -> MCPToolResult {
        let d = t.tool.descriptor
        guard LicenseRules.canUse(d, in: license) else {
            return .failure(LicenseRules.lockedReason(d, in: license).description)
        }
        let inputs: [URL]
        let options: Data
        let location: OutputLocation
        do {
            let given = paths(arguments["files"])
            guard !given.isEmpty else { throw ToolFailure("No files given.", suggestion: "Pass absolute paths in “files”.") }
            inputs = try expand(given, accepting: d.accepts)
            guard !inputs.isEmpty else {
                throw ToolFailure("No \(d.accepts.map { $0.title.lowercased() }.sorted().joined(separator: "/")) files in \(given.joined(separator: ", ")).")
            }
            options = try self.options(for: t, arguments: arguments)
            if let folder = arguments["outputFolder"]?.stringValue, !folder.isEmpty {
                let url = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                location = .folder(url)
            } else {
                location = .nextToOriginal
            }
        } catch {
            return .failure(ToolFailure.from(error).description)
        }

        let (result, summary) = await execute(t.tool, name: t.name, inputs: inputs, options: options, location: location,
                                              progress: progress)
        return MCPToolResult(text: result.string(), structured: result, isError: summary.done == 0 && summary.failed > 0)
    }

    /// Runs prepared inputs and options through the job runner and reports in the run-result shape.
    /// `onFinished` sees each item as it ends (the CLI prints lines from it).
    public static func execute(_ tool: AnyTool, name: String, inputs: [URL], options: Data, location: OutputLocation,
                               maxParallel: Int? = nil,
                               progress: @escaping @Sendable (Double, String?) async -> Void = { _, _ in },
                               onFinished: (Int, [URL], ItemOutcome) -> Void = { _, _, _ in }) async -> (JSONValue, JobSummary) {
        let items = JobRunner.items(for: tool.descriptor, inputs: inputs)
        var fractions = [Double](repeating: 0, count: items.count)
        var outcomes = [ItemOutcome](repeating: .cancelled, count: items.count)
        var finished = 0
        for await event in JobRunner().run(tool: tool, inputs: inputs, options: options, location: location, maxParallel: maxParallel) {
            switch event {
            case .progress(let i, let f):
                fractions[i] = f
            case .finished(let i, let outcome):
                fractions[i] = 1
                outcomes[i] = outcome
                finished += 1
                onFinished(i, items[i], outcome)
            default:
                continue
            }
            let overall = fractions.reduce(0, +) / Double(max(items.count, 1))
            await progress(overall, items.count > 1 ? "\(finished) of \(items.count) done" : nil)
        }
        return (resultJSON(tool: name, items: items, outcomes: outcomes), JobSummary(outcomes))
    }

    public static func resultJSON(tool: String, items: [[URL]], outcomes: [ItemOutcome]) -> JSONValue {
        let summary = JobSummary(outcomes)
        let rows: [JSONValue] = zip(items, outcomes).map { inputs, outcome in
            var row: [String: JSONValue] = ["inputs": .array(inputs.map { .string($0.path) })]
            switch outcome {
            case .done(let r):
                row["status"] = "done"
                row["outputs"] = .array(r.saved.map { .string($0.path) })
                row["inputBytes"] = .int(Int(r.inputBytes))
                row["outputBytes"] = .int(Int(r.outputBytes))
                if !r.notes.isEmpty { row["notes"] = .array(r.notes.map { .string($0) }) }
                if let detail = r.detail { row["detail"] = .string(detail) }
                if let text = r.text { row["text"] = .string(text) }
            case .skipped(let reason):
                row["status"] = "skipped"
                row["reason"] = .string(reason)
            case .failed(let f):
                row["status"] = "failed"
                row["reason"] = .string(f.message)
                if let s = f.suggestion { row["suggestion"] = .string(s) }
            case .cancelled:
                row["status"] = "cancelled"
            }
            return .object(row)
        }
        return ["ok": .bool(summary.failed == 0 && summary.cancelled == 0), "tool": .string(tool),
                "summary": .string(summary.headline), "items": .array(rows)]
    }

    // MARK: Suggest and rename

    public static let suggestTool = MCPTool(
        name: "suggest-tools", title: "Suggest tools",
        description: "Which FileCaddy tools can work on these files, best first, with each file's kind and size. Read-only.",
        inputSchema: ["type": "object", "required": ["files"], "properties": [
            "files": ["type": "array", "minItems": 1, "items": ["type": "string"], "description": "Absolute paths of files or folders."],
        ]],
        annotations: ["title": "Suggest tools", "readOnlyHint": true, "openWorldHint": false])

    public static func suggest(_ arguments: [String: JSONValue], tools: [AgentTool]) -> MCPToolResult {
        do {
            let files = try expand(paths(arguments["files"]))
            guard !files.isEmpty else { throw ToolFailure("No files given.") }
            let ids = ToolSearch.suggestions(for: files, among: tools.filter { $0.preset == nil }.map(\.tool.descriptor)).map(\.id)
            let picks = ids.compactMap { id in tools.first { $0.name == id } }
            let fm = FileManager.default
            let result: JSONValue = [
                "files": .array(files.map { url in
                    let bytes = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
                    return ["path": .string(url.path), "kind": .string(FileKind.of(url).rawValue), "bytes": .int(Int(bytes))]
                }),
                "tools": .array(picks.map { ["id": .string($0.name), "title": .string($0.title), "description": .string($0.summary)] }),
            ]
            return .success(result)
        } catch {
            return .failure(ToolFailure.from(error).description)
        }
    }

    public static let renameTool = MCPTool(
        name: "rename-files", title: "Batch rename files",
        description: "Renames files in place from a template, find and replace, and a case style. Previews by default: set apply to true to rename. Free tool; nothing is uploaded, and only names change, never contents.",
        inputSchema: ["type": "object", "required": ["files"], "properties": [
            "files": ["type": "array", "minItems": 1, "items": ["type": "string"], "description": "Absolute paths of files or folders."],
            "template": ["type": "string", "default": "{name}", "description": "New name without extension. Tokens: {name} {n} {n:3} {date} {date:yyyyMMdd} {folder}."],
            "find": ["type": "string", "description": "Text to find in each name."],
            "replace": ["type": "string", "description": "Replacement for find."],
            "regex": ["type": "boolean", "default": false, "description": "Treat find as a regular expression."],
            "matchCase": ["type": "boolean", "default": false],
            "case": ["type": "string", "enum": .array(RenameOptions.CaseStyle.allCases.map { .string($0.rawValue) }), "default": "unchanged"],
            "start": ["type": "integer", "default": 1, "description": "First number for {n}."],
            "sort": ["type": "string", "enum": ["name", "date", "given"], "default": "name", "description": "Order for numbering."],
            "lowercaseExtension": ["type": "boolean", "default": false],
            "apply": ["type": "boolean", "default": false, "description": "False previews the new names; true renames."],
        ]],
        annotations: ["title": "Batch rename files", "readOnlyHint": false, "destructiveHint": true, "idempotentHint": false, "openWorldHint": false])

    public static func rename(_ a: [String: JSONValue], dateFor: (URL) -> Date?) -> MCPToolResult {
        do {
            var o = RenameOptions()
            if let v = a["template"]?.stringValue { o.template = v }
            if let v = a["find"]?.stringValue { o.find = v }
            if let v = a["replace"]?.stringValue { o.replace = v }
            if let v = a["regex"]?.boolValue { o.useRegex = v }
            if let v = a["matchCase"]?.boolValue { o.matchCase = v }
            if let v = a["case"]?.stringValue {
                guard let c = RenameOptions.CaseStyle(rawValue: v) else { throw ToolFailure("Unknown case style “\(v)”.") }
                o.caseStyle = c
            }
            if let v = a["start"]?.intValue { o.startNumber = v }
            if let v = a["sort"]?.stringValue { o.sortBy = v }
            if let v = a["lowercaseExtension"]?.boolValue { o.lowercaseExtension = v }
            let files = try expand(paths(a["files"]))
            guard !files.isEmpty else { throw ToolFailure("No files given.") }
            let plan = BatchRename.plan(files, options: o, dateFor: dateFor)
            var renamed = 0
            let apply = a["apply"]?.boolValue ?? false
            if apply {
                guard plan.problems.isEmpty else {
                    throw ToolFailure("Nothing was renamed: \(plan.problems.count) name\(plan.problems.count == 1 ? " has" : "s have") a problem.",
                                      suggestion: plan.problems.prefix(3).compactMap { "\($0.source.lastPathComponent): \($0.problem ?? "")" }.joined(separator: "; "))
                }
                renamed = try BatchRename.apply(plan).moves.count
            }
            let result: JSONValue = [
                "applied": .bool(apply), "renamed": .int(renamed), "wouldRename": .int(plan.changes.count),
                "entries": .array(plan.entries.map { e in
                    var row: [String: JSONValue] = ["from": .string(e.source.path), "to": .string(e.destination.path),
                                                    "change": .bool(e.isChange)]
                    if let p = e.problem { row["problem"] = .string(p) }
                    return .object(row)
                }),
            ]
            return .success(result)
        } catch {
            return .failure(ToolFailure.from(error).description)
        }
    }
}

/// The MCP host behind `filecaddy mcp`: every FileCaddy tool, plus suggest and rename.
public struct FileCaddyMCPHost: MCPToolHost {
    public let tools: [AgentTool]
    let license: @Sendable () -> LicenseState
    let dateFor: @Sendable (URL) -> Date?

    public init(tools: [AgentTool], license: @escaping @Sendable () -> LicenseState,
                dateFor: @escaping @Sendable (URL) -> Date? = { _ in nil }) {
        self.tools = tools
        self.license = license
        self.dateFor = dateFor
    }

    public func listTools() -> [MCPTool] {
        [AgentBridge.suggestTool] + tools.map(AgentBridge.mcpTool) + [AgentBridge.renameTool]
    }

    public func callTool(name: String, arguments: [String: JSONValue],
                         progress: @escaping @Sendable (Double, String?) async -> Void) async -> MCPToolResult {
        switch name {
        case AgentBridge.suggestTool.name:
            return AgentBridge.suggest(arguments, tools: tools)
        case AgentBridge.renameTool.name:
            return AgentBridge.rename(arguments, dateFor: dateFor)
        default:
            guard let t = tools.first(where: { $0.name == name }) else { return .failure("Unknown tool: \(name).") }
            return await AgentBridge.run(t, arguments: arguments, license: license(), progress: progress)
        }
    }

    public static let instructions = """
    FileCaddy's tools work on files on this Mac: compress video, PDFs and images under a size limit \
    (fitUnder: "discord", "email", "8 MB"…), convert, trim, merge and split PDFs, OCR, remove backgrounds, \
    batch rename. Pass absolute paths. Originals are never changed; results are saved next to each \
    original (or in outputFolder) and their paths are returned. Call suggest-tools when unsure which tool fits.
    """
}
