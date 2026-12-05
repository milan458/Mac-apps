import FitCore
import Foundation

/// Regex Tester: checks a regular expression against sample text (typed in the app, or any text
/// file) and saves a report of every match, its groups and where they are, plus the text with the
/// matches replaced when asked. `NSRegularExpression` (ICU), the same flavour Batch Rename uses;
/// the logic is `RegexTester` in FitCore.
public struct RegexTesterTool: FileTool {
    public struct Options: ToolOptions {
        public var pattern: String = ""
        public var ignoreCase: Bool = false
        /// ^ and $ match at each line's start and end (most useful for text files).
        public var anchorsMatchLines: Bool = true
        /// . matches line breaks too.
        public var dotMatchesLineBreaks: Bool = false
        /// Spaces in the pattern are ignored and # starts a comment.
        public var allowComments: Bool = false
        /// Also save the text with every match replaced.
        public var replace: Bool = false
        /// What replaces each match: $1, $2 … for groups, \$ for a dollar sign. Empty deletes them.
        public var replacement: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func find(_ pattern: String, ignoreCase: Bool = false) -> Options {
                var o = Options(); o.pattern = pattern; o.ignoreCase = ignoreCase; return o
            }
            var replace = Options(); replace.replace = true
            return [
                ToolPreset("Test a pattern", detail: "Every match, its groups and where it is", Options()),
                ToolPreset("Find and replace", detail: "Also saves the text with the matches replaced", replace),
                ToolPreset("Find email addresses", detail: "name@example.com",
                           find(#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, ignoreCase: true)),
                ToolPreset("Find links", detail: "http:// and https:// addresses", find(#"https?://[^\s<>"')\]]+"#)),
                ToolPreset("Find numbers", detail: "Whole numbers and decimals", find(#"-?\d+(?:[.,]\d+)?"#)),
                ToolPreset("Find dates", detail: "2026-12-05, 5/12/2026", find(#"\b(?:\d{4}-\d{1,2}-\d{1,2}|\d{1,2}[/.]\d{1,2}[/.]\d{2,4})\b"#)),
            ]
        }

        var flags: RegexTester.Flags {
            RegexTester.Flags(ignoreCase: ignoreCase, anchorsMatchLines: anchorsMatchLines,
                              dotMatchesLineBreaks: dotMatchesLineBreaks, allowComments: allowComments)
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "regex-tester",
        name: "Regex Tester",
        summary: "Check a regular expression against sample text: every match, its groups and where they are, with find and replace.",
        categories: [.files],
        accepts: [.other],
        keywords: ["regex", "regular expression", "regexp", "pattern", "match", "test", "tester", "groups", "capture",
                   "find and replace", "grep", "validate"],
        pickerRank: 79
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let regex: NSRegularExpression
        do {
            regex = try RegexTester.compile(o.pattern, flags: o.flags)
        } catch let e as RegexTester.PatternError {
            if o.pattern.isEmpty {
                throw ToolFailure("Type a pattern to test.", suggestion: "Enter it under Pattern, like \\d+ for numbers or \\w+@\\w+ for emails.")
            }
            throw ToolFailure("The pattern isn't valid: \(e.description)",
                              suggestion: e.position == nil ? "Check its brackets and backslashes." : "Fix that character, or put a \\ before it to match it literally.")
        }
        _ = regex
        let text = try TextInput.read(input, toolName: descriptor.name)
        job.progress(0.2)
        try Task.checkCancellation()

        let outcome: RegexTester.Outcome
        do {
            outcome = try RegexTester.run(o.pattern, flags: o.flags, on: text, replacement: o.replace ? o.replacement : nil)
        } catch let e as RegexTester.PatternError {
            throw ToolFailure("The pattern isn't valid: \(e.description)")
        }
        job.progress(0.8)

        let report = RegexTester.report(pattern: o.pattern, flags: o.flags, outcome: outcome, source: TextInput.describe(input),
                                        replacement: o.replace ? o.replacement : nil)
        var files: [ProducedFile] = []
        let reportURL = job.output(for: input, suffix: "-matches", ext: "txt")
        try TextInput.write(report, to: reportURL)
        files.append(ProducedFile(url: reportURL))

        var notes: [String] = []
        switch outcome.total {
        case 0: notes.append("No matches.")
        case 1: notes.append("1 match" + (outcome.groupCount > 0 ? ", \(outcome.groupCount) group\(outcome.groupCount == 1 ? "" : "s")." : "."))
        default:
            let lines = Set(outcome.matches.map(\.place.line)).count
            notes.append("\(outcome.total) matches" + (outcome.total == outcome.matches.count ? " on \(lines) line\(lines == 1 ? "" : "s")" : "") + ".")
        }
        if outcome.total > outcome.matches.count {
            notes.append("The report lists the first \(outcome.matches.count).")
        }
        if o.replace, let replaced = outcome.replaced {
            if replaced == text {
                notes.append("Nothing was replaced, so no new text was saved.")
            } else {
                let ext = input.pathExtension.isEmpty || WebLinks.isLinkFile(input) ? "txt" : input.pathExtension
                let replacedURL = job.output(for: input, suffix: "-replaced", ext: ext)
                try TextInput.write(replaced, to: replacedURL)
                files.append(ProducedFile(url: replacedURL))
                notes.append("Saved the text with the matches replaced.")
            }
        }
        if outcome.total > 0, outcome.matches.allSatisfy({ $0.text.isEmpty }) {
            notes.append("Every match is empty: the pattern can match nothing at all (like a* or \\b), so it matches between characters.")
        }
        job.progress(1)
        return ToolProduct(files: files, notes: notes, text: report, detail: "ICU regular expressions · \(o.flags.summary == "none" ? "no options" : o.flags.summary)")
    }
}
