import CoreGraphics
import Foundation
import FitCore
import ImageIO
import PDFKit

/// Remove Metadata: strip location (or everything identifying) from images, and author/creator
/// details from PDFs. Images are edited losslessly where ImageIO allows it; the result is read
/// back and checked, and re-encoded at maximum quality only if the lossless edit didn't take.
public struct RemoveMetadataTool: FileTool {
    public struct Options: ToolOptions {
        public enum Mode: String, Codable, Sendable, CaseIterable {
            /// GPS only; camera, date and the rest are kept.
            case stripLocation
            /// Location, camera, dates, author, software, captions.
            case stripAll
        }

        public var mode: Mode = .stripAll
        /// PDFs: new title ("" = keep the current title).
        public var pdfTitle: String = ""
        /// PDFs: new author ("" = remove the author).
        public var pdfAuthor: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var location = Options(); location.mode = .stripLocation
            return [
                ToolPreset("Remove everything", detail: "Location, camera, dates, author", Options()),
                ToolPreset("Location only", detail: "Keep camera and date details", location),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "remove-metadata", name: "Remove Metadata",
                       summary: "Strip location, camera and author details before sharing.",
                       categories: [.images, .pdf], accepts: [.image, .pdf],
                       keywords: ["exif", "gps", "location", "privacy", "author", "strip", "clean"],
                       pickerRank: 60)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        if FileKind.of(job.input) == .pdf { return try cleanPDF(job) }
        return try cleanImage(job)
    }

    // MARK: Images

