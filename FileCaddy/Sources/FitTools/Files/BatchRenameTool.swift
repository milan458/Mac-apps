import Foundation
import FitCore

/// Batch Rename: renames many files at once with `BatchRename` (find and replace, then a
/// template with numbers and dates, then a case style).
///
/// Unlike most tools it changes the originals: their names, never their contents. All files
/// run as one item, so numbering follows the chosen order. Every new name is checked before
/// anything happens (valid, not empty, unique in the batch, not taken in the folder); if any
/// name has a problem, nothing is renamed. Renames go through temporary names so swaps work,
/// a rename never replaces a file, and a failure part-way undoes the renames already made.
/// The result text lists old → new for every file. "Preview only" shows that list and
/// changes nothing.
public struct BatchRenameTool: FileTool {
    public struct Options: ToolOptions {
        public var find: String = ""
        public var replace: String = ""
        public var matchCase: Bool = false
        public var useRegex: Bool = false
        /// Tokens: {name} {n} {n:3} {date} {date:yyyyMMdd} {folder}. The extension is kept.
        public var template: String = "{name}"
        public var startNumber: Int = 1
        public var numberStep: Int = 1
        public var caseStyle: RenameOptions.CaseStyle = .unchanged
        public var lowercaseExtension: Bool = false
        /// Order for numbering: "name", "date" or "given".
        public var sortBy: String = "name"
        /// List the new names without renaming anything.
        public var previewOnly: Bool = false

        public init() {}

        init(_ r: RenameOptions) {
            find = r.find
            replace = r.replace
            matchCase = r.matchCase
            useRegex = r.useRegex
            template = r.template
            startNumber = r.startNumber
            numberStep = r.numberStep
            caseStyle = r.caseStyle
            lowercaseExtension = r.lowercaseExtension
            sortBy = r.sortBy
        }

        public var renameOptions: RenameOptions {
            var r = RenameOptions()
            r.find = find
            r.replace = replace
            r.matchCase = matchCase
            r.useRegex = useRegex
            r.template = template
            r.startNumber = startNumber
            r.numberStep = numberStep
            r.caseStyle = caseStyle
            r.lowercaseExtension = lowercaseExtension
            r.sortBy = sortBy
            return r
        }

        public static var presets: [ToolPreset<Options>] {
            RenameOptions.presets.map { ToolPreset($0.name, detail: $0.detail, Options($0.options)) }
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "batch-rename", name: "Batch Rename",
                       summary: "Rename many files at once with find and replace, numbers and dates.",
                       categories: [.files], accepts: Set(FileKind.allCases), mode: .combine,
                       keywords: ["rename", "file names", "numbering", "sequence", "find and replace", "regex", "lowercase"],
                       pickerRank: 90, changesOriginals: true)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let plan = BatchRename.plan(job.inputs, options: o.renameOptions, dateFor: { ImageIOSupport.captureDate($0) })
        let problems = plan.problems
        if !problems.isEmpty {
            let list = problems.prefix(3).map { "\($0.source.lastPathComponent): \($0.problem ?? "")" }.joined(separator: " ")
            throw ToolFailure("Nothing was renamed: \(problems.count) new name\(problems.count == 1 ? " has" : "s have") a problem.",
                              suggestion: list + (problems.count > 3 ? " And \(problems.count - 3) more." : ""))
        }
        let changes = plan.changes
        guard !changes.isEmpty else {
            throw ToolSkip("The new names are the same as the current ones, so nothing was renamed.")
        }
        job.progress(0.3)
        let report = Self.report(plan, applied: !o.previewOnly)
        if o.previewOnly {
            return ToolProduct(notes: ["Preview only: nothing was renamed. Turn off Preview only to rename."],
                               text: report, detail: "\(changes.count) new name\(changes.count == 1 ? "" : "s")")
        }
        try Task.checkCancellation()
        let record = try BatchRename.apply(plan)
        let n = record.moves.count
        return ToolProduct(notes: ["Renamed in place. Only the names changed."],
                           text: report, detail: "Renamed \(n) file\(n == 1 ? "" : "s")")
    }

    /// "Renamed 3 files:" then "old → new" per file, then the ones whose name stays.
    static func report(_ plan: RenamePlan, applied: Bool) -> String {
        let changes = plan.changes
        var lines = ["\(applied ? "Renamed" : "Would rename") \(changes.count) file\(changes.count == 1 ? "" : "s"):"]
        lines += changes.map { "\($0.source.lastPathComponent) → \($0.newName)" }
        let same = plan.entries.filter { !$0.isChange }
        if !same.isEmpty {
            lines.append("")
            lines.append("Unchanged: " + same.map(\.source.lastPathComponent).joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}
