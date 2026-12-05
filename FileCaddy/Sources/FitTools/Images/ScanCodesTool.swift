import CoreGraphics
import Foundation
import FitCore
import PDFKit
import Vision

/// Scan QR & Barcodes: finds every QR code and barcode in images and PDF pages with Vision, on
/// this Mac, and lists what each says in one CSV (or text file) for all the files added.
public struct ScanCodesTool: FileTool {
    public struct Options: ToolOptions {
        /// PDF pages to scan, like "1-3, 5", or "all".
        public var pages: String = "all"
        /// "csv" (File, Page, Type, Content) or "txt" (just the contents, one per line).
        public var saveAs: String = "csv"
        /// Name of the list; empty = "Scanned Codes".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var text = Options(); text.saveAs = "txt"
            var first = Options(); first.pages = "1"
            return [
                ToolPreset("Spreadsheet", detail: "A CSV with file, page, type and content", Options()),
                ToolPreset("Plain list", detail: "Just what the codes say, one per line", text),
                ToolPreset("First page only", detail: "Quicker for long PDFs", first),
            ]
        }
    }

    struct Found: Equatable {
        var file: String
        var page: Int?
        var type: String
        var content: String
    }

    /// Resolution PDF pages are drawn at for scanning; enough for small printed barcodes.
    static let pdfDPI: CGFloat = 250

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "scan-codes",
        name: "Scan QR & Barcodes",
        summary: "Read the QR codes and barcodes in images and PDFs, and list what they say.",
        categories: [.images, .pdf],
        accepts: [.image, .pdf],
        mode: .combine,
        keywords: ["qr", "qr code", "barcode", "scan", "read", "decode", "ean", "upc", "code 128", "data matrix", "reader"],
        pickerRank: 60
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let saveAs = o.saveAs.lowercased()
        guard ["csv", "txt"].contains(saveAs) else {
            throw ToolFailure("“\(o.saveAs)” isn't a list format.", suggestion: "Use csv or txt.")
        }
        var found: [Found] = []
        var notes: [String] = []
        var scanned = 0
        for (i, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            do {
                if FileKind.of(url) == .pdf {
                    let doc = try PDFSupport.open(url)
                    let all = o.pages.trimmingCharacters(in: .whitespaces).lowercased()
                    let pages: [Int]
                    if all.isEmpty || all == "all" {
                        pages = Array(1...max(doc.pageCount, 1))
                    } else {
                        pages = try PageSelection.pages(o.pages, pageCount: doc.pageCount)
                    }
                    for (n, number) in pages.enumerated() {
                        try Task.checkCancellation()
                        guard let page = doc.page(at: number - 1) else { continue }
                        let image = try PDFSupport.image(of: page, dpi: Self.pdfDPI)
                        found += try Self.codes(in: image).map { Found(file: name, page: number, type: $0.type, content: $0.content) }
                        job.progress((Double(i) + Double(n + 1) / Double(pages.count)) / Double(job.inputs.count))
                    }
                } else {
                    let image = try ImageIOSupport.load(url).image
                    found += try Self.codes(in: image).map { Found(file: name, page: nil, type: $0.type, content: $0.content) }
                }
                scanned += 1
            } catch let failure as ToolFailure {
                notes.append("Skipped “\(name)”: \(failure.message)")
            }
            job.progress(Double(i + 1) / Double(job.inputs.count))
        }
        guard !found.isEmpty else {
            if scanned == 0, let first = notes.first { throw ToolFailure(first) }
            throw ToolSkip(job.inputs.count == 1
                           ? "No QR codes or barcodes were found. Try a sharper, closer photo of the code."
                           : "No QR codes or barcodes were found in these files.")
        }

        let typed = o.outputName.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = typed.isEmpty ? "Scanned Codes" : OutputNaming.sanitize(typed)
        if name.lowercased().hasSuffix(".\(saveAs)") { name = String(name.dropLast(saveAs.count + 1)) }
        let out = job.output(named: "\(name).\(saveAs)")
        let text: String
        if saveAs == "csv" {
            let rows = found.map { [$0.file, $0.page.map(String.init) ?? "", $0.type, $0.content] }
            // A byte order mark so Excel opens accents and emoji correctly.
            text = "\u{FEFF}" + CSV.format([["File", "Page", "Type", "Content"]] + rows)
        } else {
            text = found.map { $0.content.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ") }
                .joined(separator: "\n") + "\n"
        }
        do { try Data(text.utf8).write(to: out) } catch {
            throw ToolFailure("Couldn't write the list.", suggestion: "Check your disk has free space.")
        }
        notes.insert("Found \(found.count) code\(found.count == 1 ? "" : "s") in \(Set(found.map(\.file)).count) file\(Set(found.map(\.file)).count == 1 ? "" : "s").", at: 0)
        let kinds = Set(found.map(\.type)).sorted().joined(separator: ", ")
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes,
                           text: found.map(\.content).joined(separator: "\n"), detail: kinds)
    }

    /// Codes in one picture, in reading order (top to bottom, then left to right), without repeats.
    static func codes(in image: CGImage) throws -> [(type: String, content: String)] {
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch {
            throw ToolFailure("This Mac couldn't scan the picture.", suggestion: "Try again, or save it as PNG or JPEG first.")
        }
        let observations = (request.results ?? []).sorted { a, b in
            let rowA = (1 - a.boundingBox.midY), rowB = (1 - b.boundingBox.midY)
            if abs(rowA - rowB) > 0.03 { return rowA < rowB }
            return a.boundingBox.minX < b.boundingBox.minX
        }
        var result: [(type: String, content: String)] = []
        for observation in observations {
            let content = observation.payloadStringValue ?? "(not text: this code holds raw data)"
            let type = typeName(observation.symbology.rawValue)
            if result.contains(where: { $0.type == type && $0.content == content }) { continue }
            result.append((type, content))
        }
        return result
    }

    /// "VNBarcodeSymbologyEAN13" → "EAN-13".
    static func typeName(_ raw: String) -> String {
        let key = raw.hasPrefix("VNBarcodeSymbology") ? String(raw.dropFirst("VNBarcodeSymbology".count)) : raw
        let names: [String: String] = [
            "QR": "QR code", "MicroQR": "Micro QR code", "Aztec": "Aztec", "DataMatrix": "Data Matrix",
            "PDF417": "PDF417", "MicroPDF417": "MicroPDF417", "EAN13": "EAN-13", "EAN8": "EAN-8",
            "UPCE": "UPC-E", "Code128": "Code 128", "Code39": "Code 39", "Code39Checksum": "Code 39",
            "Code39FullASCII": "Code 39", "Code39FullASCIIChecksum": "Code 39", "Code93": "Code 93",
            "Code93i": "Code 93", "ITF14": "ITF-14", "I2of5": "Interleaved 2 of 5",
            "I2of5Checksum": "Interleaved 2 of 5", "Codabar": "Codabar", "GS1DataBar": "GS1 DataBar",
            "GS1DataBarExpanded": "GS1 DataBar", "GS1DataBarLimited": "GS1 DataBar",
            "MSIPlessey": "MSI Plessey",
        ]
        return names[key] ?? key
    }
}
