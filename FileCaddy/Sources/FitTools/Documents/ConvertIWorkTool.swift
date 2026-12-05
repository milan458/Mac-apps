import AppKit
import Foundation
import FitCore

/// Convert Pages, Numbers & Keynote: asks Pages, Numbers or Keynote itself to export each file
/// (Apple Events, through `osascript` so nothing waits on the main thread). Only those apps can
/// read their files faithfully, so they must be installed, and macOS asks once for permission to
/// control each one (System Settings › Privacy & Security › Automation).
public struct ConvertIWorkTool: FileTool {
    public struct Options: ToolOptions {
        /// "office" (Word, Excel or PowerPoint, to match the app) or "pdf".
        public var format: String = "office"

        public init() {}

        public static var presets: [ToolPreset<ConvertIWorkTool.Options>] {
            var pdf = Options(); pdf.format = "pdf"
            return [
                ToolPreset("Word, Excel & PowerPoint", detail: "Pages → .docx, Numbers → .xlsx, Keynote → .pptx", Options()),
                ToolPreset("PDF", pdf),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "convert-iwork",
        name: "Convert Pages, Numbers & Keynote",
        summary: "Export Pages, Numbers and Keynote files to Word, Excel, PowerPoint or PDF in one go.",
        categories: [.files],
        accepts: [.other],
        keywords: ["pages", "numbers", "keynote", "iwork", "pages to word", "pages to docx", "numbers to excel", "xlsx",
                   "keynote to powerpoint", "pptx", "docx", "pdf", "windows"],
        pickerRank: 20,
        // One at a time: the apps export one document after another anyway.
        maxParallel: 1
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let name = input.lastPathComponent
        guard let app = IWorkExport.App(fileExtension: input.pathExtension) else {
            throw ToolSkip("Convert Pages, Numbers & Keynote takes .pages, .numbers and .key files, not “\(name)”.")
        }
        guard let target = IWorkExport.target(for: app, format: job.options.format) else {
            throw ToolFailure("“\(job.options.format)” isn't a format this tool can save.", suggestion: "Use office or pdf.")
        }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) != nil else {
            throw ToolFailure("\(app.name) isn't installed on this Mac, and only \(app.name) can read “\(name)”.",
                              suggestion: "Get \(app.name) free from the App Store, then try again.")
        }
        job.status("Asking \(app.name) to export…")
        job.progress(0.1)

        let script = job.scratchFile(ext: "applescript")
        try DocumentSupport.write(IWorkExport.script(app: app, exportFormat: target.format, timeout: 600), to: script)
        let out = job.output(for: input, suffix: "", ext: target.ext)
        let result = try await ExternalProcess.run(URL(fileURLWithPath: "/usr/bin/osascript"), [script.path, input.path, out.path],
                                                   timeout: 660)
        try? FileManager.default.removeItem(at: script)
        guard result.succeeded else {
            if result.signalled {
                throw ToolFailure("\(app.name) took too long to export “\(name)”.",
                                  suggestion: "Open the file in \(app.name) to check it isn't waiting for you, then try again.")
            }
            throw IWorkExport.failure(from: result.messages, app: app, file: name)
        }
        // A document exports to a folder only in rare cases (Numbers sheets to CSV); we ask for one file.
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: out.path, isDirectory: &isFolder), !isFolder.boolValue,
              ByteSize.of(out) > 0 else {
            throw ToolFailure("\(app.name) didn't save the exported file.",
                              suggestion: "Open “\(name)” in \(app.name) and choose File › Export To to check it can be exported.")
        }
        job.progress(0.95)
        let what = target.ext == "pdf" ? "PDF" : app.office.name
        return ToolProduct(file: out, notes: ["Exported by \(app.name) as \(what)."], detail: "\(app.name) · Apple Events")
    }
}
