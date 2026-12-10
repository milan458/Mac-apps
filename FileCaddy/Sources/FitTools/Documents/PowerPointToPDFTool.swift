import Foundation
import FitCore

/// PowerPoint to PDF: Keynote opens each PowerPoint file and exports it as a PDF, the same Apple
/// Events engine as Convert Pages, Numbers & Keynote (`AppExport`). Keynote is free from the App
/// Store; macOS asks once for permission to control it. Slides, slides with speaker notes, or
/// handouts, as Keynote's own Export to PDF offers.
public struct PowerPointToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "slides" (one per page), "notes" (each slide with its speaker notes) or "handouts".
        public var layout: String = "slides"
        /// Include slides marked as skipped.
        public var includeSkipped: Bool = false
        /// "best", "better" or "good" (smaller file, softer pictures).
        public var imageQuality: String = "best"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var notes = Options(); notes.layout = "notes"
            var handouts = Options(); handouts.layout = "handouts"
            var small = Options(); small.imageQuality = "good"
            return [
                ToolPreset("Slides", detail: "One slide per page, to send or present", Options()),
                ToolPreset("Slides with notes", detail: "Speaker notes under each slide", notes),
                ToolPreset("Handouts to print", detail: "Several slides per page", handouts),
                ToolPreset("Smaller file", detail: "Pictures saved at lower quality, for email", small),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "powerpoint-to-pdf",
        name: "PowerPoint to PDF",
        summary: "Turn PowerPoint slides into a PDF to send or print, with notes or handouts if you like. Uses Keynote.",
        categories: [.pdf, .files],
        accepts: [.other],
        keywords: ["powerpoint", "ppt", "pptx", "ppt to pdf", "pptx to pdf", "powerpoint to pdf", "slides", "presentation",
                   "deck", "keynote", "handouts", "speaker notes"],
        pickerRank: 22,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        guard IWorkExport.app(forOfficeExtension: input.pathExtension) == .keynote else {
            throw ToolSkip("PowerPoint to PDF takes .pptx and .ppt files, not “\(name)”.")
        }
        let style: String
        switch o.layout.lowercased() {
        case "slides": style = "IndividualSlides"
        case "notes": style = "SlideWithNotes"
        case "handouts": style = "Handouts"
        default: throw ToolFailure("“\(o.layout)” isn't a layout.", suggestion: "Use slides, notes or handouts.")
        }
        let quality: String
        switch o.imageQuality.lowercased() {
        case "best": quality = "Best"
        case "better": quality = "Better"
        case "good": quality = "Good"
        default: throw ToolFailure("“\(o.imageQuality)” isn't a picture quality.", suggestion: "Use best, better or good.")
        }
        guard AppExport.isInstalled(.keynote) else {
            throw ToolFailure("PowerPoint to PDF uses Keynote to read “\(name)”, and Keynote isn't installed on this Mac.",
                              suggestion: "Get Keynote free from the App Store, then try again.")
        }
        let properties = "{export style:\(style), skipped slides:\(o.includeSkipped ? "true" : "false"), PDF image quality:\(quality)}"
        let out = job.output(for: input, suffix: "", ext: "pdf")
        var notes = try await AppExport.export(job, input: input, app: .keynote, exportFormat: "PDF", properties: properties, to: out,
                                               optionsNote: "This version of Keynote didn't take the layout options, so the PDF has one slide per page.")
        notes.insert("Exported by Keynote. Fonts Keynote doesn't have are swapped for similar ones.", at: 0)
        return ToolProduct(file: out, notes: notes, detail: "Keynote · Apple Events")
    }
}
