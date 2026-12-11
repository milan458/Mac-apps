import AppKit
import Foundation
import FitCore

/// Translate Documents: translates Word, RTF, OpenDocument, HTML, text, Markdown and PDF files on
/// this Mac with Apple's Translation framework (macOS 15 or later, the same engine and language
/// handling as Translate Subtitles). Paragraph by paragraph: Word, RTF and HTML keep each
/// paragraph's style, Markdown and text keep their structure, and a PDF's text comes out as a
/// Word file or plain text.
public struct TranslateDocumentsTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (work it out from the text) or a language ("en", "French").
        public var source: String = "auto"
        /// "system" (this Mac's language) or a language.
        public var target: String = "system"
        /// What a PDF becomes: "docx" or "txt".
        public var pdfOutput: String = "docx"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func to(_ id: String) -> Options { var o = Options(); o.target = id; return o }
            return [
                ToolPreset("This Mac's language", detail: "", Options()),
                ToolPreset("English", detail: "", to("en")),
                ToolPreset("Spanish", detail: "", to("es")),
                ToolPreset("French", detail: "", to("fr")),
                ToolPreset("German", detail: "", to("de")),
            ]
        }
    }

    static let styledExtensions: Set<String> = ["docx", "docm", "dotx", "rtf", "odt", "html", "htm"]
    static let inputExtensions: Set<String> = styledExtensions.union(DocumentSupport.markdownExtensions).union(["txt", "text", "pdf"])

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "translate-documents",
        name: "Translate Documents",
        summary: "Translate Word files, PDFs and text into your language on your Mac, keeping the formatting where it can.",
        categories: [.files],
        accepts: [.other, .pdf],
        keywords: ["translate pdf", "translate", "translation", "translate word", "translate document", "docx", "language",
                   "foreign", "rtf", "markdown"],
        pickerRank: 70,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.inputExtensions.contains(ext) else {
            throw ToolSkip("Translate Documents takes Word, RTF, HTML, text, Markdown and PDF files, not “\(input.lastPathComponent)”.")
        }
        let pdfOutput = o.pdfOutput.lowercased()
        guard ["docx", "txt"].contains(pdfOutput) else {
            throw ToolFailure("“\(o.pdfOutput)” isn't a format for translated PDFs.", suggestion: "Use docx or txt.")
        }
        let target = try TranslateSubtitlesTool.targetLanguage(o.target)

        // What to translate.
        var notes: [String] = []
        let document: Source
        if ext == "pdf" {
            let lines = try ConvertToMarkdownTool.pdfLines(input)
            guard !lines.isEmpty else {
                throw ToolFailure("“\(input.lastPathComponent)” has no text to translate, only pictures of pages.",
                                  suggestion: "Run Make PDF Searchable on it first, then translate the searchable copy.")
            }
            document = .pdf(PDFTextLayout.blocks(lines))
        } else if DocumentSupport.markdownExtensions.contains(ext) {
            document = .plan(DocumentTranslation.markdown(try DocumentSupport.string(from: input)))
        } else if ext == "txt" || ext == "text" {
            document = .plan(DocumentTranslation.plainText(try DocumentSupport.string(from: input)))
        } else {
            document = .styled(try await Self.readStyled(input))
        }
        let texts = document.texts
        guard !texts.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” has no words to translate.") }
        job.progress(0.05)

        let source: String
        if o.source.trimmingCharacters(in: .whitespaces).isEmpty || o.source.trimmingCharacters(in: .whitespaces).lowercased() == "auto" {
            guard let detected = TranslateSubtitlesTool.detectLanguage(texts) else {
                throw ToolFailure("Couldn't tell what language “\(input.lastPathComponent)” is in.", suggestion: "Choose it under From.")
            }
            source = detected
        } else {
            guard let id = SubtitleTranslation.languageID(o.source) else {
                throw ToolFailure("“\(o.source)” isn't a language FileCaddy knows.", suggestion: "Use a name like French or a code like fr.")
            }
            source = id
        }
        if SubtitleTranslation.sameLanguage(source, target) {
            throw ToolSkip("“\(input.lastPathComponent)” is already in \(TranslationMessages.name(target)).")
        }

        let translator = try Self.translator()
        job.status("Translating \(TranslationMessages.name(source)) to \(TranslationMessages.name(target))…")
        var translated: [String] = []
        translated.reserveCapacity(texts.count)
        for batch in DocumentTranslation.batches(texts) {
            try Task.checkCancellation()
            let pieces = Array(texts[batch])
            let result: [String]
            do {
                result = try await translator.translate(pieces, from: source, to: target)
            } catch {
                throw TranslationMessages.failure(error, source: source, target: target)
            }
            translated += result.count == pieces.count ? result : pieces
            job.progress(0.05 + 0.85 * Double(batch.upperBound) / Double(texts.count))
        }

        // Write it back in the same shape.
        let output: URL
        switch document {
        case .plan(let plan):
            output = job.output(named: SubtitleTranslation.outputName(for: input.lastPathComponent, target: target))
            try DocumentSupport.write(DocumentTranslation.apply(translated, to: plan), to: output)
        case .pdf(let blocks):
            let out = DocumentTranslation.applying(translated, to: blocks)
            let base = input.deletingPathExtension().lastPathComponent
            output = job.output(named: SubtitleTranslation.outputName(for: "\(base).\(pdfOutput)", target: target))
            if pdfOutput == "txt" {
                try DocumentSupport.write(Self.plainText(out), to: output)
            } else {
                let markdown = MarkdownWriter.markdown(out)
                let body = MarkdownHTML(imageSource: { _ in "" }).html(markdown)
                let html = MarkdownHTML.document(body: body, title: base, style: "office")
                try await MarkdownToPDFTool.writeWord(html: html, title: base, to: output)
            }
            notes.append("The PDF's text is translated into a \(pdfOutput == "txt" ? "text" : "Word") file; its page layout and pictures aren't kept.")
        case .styled(let styled):
            output = job.output(named: SubtitleTranslation.outputName(for: input.lastPathComponent, target: target))
            let mixed = try await Self.writeStyled(styled, translations: translated, input: input, to: output)
            if mixed > 0 {
                notes.append("In \(DocumentSupport.plural(mixed, "paragraph")) with bold or italic words, the whole translated paragraph takes the paragraph's main style.")
            }
            if DocumentSupport.wordExtensions.contains(ext), DocumentSupport.wordPictureCount(input) > 0, DocumentSupport.wordPictureCount(output) == 0 {
                notes.append("Pictures in the Word file couldn't be carried over; headers, footers and text boxes aren't translated.")
            }
        }
        job.progress(1)
        notes.insert("\(TranslationMessages.name(source)) → \(TranslationMessages.name(target)) · \(DocumentSupport.plural(texts.count, "passage")).", at: 0)
        return ToolProduct(file: output, notes: notes, detail: "Apple Translation · on this Mac")
    }

    /// Apple's translator: the app's (through its window) or, on macOS 26, a direct one. The same
    /// checks as Translate Subtitles, with this tool's name in the messages.
    static func translator() throws -> any SubtitleTranslating {
        if let installed = TranslationHosting.translator { return installed }
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return DirectTranslator() }
        #endif
        if #available(macOS 15, *) {
            throw ToolFailure("On this version of macOS, Translate Documents needs FileCaddy's window open.",
                              suggestion: "Open FileCaddy and run it there. On macOS 26 or later the command line and AI apps can translate too.")
        }
        throw ToolFailure("Translating documents needs macOS 15 Sequoia or later, where Apple's translation is built in.",
                          suggestion: "Update macOS in System Settings › General › Software Update.")
    }

    // MARK: Documents

    enum Source {
        case plan(DocumentTranslation.Plan)
        case pdf([MarkdownBlock])
        case styled(Styled)

        var texts: [String] {
            switch self {
            case .plan(let p): return p.texts
            case .pdf(let blocks): return DocumentTranslation.texts(of: blocks).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            case .styled(let s): return s.texts
            }
        }
    }

    /// A styled document and the paragraphs in it worth translating.
    struct Styled: @unchecked Sendable {
        let text: NSAttributedString
        /// The part of each paragraph to replace (after any list marker), in document order.
        let ranges: [NSRange]
        /// Which entry of `texts` each range is.
        let textIndex: [Int]
        let texts: [String]
    }

    @MainActor
    static func readStyled(_ url: URL) throws -> Styled {
        let text = try DocumentSupport.read(url)
        let ns = text.string as NSString
        var ranges: [NSRange] = []
        var index: [Int] = []
        var texts: [String] = []
        var lookup: [String: Int] = [:]
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            guard range.length > 0 else { return }
            var r = range
            // AppKit writes a list item's marker into its text ("\t•\t"): keep it out of the translation.
            if let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle, !style.textLists.isEmpty {
                let piece = ns.substring(with: range)
                if let m = piece.range(of: "^\\t?[^\\t\\n]{0,10}\\t", options: .regularExpression) {
                    let skip = (String(piece[m]) as NSString).length
                    r = NSRange(location: range.location + skip, length: range.length - skip)
                }
            }
            let words = ns.substring(with: r).replacingOccurrences(of: "\u{FFFC}", with: "")
                .replacingOccurrences(of: "\u{2028}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard DocumentTranslation.hasWords(words) else { return }
            let i: Int
            if let known = lookup[words] {
                i = known
            } else {
                i = texts.count
                texts.append(words)
                lookup[words] = i
            }
            ranges.append(r)
            index.append(i)
        }
        return Styled(text: text, ranges: ranges, textIndex: index, texts: texts)
    }

    /// Writes the translated document in its own format. Returns how many paragraphs mixed styles.
    @MainActor
    static func writeStyled(_ styled: Styled, translations: [String], input: URL, to output: URL) throws -> Int {
        let original = styled.text
        let out = NSMutableAttributedString(attributedString: original)
        var mixed = 0
        for k in styled.ranges.indices.reversed() {
            let r = styled.ranges[k]
            let i = styled.textIndex[k]
            var t = i < translations.count ? translations[i] : styled.texts[i]
            if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t = styled.texts[i] }
            t = t.replacingOccurrences(of: "\n", with: " ")
            let piece = original.attributedSubstring(from: r)
            let whole = NSRange(location: 0, length: piece.length)
            // Pictures in the paragraph stay, at its start.
            let replacement = NSMutableAttributedString()
            piece.enumerateAttribute(.attachment, in: whole) { value, range, _ in
                if value != nil { replacement.append(piece.attributedSubstring(from: range)) }
            }
            // The paragraph's main style: the attributes covering the most text.
            var best: [NSAttributedString.Key: Any] = original.attributes(at: r.location, effectiveRange: nil)
            var bestLength = -1
            var styles = 0
            piece.enumerateAttributes(in: whole) { attributes, range, _ in
                guard attributes[.attachment] == nil else { return }
                let visible = (piece.string as NSString).substring(with: range).trimmingCharacters(in: .whitespaces)
                guard !visible.isEmpty else { return }
                styles += 1
                if range.length > bestLength {
                    best = attributes
                    bestLength = range.length
                }
            }
            if styles > 1 { mixed += 1 }
            best.removeValue(forKey: .attachment)
            if let paragraph = original.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) { best[.paragraphStyle] = paragraph }
            replacement.append(NSAttributedString(string: t, attributes: best))
            out.replaceCharacters(in: r, with: replacement)
        }
        let ext = input.pathExtension.lowercased()
        let type: NSAttributedString.DocumentType
        switch ext {
        case "rtf": type = .rtf
        case "odt": type = .openDocument
        case "html", "htm": type = .html
        default: type = .officeOpenXML
        }
        let data = try DocumentSupport.data(out, type: type, title: input.deletingPathExtension().lastPathComponent)
        try DocumentSupport.write(data, to: output)
        return mixed
    }

    /// Translated PDF blocks as plain text: a blank line between paragraphs, bullets for lists.
    static func plainText(_ blocks: [MarkdownBlock]) -> String {
        var parts: [String] = []
        for b in blocks {
            switch b {
            case .heading(_, let r), .paragraph(let r), .quote(let r): parts.append(r.map(\.text).joined())
            case .listItem(let ordered, let depth, let number, let r):
                let indent = String(repeating: "  ", count: depth)
                parts.append(indent + (ordered ? "\(number ?? 1). " : "• ") + r.map(\.text).joined())
            case .table(let rows): parts.append(rows.map { $0.map { $0.map(\.text).joined() }.joined(separator: "\t") }.joined(separator: "\n"))
            case .code(let s, _): parts.append(s)
            case .image, .rule: break
            }
        }
        return parts.joined(separator: "\n\n") + "\n"
    }
}