    /// Identifying keys that should be gone after cleaning.
    static func leftovers(_ props: [CFString: Any], mode: Options.Mode) -> [String] {
        var found: [String] = []
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any], !gps.isEmpty { found.append("location") }
        guard mode == .stripAll else { return found }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        if exif[kCGImagePropertyExifDateTimeOriginal] != nil || exif[kCGImagePropertyExifDateTimeDigitized] != nil || tiff[kCGImagePropertyTIFFDateTime] != nil {
            found.append("dates")
        }
        if tiff[kCGImagePropertyTIFFMake] != nil || tiff[kCGImagePropertyTIFFModel] != nil || exif[kCGImagePropertyExifLensModel] != nil
            || exif[kCGImagePropertyExifBodySerialNumber] != nil {
            found.append("camera")
        }
        if tiff[kCGImagePropertyTIFFArtist] != nil || tiff[kCGImagePropertyTIFFCopyright] != nil || tiff[kCGImagePropertyTIFFSoftware] != nil {
            found.append("author/software")
        }
        if let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any], !iptc.isEmpty { found.append("captions") }
        if let aux = props[kCGImagePropertyExifAuxDictionary] as? [CFString: Any], !aux.isEmpty { found.append("camera") }
        return found
    }

    private func cleanImage(_ job: ToolJob<Options>) throws -> ToolProduct {
        let input = job.input
        let mode = job.options.mode
        let before = ImageIOSupport.properties(input)
        guard !Self.leftovers(before, mode: mode).isEmpty else {
            throw ToolSkip(mode == .stripLocation ? "No location data to remove." : "No identifying metadata to remove.")
        }
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil), let type = CGImageSourceGetType(source) else {
            throw ToolFailure.unreadable(input)
        }
        let out = job.output(for: input, suffix: "-clean")
        let orientation = (before[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1

        // 1. Lossless: copy the compressed image data, replacing only the metadata.
        var lossless = false
        if let dest = CGImageDestinationCreateWithURL(out as CFURL, type, CGImageSourceGetCount(source), nil) {
            var opts: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
            if mode != .stripAll, let meta = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
                // Hand the original metadata over explicitly so only GPS is dropped.
                opts[kCGImageDestinationMetadata] = meta
                opts[kCGImageDestinationMergeMetadata] = false
            }
            if mode == .stripAll {
                opts[kCGImageDestinationMetadata] = CGImageMetadataCreateMutable()
                opts[kCGImageDestinationMergeMetadata] = false
                if orientation != 1 { opts[kCGImageDestinationOrientation] = orientation }
            }
            if CGImageDestinationCopyImageSource(dest, source, opts as CFDictionary, nil) {
                let after = ImageIOSupport.properties(out)
                lossless = Self.leftovers(after, mode: mode).isEmpty && (mode == .stripAll || Self.keptCaptureDate(before, after))
            }
        }
        job.progress(0.5)

        // 2. Fallback: re-encode at maximum quality without the metadata.
        var notes: [String] = []
        if !lossless {
            try? FileManager.default.removeItem(at: out)
            let loaded = try ImageIOSupport.load(input)
            let format = ImageToolSupport.keepFormat(for: input, hasAlpha: loaded.hasAlpha)
            let reencoded = job.output(for: input, suffix: "-clean", ext: ImageToolSupport.fileExtension(for: format, input: input))
            let policy: MetadataPolicy = mode == .stripAll ? .stripAll : .stripLocation
            try ImageIOSupport.write(loaded.image, to: reencoded, format: format, quality: 1.0,
                                     metadata: ImageIOSupport.metadata(from: loaded.properties, policy: policy))
            let left = Self.leftovers(ImageIOSupport.properties(reencoded), mode: mode)
            guard left.isEmpty else {
                throw ToolFailure("Couldn't remove the \(left.joined(separator: ", ")) from this image, so nothing was saved.")
            }
            notes.append("This format can't be edited losslessly, so it was re-saved at maximum quality.")
            return ToolProduct(file: reencoded, notes: notes, detail: "Removed \(Self.leftovers(before, mode: mode).joined(separator: ", "))")
        }
        return ToolProduct(file: out, detail: "Removed \(Self.leftovers(before, mode: mode).joined(separator: ", ")) · lossless")
    }

    /// "Location only" must not lose anything else; the capture date is the part people notice.
    static func keptCaptureDate(_ before: [CFString: Any], _ after: [CFString: Any]) -> Bool {
        let had = (before[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal]
        let has = (after[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal]
        return had == nil || has != nil
    }

    // MARK: PDFs

    private func cleanPDF(_ job: ToolJob<Options>) throws -> ToolProduct {
        let input = job.input
        let o = job.options
        let doc = try PDFSupport.open(input)
        var attrs = doc.documentAttributes ?? [:]
        var removed: [String] = []
        let strip: [(PDFDocumentAttribute, String)] = [
            (.authorAttribute, "author"), (.creatorAttribute, "creator app"), (.producerAttribute, "producer"),
            (.subjectAttribute, "subject"), (.keywordsAttribute, "keywords"),
            (.creationDateAttribute, "created date"), (.modificationDateAttribute, "modified date"),
        ]
        for (key, label) in strip {
            let had = attrs.removeValue(forKey: key) != nil
            let hadRaw = attrs.removeValue(forKey: key.rawValue) != nil
            if had || hadRaw { removed.append(label) }
        }
        let title = o.pdfTitle.trimmingCharacters(in: .whitespaces)
        let author = o.pdfAuthor.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { attrs[PDFDocumentAttribute.titleAttribute] = title }
        if !author.isEmpty { attrs[PDFDocumentAttribute.authorAttribute] = author }
        guard !removed.isEmpty || !title.isEmpty || !author.isEmpty else {
            throw ToolSkip("No author or creator details to remove.")
        }
        doc.documentAttributes = attrs
        job.progress(0.4)
        let out = job.output(for: input, suffix: "-clean")
        try PDFSupport.write(doc, to: out)
        var notes: [String] = []
        if !removed.isEmpty { notes.append("Removed: \(removed.joined(separator: ", ")).") }
        notes.append("macOS records itself as the PDF producer when saving.")
        return ToolProduct(file: out, notes: notes, detail: "PDF details")
    }
}
