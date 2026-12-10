import AppKit
import CoreGraphics
import Foundation
import FitCore
import PDFKit
import Vision

/// Reads where text sits on a PDF page, for PDF to Excel and PDF to PowerPoint: words with their
/// boxes (from PDFKit's per-character bounds, or Vision for scanned pages), styled lines, and the
/// drawn lines of table borders. Positions are in points from the top left of the page's crop box,
/// before any /Rotate.
enum PDFTextReader {
    // MARK: Words

    /// Every word on the page, built from PDFKit's characters: a space, a line change or a jump
    /// sideways ends a word. Each character and its box are read through its own one-character
    /// selection: `page.string` adds line breaks that `characterBounds(at:)` doesn't count, so
    /// pairing the two by index shifts boxes by a character per line.
    static func words(on page: PDFPage) -> [PDFWord] {
        let count = page.numberOfCharacters
        guard count > 0 else { return [] }
        let crop = page.bounds(for: .cropBox)
        var words: [PDFWord] = []
        var text = ""
        var box = CGRect.null
        func finish() {
            if !text.isEmpty, !box.isNull, box.width > 0 || box.height > 0 {
                words.append(PDFWord(text, x: Double(box.minX - crop.minX), top: Double(crop.maxY - box.maxY),
                                     width: Double(box.width), height: Double(max(box.height, 1))))
            }
            text = ""
            box = .null
        }
        var lastChar: (text: String, box: CGRect)?
        for i in 0..<count {
            // The character and its box both come from the same selection, so they always match.
            guard let selection = page.selection(for: NSRange(location: i, length: 1)),
                  let piece = selection.string, !piece.isEmpty else {
                finish()
                continue
            }
            if piece.unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) || $0.properties.generalCategory == .control }) {
                finish()
                continue
            }
            let b = selection.bounds(for: page)
            guard b.width > 0 || b.height > 0 else { continue }
            // At a line's end PDFKit can hand back the last character again for the line break
            // it adds: same text, same box. Skip the repeat.
            if let last = lastChar, last.text == piece, abs(last.box.minX - b.minX) < 0.01, abs(last.box.minY - b.minY) < 0.01,
               abs(last.box.width - b.width) < 0.01 {
                continue
            }
            lastChar = (piece, b)
            if !box.isNull {
                let h = max(box.height, b.height, 1)
                let sideways = b.minX - box.maxX > h * 0.3 || b.maxX < box.minX - 1
                let otherLine = abs(b.midY - box.midY) > h * 0.5
                if sideways || otherLine { finish() }
            }
            text += piece.trimmingCharacters(in: .whitespacesAndNewlines)
            box = box.isNull ? b : box.union(b)
        }
        finish()
        return words
    }

    /// Words read from a picture of the page (a scan) with Vision, each with its own box.
    static func ocrWords(on page: PDFPage, dpi: CGFloat = 220) throws -> [PDFWord] {
        let image = try PDFSupport.image(of: page, dpi: dpi)
        let observations = try VisionText.observations(image)
        guard let cg = page.pageRef else { return [] }
        // The picture is in display space (rotation applied); words are wanted in page space like
        // PDFKit's, which for an unrotated page is the same thing.
        let size = PDFSupport.displaySize(of: cg)
        var out: [PDFWord] = []
        for obs in observations {
            guard let candidate = obs.topCandidates(1).first else { continue }
            let s = candidate.string
            var index = s.startIndex
            for word in s.split(separator: " ", omittingEmptySubsequences: true) {
                guard let r = s.range(of: word, range: index..<s.endIndex) else { continue }
                index = r.upperBound
                let rect = (try? candidate.boundingBox(for: r))?.boundingBox ?? obs.boundingBox
                out.append(PDFWord(String(word), x: Double(rect.minX * size.width), top: Double((1 - rect.maxY) * size.height),
                                   width: Double(rect.width * size.width), height: Double(max(rect.height * size.height, 1))))
            }
        }
        return out
    }

    // MARK: Styled lines

    /// The page's lines with their runs' size, weight, colour and font, for text boxes on a slide.
    static func lines(on page: PDFPage) -> [PPTXWriter.Line] {
        let crop = page.bounds(for: .cropBox)
        guard let all = page.selection(for: crop) else { return [] }
        var out: [PPTXWriter.Line] = []
        for selection in all.selectionsByLine() {
            guard let string = selection.string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let box = selection.bounds(for: page)
            guard box.width > 0, box.height > 0 else { continue }
            var runs: [PPTXWriter.Run] = []
            if let styled = selection.attributedString, styled.length > 0 {
                styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attrs, range, _ in
                    let piece = (styled.string as NSString).substring(with: range).replacingOccurrences(of: "\n", with: " ")
                    guard !piece.isEmpty else { return }
                    let font = attrs[.font] as? NSFont
                    let traits = font?.fontDescriptor.symbolicTraits ?? []
                    let name = font?.fontName.lowercased() ?? ""
                    var color: String?
                    if let c = (attrs[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) {
                        color = String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                                       Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
                    }
                    runs.append(PPTXWriter.Run(piece, size: Double(font?.pointSize ?? box.height * 0.8),
                                               bold: traits.contains(.bold) || name.contains("bold"),
                                               italic: traits.contains(.italic) || name.contains("italic") || name.contains("oblique"),
                                               color: color, font: font?.familyName))
                }
            }
            if runs.isEmpty {
                runs = [PPTXWriter.Run(string.replacingOccurrences(of: "\n", with: " "), size: Double(box.height * 0.8))]
            }
            while let last = runs.last, last.text.hasSuffix(" ") {
                runs[runs.count - 1].text = String(last.text.dropLast())
                if runs[runs.count - 1].text.isEmpty { runs.removeLast() }
            }
            guard !runs.isEmpty else { continue }
            out.append(PPTXWriter.Line(runs: runs, x: Double(box.minX - crop.minX), top: Double(crop.maxY - box.maxY),
                                       width: Double(box.width), height: Double(box.height)))
        }
        return out
    }

    // MARK: Drawn lines

    /// Thin horizontal and vertical lines drawn on the page (table borders and cell dividers),
    /// read from its content stream: thin filled rectangles, the edges of stroked rectangles, and
    /// stroked straight lines. Lines drawn inside reusable drawings (forms) aren't read.
    static func rulings(on page: PDFPage) -> [PDFRuling] {
        guard let cg = page.pageRef, let table = CGPDFOperatorTableCreate() else { return [] }
        defer { CGPDFOperatorTableRelease(table) }
        let collector = RulingCollector()
        CGPDFOperatorTableSetCallback(table, "q") { _, info in _ = RulingCollector.from(info)?.save() }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in _ = RulingCollector.from(info)?.restore() }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            guard let c = RulingCollector.from(info), let v = RulingCollector.pop(scanner, 6) else { return }
            c.concat(CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]))
        }
        CGPDFOperatorTableSetCallback(table, "re") { scanner, info in
            guard let c = RulingCollector.from(info), let v = RulingCollector.pop(scanner, 4) else { return }
            c.rect(CGRect(x: v[0], y: v[1], width: v[2], height: v[3]))
        }
        CGPDFOperatorTableSetCallback(table, "m") { scanner, info in
            guard let c = RulingCollector.from(info), let v = RulingCollector.pop(scanner, 2) else { return }
            c.move(CGPoint(x: v[0], y: v[1]))
        }
        CGPDFOperatorTableSetCallback(table, "l") { scanner, info in
            guard let c = RulingCollector.from(info), let v = RulingCollector.pop(scanner, 2) else { return }
            c.line(CGPoint(x: v[0], y: v[1]))
        }
        for op in ["S", "s"] {
            CGPDFOperatorTableSetCallback(table, op) { _, info in _ = RulingCollector.from(info)?.paint(stroke: true, fill: false) }
        }
        for op in ["f", "F", "f*"] {
            CGPDFOperatorTableSetCallback(table, op) { _, info in _ = RulingCollector.from(info)?.paint(stroke: false, fill: true) }
        }
        for op in ["B", "B*", "b", "b*"] {
            CGPDFOperatorTableSetCallback(table, op) { _, info in _ = RulingCollector.from(info)?.paint(stroke: true, fill: true) }
        }
        CGPDFOperatorTableSetCallback(table, "n") { _, info in _ = RulingCollector.from(info)?.paint(stroke: false, fill: false) }

        let stream = CGPDFContentStreamCreateWithPage(cg)
        defer { CGPDFContentStreamRelease(stream) }
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(collector).toOpaque())
        defer { CGPDFScannerRelease(scanner) }
        withExtendedLifetime(collector) { _ = CGPDFScannerScan(scanner) }

        let crop = page.bounds(for: .cropBox)
        return collector.found.compactMap { seg -> PDFRuling? in
            let a = seg.0, b = seg.1
            if abs(a.x - b.x) < 1.5 {
                guard abs(a.y - b.y) >= 5 else { return nil }
                return PDFRuling(vertical: true, position: Double((a.x + b.x) / 2 - crop.minX),
                                 start: Double(crop.maxY - max(a.y, b.y)), end: Double(crop.maxY - min(a.y, b.y)))
            }
            if abs(a.y - b.y) < 1.5 {
                guard abs(a.x - b.x) >= 5 else { return nil }
                return PDFRuling(vertical: false, position: Double(crop.maxY - (a.y + b.y) / 2),
                                 start: Double(min(a.x, b.x) - crop.minX), end: Double(max(a.x, b.x) - crop.minX))
            }
            return nil
        }
    }

    /// Follows the drawing operators that make table lines; the scanner calls it through C callbacks.
    final class RulingCollector {
        var ctm = CGAffineTransform.identity
        var stack: [CGAffineTransform] = []
        /// The path being built, in page space: rectangles and straight segments.
        var rects: [CGRect] = []
        var segments: [(CGPoint, CGPoint)] = []
        var current: CGPoint?
        var found: [(CGPoint, CGPoint)] = []

        static func from(_ info: UnsafeMutableRawPointer?) -> RulingCollector? {
            guard let info else { return nil }
            return Unmanaged<RulingCollector>.fromOpaque(info).takeUnretainedValue()
        }

        /// Pops `count` numbers, returned in the order they were written.
        static func pop(_ scanner: CGPDFScannerRef, _ count: Int) -> [CGFloat]? {
            var values: [CGFloat] = []
            for _ in 0..<count {
                var v: CGPDFReal = 0
                guard CGPDFScannerPopNumber(scanner, &v) else { return nil }
                values.append(CGFloat(v))
            }
            return values.reversed()
        }

        func save() { stack.append(ctm) }
        func restore() { if let t = stack.popLast() { ctm = t } }
        func concat(_ t: CGAffineTransform) { ctm = t.concatenating(ctm) }

        func rect(_ r: CGRect) {
            // Only axis-aligned transforms keep a rectangle a rectangle.
            guard abs(ctm.b) < 0.001, abs(ctm.c) < 0.001 else { return }
            rects.append(r.applying(ctm).standardized)
            current = nil
        }

        func move(_ p: CGPoint) { current = p.applying(ctm) }

        func line(_ p: CGPoint) {
            let end = p.applying(ctm)
            if let start = current { segments.append((start, end)) }
            current = end
        }

        func paint(stroke: Bool, fill: Bool) {
            defer { rects = []; segments = []; current = nil }
            guard stroke || fill else { return }
            guard found.count < 20_000 else { return }
            for r in rects {
                if r.width < 3 && r.height >= 5 {
                    found.append((CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY)))
                } else if r.height < 3 && r.width >= 5 {
                    found.append((CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY)))
                } else if stroke {
                    found.append((CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY)))
                    found.append((CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)))
                    found.append((CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)))
                    found.append((CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)))
                }
            }
            if stroke { found += segments }
        }
    }
}
