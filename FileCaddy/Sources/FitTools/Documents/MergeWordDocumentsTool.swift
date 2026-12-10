import Foundation
import FitCore

/// Merge Word Documents: combines .docx files into one, in the order given. Our own merge on the
/// package readers (`WordMerge` in FitCore): each document's text, pictures, links, lists,
/// footnotes, headers and footers come along; the first document's styles win where names clash.
public struct MergeWordDocumentsTool: FileTool {
    public struct Options: ToolOptions {
        /// "section" (new page, each keeps its own layout), "page" (new page, first layout) or "none".
        public var breakType: String = "section"
        public var outputName: String = "Merged"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var page = Options(); page.breakType = "page"
            var flow = Options(); flow.breakType = "none"
            return [
                ToolPreset("Each on a new page", detail: "Keeps each document's page setup", Options()),
                ToolPreset("Same layout throughout", detail: "Page breaks, first document's margins", page),
                ToolPreset("Run on", detail: "No breaks between documents", flow),
            ]
        }
    }

    public static let extensions: Set<String> = ["docx", "dotx"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "merge-word-documents", name: "Merge Word Documents",
                       summary: "Combine several Word documents into one, in order, keeping their pictures and formatting.",
                       categories: [.files], accepts: [.other], mode: .combine,
                       keywords: ["merge word documents", "combine word documents", "docx", "word", "join", "append", "combine",
                                  "merge docx", "one document"],
                       pickerRank: 70)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard let breakType = WordMerge.Break(rawValue: o.breakType.lowercased()) else {
            throw ToolFailure("“\(o.breakType)” isn't a way to join documents.", suggestion: "Use section, page or none.")
        }
        if let bad = job.inputs.first(where: { !Self.extensions.contains($0.pathExtension.lowercased()) }) {
            let ext = bad.pathExtension.lowercased()
            let hint = ext == "doc" || ext == "odt" || ext == "rtf" || ext == "pages"
                ? "Turn it into a .docx with Convert Documents (or Convert iWork for Pages) first."
                : "Remove it: only Word documents (.docx) can be merged."
            throw ToolFailure("Merge Word Documents takes .docx files, and “\(bad.lastPathComponent)” isn't one.", suggestion: hint)
        }
        guard job.inputs.count >= 2 else { throw ToolSkip("Add at least two Word documents to merge.") }

        var inputs: [(name: String, data: Data)] = []
        for (i, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            do {
                inputs.append((url.lastPathComponent, try Data(contentsOf: url)))
            } catch {
                throw ToolFailure.unreadable(url)
            }
            job.progress(0.4 * Double(i + 1) / Double(job.inputs.count))
        }
        job.status("Merging \(inputs.count) documents…")
        let result: WordMerge.Result
        do {
            result = try WordMerge.merge(inputs, breakType: breakType)
        } catch let e as WordMerge.Failure {
            throw e.failure
        }
        job.progress(0.9)

        let base = OutputNaming.sanitize(o.outputName.trimmingCharacters(in: .whitespaces).isEmpty ? "Merged" : o.outputName)
        let out = job.output(named: "merged.docx")
        do { try result.data.write(to: out) } catch {
            throw ToolFailure("Couldn't write the merged document.", suggestion: "Check your disk has free space.")
        }
        // Read it back before calling it done.
        guard let check = try? PackageZipReader(url: out), check.contains("[Content_Types].xml") else {
            throw ToolFailure("The merged document didn't open again, so it wasn't saved.",
                              suggestion: "Try the “Same layout throughout” preset; if it still fails, open each file in Word and save it again.")
        }
        var notes = ["Merged \(inputs.count) documents in the order given: \(DocumentSupport.plural(result.paragraphs, "paragraph")), \(DocumentSupport.plural(result.pictures, "picture"))."]
        notes += result.notes
        return ToolProduct(files: [ProducedFile(url: out, preferredName: "\(base).docx")], notes: notes, detail: "Word XML")
    }
}
