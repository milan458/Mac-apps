import FitCore
import Foundation

/// Clean Up Text: fixes capitals, extra spaces, blank lines and lines broken in the middle of a
/// sentence; sorts lines, removes repeated ones and straightens or curls quotes. Plain text,
/// Markdown and CSV (as text) in, a cleaned copy out. All the work is `TextCleanup` in FitCore.
public struct CleanUpTextTool: FileTool {
    public struct Options: ToolOptions {
        /// "keep", "upper", "lower", "title", "sentence", "camel", "snake" or "kebab".
        public var textCase: String = "keep"
        /// Join lines broken in the middle of a sentence (text copied out of a PDF or an email).
        public var joinLines: Bool = false
        /// Runs of spaces become one, spaces at line ends go.
        public var spaces: Bool = true
        /// "keep", "collapse" (at most one in a row) or "remove".
        public var blankLines: String = "collapse"
        /// "none", "az" or "za".
        public var sort: String = "none"
        public var removeDuplicates: Bool = false
        /// "keep", "straight" or "smart".
        public var quotes: String = "keep"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var join = Options(); join.joinLines = true
            var title = Options(); title.textCase = "title"
            var sentence = Options(); sentence.textCase = "sentence"
            var sorted = Options(); sorted.sort = "az"; sorted.removeDuplicates = true; sorted.blankLines = "remove"
            var straight = Options(); straight.quotes = "straight"
            return [
                ToolPreset("Tidy spaces", detail: "Extra spaces and blank lines out", Options()),
                ToolPreset("Join broken lines", detail: "Text copied from a PDF or email", join),
                ToolPreset("Title Case", detail: "Capitals for headings", title),
                ToolPreset("Sentence case", detail: "Fix text typed in capitals", sentence),
                ToolPreset("Sort, no duplicates", detail: "Lines A to Z, each once", sorted),
                ToolPreset("Straight quotes", detail: "For code and spreadsheets", straight),
            ]
        }
    }

    public static let extensions: Set<String> = ["txt", "text", "md", "markdown", "csv", "tsv", "log"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "clean-up-text",
        name: "Clean Up Text",
        summary: "Fix capitals, extra spaces, blank lines and broken lines; sort lines and remove repeats.",
        categories: [.files],
        accepts: [.other],
        keywords: ["case converter", "uppercase", "lowercase", "title case", "sentence case", "camel case", "snake case",
                   "kebab case", "capitalize", "capitalise", "remove extra spaces", "remove line breaks", "join lines",
                   "sort lines", "remove duplicate lines", "smart quotes", "straight quotes", "text cleaner", "tidy text"],
        pickerRank: 68
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard Self.extensions.contains(input.pathExtension.lowercased()) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a text file. Clean Up Text works on .txt, .md and .csv files.")
        }
        var settings = TextCleanup.Settings()
        guard let textCase = TextCleanup.Case(rawValue: o.textCase.lowercased()) else {
            throw ToolFailure("“\(o.textCase)” isn't a kind of capitals.",
                              suggestion: "Use keep, upper, lower, title, sentence, camel, snake or kebab.")
        }
        guard let blank = TextCleanup.BlankLines(rawValue: o.blankLines.lowercased()) else {
            throw ToolFailure("“\(o.blankLines)” isn't a choice for blank lines.", suggestion: "Use keep, collapse or remove.")
        }
        guard let sort = TextCleanup.Sort(rawValue: o.sort.lowercased()) else {
            throw ToolFailure("“\(o.sort)” isn't an order.", suggestion: "Use none, az or za.")
        }
        guard let quotes = TextCleanup.Quotes(rawValue: o.quotes.lowercased()) else {
            throw ToolFailure("“\(o.quotes)” isn't a kind of quotes.", suggestion: "Use keep, straight or smart.")
        }
        settings.textCase = textCase
        settings.joinLines = o.joinLines
        settings.spaces = o.spaces
        settings.blankLines = blank
        settings.sort = sort
        settings.removeDuplicates = o.removeDuplicates
        settings.quotes = quotes

        let text = try DocumentSupport.string(from: input)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolSkip("“\(input.lastPathComponent)” has no text in it.")
        }
        job.progress(0.3)
        let (cleaned, report) = TextCleanup.clean(text, settings)
        try Task.checkCancellation()
        guard report.changed else {
            throw ToolSkip("Already clean: nothing in “\(input.lastPathComponent)” needed changing with these settings.")
        }
        let output = job.output(for: input, suffix: "-cleaned")
        do {
            try Data(cleaned.utf8).write(to: output)
        } catch {
            throw ToolFailure("Couldn't save the cleaned text.", suggestion: "Check the disk has free space.")
        }
        job.progress(1)

        var notes: [String] = []
        if report.joinedLines > 0 { notes.append("Joined \(report.joinedLines) broken line\(report.joinedLines == 1 ? "" : "s").") }
        if report.duplicatesRemoved > 0 {
            notes.append("Removed \(report.duplicatesRemoved) repeated line\(report.duplicatesRemoved == 1 ? "" : "s").")
        }
        notes.append("\(report.linesBefore) line\(report.linesBefore == 1 ? "" : "s") → \(report.linesAfter).")
        if settings.textCase != .keep, input.pathExtension.lowercased() == "csv" || input.pathExtension.lowercased() == "tsv" {
            notes.append("The capitals of the header row changed too.")
        }
        return ToolProduct(file: output, notes: notes, detail: Self.describe(settings))
    }

    static func describe(_ s: TextCleanup.Settings) -> String {
        var parts: [String] = []
        switch s.textCase {
        case .keep: break
        case .upper: parts.append("UPPERCASE")
        case .lower: parts.append("lowercase")
        case .title: parts.append("Title Case")
        case .sentence: parts.append("Sentence case")
        case .camel: parts.append("camelCase")
        case .snake: parts.append("snake_case")
        case .kebab: parts.append("kebab-case")
        }
        if s.joinLines { parts.append("Lines joined") }
        if s.spaces { parts.append("Spaces tidied") }
        if s.sort != .none { parts.append(s.sort == .az ? "Sorted A–Z" : "Sorted Z–A") }
        if s.removeDuplicates { parts.append("No repeats") }
        if s.quotes != .keep { parts.append(s.quotes == .straight ? "Straight quotes" : "Smart quotes") }
        return parts.isEmpty ? "Cleaned" : parts.joined(separator: " · ")
    }
}
