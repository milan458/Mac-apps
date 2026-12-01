import Foundation
import FitCore
import ImageIO

/// Fix File & Photo Dates: sets each file's created and modified dates to when it was really
/// taken: from the photo's EXIF date (or a video's creation date), from a date in the file name
/// (`IMG_20240512_143015`, `WhatsApp Image 2024-05-12 at 14.30.15`…), or to a date you type.
///
/// Changing the dates on the original is the point of the tool, so it does that in place; the
/// contents are never touched. "Preview only" lists old → new dates and changes nothing.
/// "Add the date inside photos" never rewrites the original image: it saves a copy with the
/// EXIF date added losslessly (the original's file dates are still fixed).
public struct FixFileDatesTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (date taken, else the file name), "taken", "fileName" or "chosen".
        public var source: String = "auto"
        /// Used when source is "chosen": "2024-05-12" or "2024-05-12 14:30".
        public var chosenDate: String = ""
        public var setCreated: Bool = true
        public var setModified: Bool = true
        /// Images with no EXIF date: save a copy with the date added inside.
        public var addDateToPhotos: Bool = false
        /// List the changes without making them.
        public var previewOnly: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var name = Options(); name.source = "fileName"
            var preview = Options(); preview.previewOnly = true
            var copy = Options(); copy.source = "fileName"; copy.addDateToPhotos = true
            return [
                ToolPreset("From date taken or name", detail: "Photos, videos, WhatsApp images", Options()),
                ToolPreset("From the file name", detail: "IMG_20240512_143015.jpg", name),
                ToolPreset("Messaged photos", detail: "Also add the date inside a copy", copy),
                ToolPreset("Preview only", detail: "See the changes first", preview),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "fix-file-dates", name: "Fix File & Photo Dates",
                       summary: "Set file dates from when a photo was taken, from the date in its name, or to a date you choose.",
                       categories: [.files], accepts: Set(FileKind.allCases),
                       keywords: ["date", "created", "modified", "timestamp", "exif", "date taken", "whatsapp", "touch"],
                       pickerRank: 96, changesOriginals: true)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let name = input.lastPathComponent
        guard o.setCreated || o.setModified else {
            throw ToolFailure("Choose which dates to set: created, modified or both.")
        }
        let (date, origin) = try await Self.findDate(input, options: o)
        guard date <= Date().addingTimeInterval(86_400) else {
            throw ToolSkip("The date found (\(MediaDates.format(date))) is in the future, so the dates were left as they are.")
        }
        job.progress(0.3)

        let old = MediaDates.fileDates(input)
        let changeCreated = o.setCreated && !Self.same(old.created, date)
        let changeModified = o.setModified && !Self.same(old.modified, date)
        let isImage = FileKind.of(input) == .image
        let wantsCopy = o.addDateToPhotos && isImage && ImageIOSupport.captureDate(input) == nil
        guard changeCreated || changeModified || wantsCopy else {
            throw ToolSkip("The dates already match \(origin) (\(MediaDates.format(date))).")
        }

        var lines = [name]
        if o.setCreated { lines.append("  Created: \(MediaDates.format(old.created)) → \(MediaDates.format(date))\(changeCreated ? "" : " (already)")") }
        if o.setModified { lines.append("  Modified: \(MediaDates.format(old.modified)) → \(MediaDates.format(date))\(changeModified ? "" : " (already)")") }
        lines.append("  From \(origin)")

        if o.previewOnly {
            if wantsCopy { lines.append("  Would save a copy with the date taken added inside.") }
            return ToolProduct(notes: ["Preview only: no dates were changed."], text: lines.joined(separator: "\n"),
                               detail: "From \(origin)")
        }

        try Task.checkCancellation()
        var notes: [String] = []
        var files: [ProducedFile] = []
        if wantsCopy {
            let copy = job.output(for: input, suffix: "-dated")
            if Self.copyAddingDateTaken(input, date: date, to: copy) {
                try Self.setDates(copy, created: o.setCreated ? date : nil, modified: o.setModified ? date : nil)
                files.append(ProducedFile(url: copy))
                lines.append("  Saved a copy with the date taken inside: \(copy.lastPathComponent)")
                notes.append("The date taken was added inside a copy; the original image wasn't rewritten.")
            } else {
                notes.append("This kind of image can't take a date inside without re-encoding, so only the file dates were changed.")
            }
        }
        if changeCreated || changeModified {
            try Self.setDates(input, created: changeCreated ? date : nil, modified: changeModified ? date : nil)
            let now = MediaDates.fileDates(input)
            if (changeCreated && !Self.same(now.created, date)) || (changeModified && !Self.same(now.modified, date)) {
                throw ToolFailure("macOS didn't keep the new dates on “\(name)”.",
                                  suggestion: "The disk may not support them (some network and FAT drives don't store created dates).")
            }
            notes.insert("Changed the file's dates in place; its contents are untouched.", at: 0)
        }
        return ToolProduct(files: files, notes: notes, text: lines.joined(separator: "\n"), detail: "From \(origin)")
    }

    // MARK: Finding the date

    static func findDate(_ url: URL, options o: Options) async throws -> (Date, String) {
        let base = url.deletingPathExtension().lastPathComponent
        switch o.source.lowercased() {
        case "chosen":
            guard let d = FileNameDate.typed(o.chosenDate) else {
                throw ToolFailure(o.chosenDate.isEmpty ? "Type the date to use." : "“\(o.chosenDate)” isn't a date.",
                                  suggestion: "Use 2024-05-12, or 2024-05-12 14:30 for a time too.")
            }
            return (d, "the date you chose")
        case "taken", "photo", "exif":
            guard let d = await MediaDates.captured(url) else {
                throw ToolSkip("“\(url.lastPathComponent)” doesn't say when it was taken, so its dates were left as they are.")
            }
            return (d, "the date taken")
        case "filename", "name":
            guard let d = FileNameDate.date(in: base) else {
                throw ToolSkip("No date in the name “\(url.lastPathComponent)”, so its dates were left as they are.")
            }
            return (d, "the date in the file name")
        default:
            if let d = await MediaDates.captured(url) { return (d, "the date taken") }
            if let d = FileNameDate.date(in: base) { return (d, "the date in the file name") }
            throw ToolSkip("No date taken inside “\(url.lastPathComponent)” and no date in its name, so its dates were left as they are.")
        }
    }

    /// Within a second: file systems round dates differently.
    static func same(_ a: Date?, _ b: Date) -> Bool {
        guard let a else { return false }
        return abs(a.timeIntervalSince(b)) < 1
    }

    static func setDates(_ url: URL, created: Date?, modified: Date?) throws {
        var attrs: [FileAttributeKey: Any] = [:]
        if let created { attrs[.creationDate] = created }
        if let modified { attrs[.modificationDate] = modified }
        guard !attrs.isEmpty else { return }
        do {
            try FileManager.default.setAttributes(attrs, ofItemAtPath: url.path)
        } catch {
            throw ToolFailure("Couldn't change the dates of “\(url.lastPathComponent)”.",
                              suggestion: "Check the file isn't locked and you can edit it in Finder.")
        }
    }

    // MARK: Date taken inside a copy

    /// Copies the image data as-is (no re-encoding) and adds EXIF DateTimeOriginal and
    /// DateTimeDigitized. False when this format can't be copied losslessly.
    static func copyAddingDateTaken(_ input: URL, date: Date, to out: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil), let type = CGImageSourceGetType(source),
              let dest = CGImageDestinationCreateWithURL(out as CFURL, type, CGImageSourceGetCount(source), nil) else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let value = f.string(from: date) as CFString
        let meta = CGImageMetadataCreateMutable()
        guard CGImageMetadataSetValueMatchingImageProperty(meta, kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeOriginal, value),
              CGImageMetadataSetValueMatchingImageProperty(meta, kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeDigitized, value)
        else { return false }
        let opts: [CFString: Any] = [kCGImageDestinationMetadata: meta, kCGImageDestinationMergeMetadata: true]
        guard CGImageDestinationCopyImageSource(dest, source, opts as CFDictionary, nil) else {
            try? FileManager.default.removeItem(at: out)
            return false
        }
        guard let written = ImageIOSupport.captureDate(out), abs(written.timeIntervalSince(date)) < 1 else {
            try? FileManager.default.removeItem(at: out)
            return false
        }
        return true
    }
}
