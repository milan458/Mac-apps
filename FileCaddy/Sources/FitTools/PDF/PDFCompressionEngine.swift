import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// How hard Compress PDF works. Shown side by side with resulting sizes in the UI.
public enum PDFCompressionLevel: String, Codable, Sendable, CaseIterable {
    case light, medium, strong

    public var title: String {
        switch self {
        case .light: return "Light"
        case .medium: return "Medium"
        case .strong: return "Strong"
        }
    }

    public var detail: String {
        switch self {
        case .light: return "Re-saves images as JPEG; looks the same"
        case .medium: return "Also scales images to screen resolution"
        case .strong: return "Also re-scans image-only pages at low resolution"
        }
    }
}

/// Our own PDF compressor (no Ghostscript, which is AGPL): PDFKit's image write options for
/// Light/Medium, plus re-rendering image-only pages for Strong and for fit-under fallbacks.
enum PDFCompressionEngine {
    static func writeOptions(_ level: PDFCompressionLevel) -> [PDFDocumentWriteOption: Any] {
        switch level {
        case .light:
            return [.saveImagesAsJPEGOption: true]
        case .medium, .strong:
            return [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true]
        }
    }

    /// Compresses `input` at `level` into `output` (always starting from the original).
    /// Runs in the `filecaddy` helper when there is one (see `PDFEngineProcess`).
    static func compress(_ input: URL, level: PDFCompressionLevel, password: String?, to output: URL,
                         progress: @escaping ProgressSink = { _ in }) async throws {
        if let helper = PDFEngineProcess.helperURL,
           try await PDFEngineProcess.run(helper, ["compress", input.path, output.path, level.rawValue],
                                          password: password, input: input, progress: progress) == .done {
            progress(1)
            return
        }
        _ = try compressHere(input, level: level, password: password, to: output, progress: progress)
    }

    /// Does the work in this process. Returns the written document so the helper can exit
    /// without freeing it.
    static func compressHere(_ input: URL, level: PDFCompressionLevel, password: String?, to output: URL,
                             progress: (Double) -> Void = { _ in }) throws -> PDFDocument {
        let doc = try PDFSupport.open(input, password: password)
        let count = doc.pageCount
        if level == .strong {
            _ = try rasterize(doc, dpi: 110, quality: 0.5, onlyImagePages: true) { progress($0 * 0.9) }
        }
        markEdited(doc)
        try PDFSupport.write(doc, to: output, options: writeOptions(level), expectedPages: count)
        progress(1)
        return doc
    }

    /// Since macOS 27, PDFKit copies an unedited document as it is and ignores the image options.
    /// Adding and removing a blank page makes it write every page again.
    private static func markEdited(_ doc: PDFDocument) {
        let count = doc.pageCount
        doc.insert(PDFPage(), at: count)
        doc.removePage(at: count)
    }

    /// Re-renders every page (text becomes part of the image) at `dpi` as JPEG `quality`.
    /// Runs in the `filecaddy` helper when there is one (see `PDFEngineProcess`).
    static func rasterizeAll(_ input: URL, password: String?, dpi: CGFloat, quality: Double, to output: URL,
                             progress: @escaping ProgressSink = { _ in }) async throws {
        if let helper = PDFEngineProcess.helperURL,
           try await PDFEngineProcess.run(helper, ["rasterize", input.path, output.path, "\(Double(dpi))", "\(quality)"],
                                          password: password, input: input, progress: progress) == .done {
            return
        }
        _ = try rasterizeAllHere(input, password: password, dpi: dpi, quality: quality, to: output, progress: progress)
    }

    static func rasterizeAllHere(_ input: URL, password: String?, dpi: CGFloat, quality: Double, to output: URL,
                                 progress: (Double) -> Void = { _ in }) throws -> PDFDocument {
        let doc = try PDFSupport.open(input, password: password)
        let count = doc.pageCount
        _ = try rasterize(doc, dpi: dpi, quality: quality, onlyImagePages: false, progress: progress)
        try PDFSupport.write(doc, to: output, expectedPages: count)
        return doc
    }

    /// Replaces pages in `doc` with JPEG renders of themselves. Returns how many were replaced.
    @discardableResult
    static func rasterize(_ doc: PDFDocument, dpi: CGFloat, quality: Double, onlyImagePages: Bool,
                          progress: (Double) -> Void = { _ in }) throws -> Int {
        var replaced = 0
        let count = doc.pageCount
        for i in 0..<count {
            try Task.checkCancellation()
            guard let page = doc.page(at: i), let cg = page.pageRef else { continue }
            if onlyImagePages && PDFSupport.hasText(page) { continue }
            let rendered = try PDFSupport.image(of: page, dpi: dpi)
            guard let jpeg = PDFImageHelpers.jpegBackedImage(rendered, quality: quality) else {
                throw ToolFailure("Couldn't re-encode page \(i + 1) as JPEG.")
            }
            let size = PDFSupport.displaySize(of: cg)
            let single = try PDFImageHelpers.imagePageDocument(jpeg, pageSize: size, imageRect: CGRect(origin: .zero, size: size))
            PDFSupport.replacePage(at: i, in: doc, with: single)
            replaced += 1
            progress(Double(i + 1) / Double(count))
        }
        return replaced
    }
}
