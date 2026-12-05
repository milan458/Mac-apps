import AppKit
import Foundation
import FitCore

/// Asking Pages, Numbers or Keynote to open a file and export it, through Apple Events
/// (`osascript`, so nothing waits on the main thread): the engine of Convert Pages, Numbers &
/// Keynote (`IWorkExport` in FitCore), shared by PowerPoint to PDF and Excel to PDF, which open
/// Office files in Keynote and Numbers. macOS asks once for permission to control each app.
enum AppExport {
    static func isInstalled(_ app: IWorkExport.App) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) != nil
    }

    /// Exports `input` with `app` to `out` as `exportFormat` ("PDF"). `properties` are export
    /// options; if the app doesn't know them, it's asked again without them and a note says so.
    /// Returns notes for the result.
    static func export<O: Sendable>(_ job: ToolJob<O>, input: URL, app: IWorkExport.App, exportFormat: String, properties: String?,
                          to out: URL, optionsNote: String) async throws -> [String] {
        let name = input.lastPathComponent
        job.status("Asking \(app.name) to export…")
        job.progress(0.1)
        var notes: [String] = []
        var result = try await run(job, app: app, exportFormat: exportFormat, properties: properties, input: input, out: out)
        if !result.succeeded, !result.signalled, properties != nil, IWorkExport.isScriptError(result.messages) {
            try? FileManager.default.removeItem(at: out)
            result = try await run(job, app: app, exportFormat: exportFormat, properties: nil, input: input, out: out)
            notes.append(optionsNote)
        }
        guard result.succeeded else {
            if result.signalled {
                throw ToolFailure("\(app.name) took too long to export “\(name)”.",
                                  suggestion: "Open the file in \(app.name) to check it isn't waiting for you, then try again.")
            }
            throw IWorkExport.failure(from: result.messages, app: app, file: name)
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: out.path, isDirectory: &isFolder), !isFolder.boolValue,
              ByteSize.of(out) > 0 else {
            throw ToolFailure("\(app.name) didn't save the exported file.",
                              suggestion: "Open “\(name)” in \(app.name) and choose File › Export To to check it can be exported.")
        }
        job.progress(0.95)
        return notes
    }

    private static func run<O: Sendable>(_ job: ToolJob<O>, app: IWorkExport.App, exportFormat: String, properties: String?,
                               input: URL, out: URL) async throws -> ExternalProcess.Result {
        let script = job.scratchFile(ext: "applescript")
        try DocumentSupport.write(IWorkExport.script(app: app, exportFormat: exportFormat, timeout: 600, properties: properties), to: script)
        defer { try? FileManager.default.removeItem(at: script) }
        return try await ExternalProcess.run(URL(fileURLWithPath: "/usr/bin/osascript"), [script.path, input.path, out.path], timeout: 660)
    }
}
