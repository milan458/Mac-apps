import AppKit
import Foundation
import FitCore
import NaturalLanguage
import PDFKit

/// Word & Character Counter: words, characters with and without spaces, sentences, paragraphs,
/// and reading and speaking time for text, Markdown, Word, RTF, OpenDocument, web pages and PDFs.
/// Words and sentences come from NaturalLanguage's tokenizer, so any language counts properly
/// (Chinese and Japanese too). Read-only: the files are never changed. One report for all the
/// files added, shown in the results, and optionally saved as text or a CSV.
public struct WordCounterTool: FileTool {
    public struct Options: ToolOptions {
        /// "none" (just show it), "txt" (a report) or "csv" (a row for each file).
        public var saveAs: String = "none"
        /// Words a minute, for the reading and speaking times.
        public var readingSpeed: Int = TextStats.readingSpeed
        public var speakingSpeed: Int = TextStats.speakingSpeed

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var report = Options(); report.saveAs = "txt"
            var sheet = Options(); sheet.saveAs = "csv"
            var talk = Options(); talk.speakingSpeed = 120
            return [
                ToolPreset("Just show it", detail: "Nothing is saved", Options()),
                ToolPreset("Save a report", detail: "A .txt with every count", report),
                ToolPreset("Spreadsheet of many files", detail: "A CSV row for each file", sheet),
                ToolPreset("Speech timing", detail: "Speaking time at a slower 120 words a minute", talk),
            ]
        }
    }

    static let textExtensions: Set<String> = ["txt", "text", "csv", "tsv", "srt", "vtt", "json", "xml", "log", "tex"]
    static let styledExtensions: Set<String> = DocumentSupport.wordExtensions.union(DocumentSupport.htmlExtensions)
        .union(["doc", "rtf", "odt", "webarchive", "wordml"])
    static var readable: Set<String> {
        textExtensions.union(styledExtensions).union(DocumentSupport.markdownExtensions).union(["pdf"])
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "word-counter",
        name: "Word & Character Counter",
        summary: "Count the words, characters, sentences and paragraphs in documents and PDFs, with reading and speaking time.",
        categories: [.files],
        accepts: [.pdf, .other],
        mode: .combine,
        keywords: ["word count", "word counter", "character count", "character counter", "count words", "letters", "sentences",
                   "paragraphs", "reading time", "speaking time", "essay", "word count pdf", "docx"],
        pickerRank: 70
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let saveAs = o.saveAs.lowercased()
        guard ["none", "txt", "csv"].contains(saveAs) else {
            throw ToolFailure("“\(o.saveAs)” isn't a way to save the counts.", suggestion: "Use none, txt or csv.")
        }
        guard (50...1_000).contains(o.readingSpeed), (50...1_000).contains(o.speakingSpeed) else {
            throw ToolFailure("Reading and speaking speeds must be between 50 and 1,000 words a minute.")
        }
        var results: [(name: String, stats: TextStats)] = []
        var problems: [String] = []
        for (i, input) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let name = input.lastPathComponent
            let ext = input.pathExtension.lowercased()
            if !Self.readable.contains(ext) {
                problems.append("Skipped “\(name)”: not a document this tool reads.")
                continue
            }
            do {
                let text = try await Self.text(of: input)
                let stats = TextStats.count(text, words: Self.tokens(text, unit: .word), sentences: Self.tokens(text, unit: .sentence))
                if stats.words == 0 && ext == "pdf" {
                    problems.append("“\(name)” has no text layer (a scan). Run Make PDF Searchable on it first.")
                    continue
                }
                results.append((WebLinks.isTyped(input) ? "Pasted text" : name, stats))
            } catch let failure as ToolFailure {
                problems.append("Skipped “\(name)”: \(failure.message)")
            }
            job.progress(Double(i + 1) / Double(job.inputs.count) * 0.9)
        }
        guard !results.isEmpty else {
            if job.inputs.count == 1, let only = problems.first { throw ToolFailure(only) }
            throw ToolFailure("None of these files had text to count.", suggestion: problems.first)
        }

        var reports = results.map { $0.stats.report(name: $0.name, readingSpeed: o.readingSpeed, speakingSpeed: o.speakingSpeed) }
        let total = results.dropFirst().reduce(results[0].stats) { $0 + $1.stats }
        if results.count > 1 {
            reports.append(total.report(name: "All \(results.count) files", readingSpeed: o.readingSpeed, speakingSpeed: o.speakingSpeed))
        }
        let report = reports.joined(separator: "\n\n") + "\n"

        var files: [ProducedFile] = []
        if saveAs != "none" {
            let first = job.inputs[0]
            let name = results.count == 1 && !WebLinks.isTyped(first)
                ? OutputNaming.fileName(for: first, suffix: "-word-count", ext: saveAs)
                : "Word Count.\(saveAs)"
            let out = job.output(named: name)
            let content: String
            if saveAs == "csv" {
                var rows = [TextStats.csvHeader] + results.map { $0.stats.csvRow(name: $0.name, readingSpeed: o.readingSpeed, speakingSpeed: o.speakingSpeed) }
                if results.count > 1 { rows.append(total.csvRow(name: "Total", readingSpeed: o.readingSpeed, speakingSpeed: o.speakingSpeed)) }
                content = "\u{FEFF}" + CSV.format(rows)
            } else {
                content = report
            }
            do { try Data(content.utf8).write(to: out) } catch {
                throw ToolFailure("Couldn't save the counts.", suggestion: "Check there's free space on the disk.")
            }
            files.append(ProducedFile(url: out))
        }
        var notes = ["\(TextStats.number(total.words)) word\(total.words == 1 ? "" : "s") · \(TextStats.number(total.characters)) characters · "
            + "\(TextStats.duration(total.readingSeconds(wordsPerMinute: o.readingSpeed))) to read"]
        notes += problems
        return ToolProduct(files: files, notes: notes, text: report, detail: "Read only: the files weren't changed")
    }

    /// A document's text as a reader sees it.
    static func text(of url: URL) async throws -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            let doc = try PDFSupport.open(url)
            var pages: [String] = []
            for i in 0..<doc.pageCount { pages.append(doc.page(at: i)?.string ?? "") }
            return pages.joined(separator: "\n\n")
        }
        if DocumentSupport.markdownExtensions.contains(ext) { return TextStats.plainMarkdown(try DocumentSupport.string(from: url)) }
        if textExtensions.contains(ext) { return try DocumentSupport.string(from: url) }
        return try await styledText(url)
    }

    @MainActor
    static func styledText(_ url: URL) throws -> String {
        try DocumentSupport.read(url).string
    }

    /// Words or sentences, as NaturalLanguage splits them. Sentences need a letter or digit.
    static func tokens(_ text: String, unit: NLTokenUnit) -> Int {
        guard !text.isEmpty else { return 0 }
        let tokenizer = NLTokenizer(unit: unit)
        tokenizer.string = text
        var count = 0
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            if text[range].contains(where: { $0.isLetter || $0.isNumber }) { count += 1 }
            return true
        }
        return count
    }
}
