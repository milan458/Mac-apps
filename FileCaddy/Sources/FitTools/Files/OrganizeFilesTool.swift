import Foundation
import FitCore

/// Organize Files into Folders: sorts files into subfolders by kind (Images, Videos, Documents,
/// Audio, Archives, Other), by date (year and month taken, else the file's date) or by extension.
///
/// It moves the originals, so it plans every move first with `FileOrganizer`: files only move
/// into a subfolder of the folder they're in, nothing is ever overwritten (a clash becomes
/// "name 2.ext"), files already in the right folder stay, and dropping a folder organizes the
/// files directly in it and leaves its subfolders alone. If a move fails, every move already
/// made is undone. The result text lists where each file went; "Preview only" moves nothing.
public struct OrganizeFilesTool: FileTool {
    public struct Options: ToolOptions {
        /// "kind", "date" or "extension".
        public var organizeBy: String = "kind"
        /// For "date": "yearMonth" (2024/05), "yearMonthFlat" (2024-05) or "year" (2024).
        public var dateFolders: String = "yearMonth"
        /// List the moves without making them.
        public var previewOnly: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var date = Options(); date.organizeBy = "date"
            var ext = Options(); ext.organizeBy = "extension"
            var preview = Options(); preview.previewOnly = true
            return [
                ToolPreset("By kind", detail: "Images, Videos, Documents…", Options()),
                ToolPreset("By year and month", detail: "2024/05, from the date taken", date),
                ToolPreset("By extension", detail: "JPG, PDF, ZIP…", ext),
                ToolPreset("Preview only", detail: "See the moves first", preview),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "organize-files", name: "Organize Files into Folders",
                       summary: "Sort files into folders by kind, date taken or extension.",
                       categories: [.files], accepts: Set(FileKind.allCases), mode: .combine,
                       keywords: ["organize", "sort", "tidy", "downloads", "folders", "clean up", "by date", "by type"],
                       pickerRank: 95, changesOriginals: true)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let by = o.organizeBy.lowercased()
        guard ["kind", "date", "extension"].contains(by) else {
            throw ToolFailure("“\(o.organizeBy)” isn't a way to organize.", suggestion: "Use kind, date or extension.")
        }

        // Work out each file's folder first (dates can need reading the file).
        var folders: [URL: String] = [:]
        for (i, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let key = url.standardizedFileURL
            switch by {
            case "date":
                var date = await MediaDates.captured(url)
                if date == nil {
                    let file = MediaDates.fileDates(url)
                    date = file.created ?? file.modified
                }
                folders[key] = FileOrganizer.dateFolder(for: date ?? Date(), style: o.dateFolders)
            case "extension":
                folders[key] = FileOrganizer.extensionFolder(for: url)
            default:
                folders[key] = FileOrganizer.kindFolder(for: url)
            }
            job.progress(0.5 * Double(i + 1) / Double(job.inputs.count))
        }

        let plan = FileOrganizer.plan(job.inputs, folderFor: { folders[$0.standardizedFileURL] ?? "Other" })
        guard !plan.moves.isEmpty else {
            if !plan.alreadyInPlace.isEmpty { throw ToolSkip("Everything is already in the right folder.") }
            throw ToolSkip("There were no files to organize.")
        }
        let parents = Set(plan.moves.map { $0.source.deletingLastPathComponent().lastPathComponent })
        let folderCount = Set(plan.moves.map(\.folder)).count
        let place = parents.count == 1 ? " in “\(parents.first!)”" : ""

        var lines = ["\(o.previewOnly ? "Would move" : "Moved") \(plan.moves.count) file\(plan.moves.count == 1 ? "" : "s") into \(folderCount) folder\(folderCount == 1 ? "" : "s")\(place):"]
        lines += FileOrganizer.describe(plan.moves)
        var notes: [String] = []
        if !plan.alreadyInPlace.isEmpty {
            notes.append("\(plan.alreadyInPlace.count) already in the right folder.")
        }
        if !plan.leftInSubfolders.isEmpty {
            notes.append("Left \(plan.leftInSubfolders.count) file\(plan.leftInSubfolders.count == 1 ? "" : "s") in subfolders where \(plan.leftInSubfolders.count == 1 ? "it was" : "they were").")
        }
        let renamed = plan.moves.filter { $0.source.lastPathComponent != $0.destination.lastPathComponent }.count
        if renamed > 0 {
            notes.append("\(renamed) got a number added to the name because a file with that name was already there.")
        }

        if o.previewOnly {
            notes.insert("Preview only: nothing was moved.", at: 0)
            return ToolProduct(notes: notes, text: lines.joined(separator: "\n"), detail: "Preview")
        }
        try Task.checkCancellation()
        try FileOrganizer.apply(plan)
        job.progress(1)
        notes.insert("Moved the original files; nothing was copied or overwritten.", at: 0)
        return ToolProduct(notes: notes, text: lines.joined(separator: "\n"),
                           detail: "\(plan.moves.count) moved into \(folderCount) folder\(folderCount == 1 ? "" : "s")\(place)")
    }
}
