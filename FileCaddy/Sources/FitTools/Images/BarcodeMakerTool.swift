import CoreGraphics
import CoreImage
import CoreText
import Foundation
import FitCore

/// Barcode Maker: product, label and ticket barcodes as PNG, SVG or PDF. Code 128, EAN-13,
/// UPC-A, EAN-8 and Code 39 are encoded by our own Swift in FitCore (`Barcode`, check digits
/// added or checked); PDF417 and Aztec come from Core Image's generators. Like QR Code Maker it
/// takes a code typed in the app (saved as a small file, so results go to Downloads) or a list:
/// a .txt (one per line) or a .csv (one per row).
public struct BarcodeMakerTool: FileTool {
    public struct Options: ToolOptions {
        /// "code128", "ean13", "upca", "ean8", "code39", "pdf417" or "aztec".
        public var symbology: String = "code128"
        /// "png", "svg" or "pdf".
        public var format: String = "png"
        /// Width of the narrowest bar (one module), in pixels for PNG and SVG. PDF uses 72/300 of a
        /// point per pixel, so 4 prints at about 0.34 mm, the standard size for EAN.
        public var moduleWidth: Int = 4
        /// Bar height in pixels (one-dimensional codes).
        public var height: Int = 240
        /// The text under the bars.
        public var showText: Bool = true
        /// Code 39 only: add the optional check character.
        public var checkDigit: Bool = false
        public var foreground: String = "#000000"
        public var background: String = "#FFFFFF"
        public var transparentBackground: Bool = false
        /// Text files: one code per line, or the whole file as one code (PDF417 and Aztec).
        public var onePerLine: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var ean = Options(); ean.symbology = "ean13"
            var upc = Options(); upc.symbology = "upca"
            var ean8 = Options(); ean8.symbology = "ean8"
            var svg = Options(); svg.format = "svg"
            var ticket = Options(); ticket.symbology = "pdf417"; ticket.moduleWidth = 3
            var aztec = Options(); aztec.symbology = "aztec"; aztec.moduleWidth = 8
            var pdf = Options(); pdf.symbology = "ean13"; pdf.format = "pdf"
            return [
                ToolPreset("Shipping and labels", detail: "Code 128, any text or numbers", Options()),
                ToolPreset("Product in shops (EAN-13)", detail: "12 or 13 digits", ean),
                ToolPreset("US product (UPC-A)", detail: "11 or 12 digits", upc),
                ToolPreset("Small product (EAN-8)", detail: "7 or 8 digits", ean8),
                ToolPreset("Print-ready SVG", detail: "Code 128, sharp at any size", svg),
                ToolPreset("Packaging PDF (EAN-13)", detail: "Vector PDF for the printer", pdf),
                ToolPreset("Ticket or boarding pass", detail: "PDF417", ticket),
                ToolPreset("Aztec", detail: "Square code for tickets and phones", aztec),
            ]
        }
    }

    static let extensions: Set<String> = ["txt", "text", "csv", "tsv", Barcode.typedExtension]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "barcode-maker",
        name: "Barcode Maker",
        summary: "Make barcodes for products, labels and tickets (Code 128, EAN-13, UPC-A, EAN-8, Code 39, PDF417, Aztec) as PNG, SVG or PDF.",
        categories: [.images, .files],
        accepts: [.other],
        keywords: ["barcode", "barcode generator", "bar code", "code 128", "ean", "ean-13", "upc", "upc-a", "ean-8", "code 39",
                   "pdf417", "aztec", "label", "sku", "product", "gtin", "generator", "make"],
        pickerRank: 76
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a list of codes. Barcode Maker reads .txt and .csv files.")
        }
        guard let symbology = Barcode.Symbology(name: o.symbology) else {
            throw ToolFailure("“\(o.symbology)” isn't a barcode type Barcode Maker makes.",
                              suggestion: "Use code128, ean13, upca, ean8, code39, pdf417 or aztec.")
        }
        let format = o.format.lowercased()
        guard ["png", "svg", "pdf"].contains(format) else {
            throw ToolFailure("“\(o.format)” isn't a format Barcode Maker saves.", suggestion: "Use png, svg or pdf.")
        }
        guard (1...40).contains(o.moduleWidth) else { throw ToolFailure("The bar width must be between 1 and 40 pixels.") }
        guard (20...4_000).contains(o.height) else { throw ToolFailure("The height must be between 20 and 4000 pixels.") }
        guard let foreground = ImageToolSupport.color(from: o.foreground) else {
            throw ToolFailure("“\(o.foreground)” isn't a colour.", suggestion: "Use a colour like #000000.")
        }
        let background: CGColor?
        if o.transparentBackground {
            background = nil
        } else {
            guard let bg = ImageToolSupport.color(from: o.background) else {
                throw ToolFailure("“\(o.background)” isn't a colour.", suggestion: "Use a colour like #FFFFFF, or turn on a transparent background.")
            }
            background = bg
        }

        guard let data = try? Data(contentsOf: input) else { throw ToolFailure.unreadable(input) }
        guard let text = CSV.decode(data)?.text else {
            throw ToolFailure("“\(input.lastPathComponent)” isn't text.", suggestion: "Save the list as plain text (UTF-8).")
        }
        let baseName = input.deletingPathExtension().lastPathComponent
        let entries = try Barcode.entries(in: text, fileExtension: ext, onePerLine: o.onePerLine || !symbology.isTwoDimensional,
                                          baseName: baseName)
        guard !entries.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” is empty, so there's nothing to make a barcode of.") }

        var files: [ProducedFile] = []
        var problems: [String] = []
        let fg = QRCodeMakerTool.hex(foreground), bg = background.map(QRCodeMakerTool.hex)
        for (i, entry) in entries.enumerated() {
            try Task.checkCancellation()
            let name = entry.name + " " + symbology.name
            let url = job.scratchFile(ext: format)
            do {
                if symbology.isTwoDimensional {
                    let matrix = try Self.matrix(for: entry.payload, symbology: symbology)
                    switch format {
                    case "svg":
                        try Self.write(matrix.svg(margin: symbology.quietZone, module: Double(o.moduleWidth), foreground: fg, background: bg), to: url)
                    case "pdf":
                        try Self.pdf(matrix: matrix, module: o.moduleWidth, margin: symbology.quietZone, foreground: foreground,
                                     background: background, to: url)
                    default:
                        let image = try Self.image(matrix: matrix, module: o.moduleWidth, margin: symbology.quietZone,
                                                   foreground: foreground, background: background)
                        try ImageIOSupport.write(image, to: url, format: .png)
                    }
                } else {
                    let symbol = try Barcode.encode(entry.payload, as: symbology, code39CheckDigit: o.checkDigit)
                    switch format {
                    case "svg":
                        try Self.write(Barcode.svg(symbol, moduleWidth: Double(o.moduleWidth), height: Double(o.height),
                                                   quietZone: symbology.quietZone, foreground: fg, background: bg, showText: o.showText), to: url)
                    case "pdf":
                        try Self.pdf(symbol: symbol, module: o.moduleWidth, height: o.height, showText: o.showText,
                                     foreground: foreground, background: background, to: url)
                    default:
                        let image = try Self.image(symbol: symbol, module: o.moduleWidth, height: o.height, showText: o.showText,
                                                   foreground: foreground, background: background)
                        try ImageIOSupport.write(image, to: url, format: .png)
                    }
                }
                files.append(ProducedFile(url: url, preferredName: OutputNaming.sanitize(name) + "." + format))
            } catch let error as Barcode.Error {
                let why: String
                switch error {
                case .empty: why = "it's empty"
                case .invalid(let message): why = message
                }
                if entries.count == 1 {
                    throw ToolFailure("Couldn't make a \(symbology.name) barcode: \(why)", suggestion: Self.suggestion(for: symbology))
                }
                problems.append("Skipped “\(String(entry.payload.prefix(30)))”: \(why)")
            }
            job.progress(Double(i + 1) / Double(entries.count))
        }
        guard !files.isEmpty else {
            throw ToolFailure("None of the \(entries.count) codes could be made as \(symbology.name).",
                              suggestion: problems.first.map { $0 + " " + Self.suggestion(for: symbology) } ?? Self.suggestion(for: symbology))
        }
        var notes: [String] = []
        if files.count > 1 { notes.append("Made \(files.count) \(symbology.name) barcodes.") }
        notes += problems.prefix(10)
        if problems.count > 10 { notes.append("…and \(problems.count - 10) more skipped.") }
        if let background, QRCodeMakerTool.luminance(foreground) > QRCodeMakerTool.luminance(background) {
            notes.append("Light bars on a dark background don't scan with most scanners. Dark on light is safest.")
        }
        let copied = entries.count == 1 ? entries[0].payload : nil
        return ToolProduct(files: files, notes: notes, text: copied,
                           detail: "\(symbology.name) · \(format.uppercased())" + (symbology.isTwoDimensional ? " · Core Image" : ""))
    }

    static func suggestion(for symbology: Barcode.Symbology) -> String {
        switch symbology {
        case .ean13: return "EAN-13 needs 12 digits (the check digit is added) or 13 with a correct check digit."
        case .upca: return "UPC-A needs 11 digits (the check digit is added) or 12 with a correct check digit."
        case .ean8: return "EAN-8 needs 7 digits (the check digit is added) or 8 with a correct check digit."
        case .code39: return "Code 39 takes capital letters, digits, spaces and - . $ / + %. Code 128 takes any plain text."
        case .code128: return "Code 128 takes plain text (letters, digits and punctuation, no accents or emoji)."
        case .pdf417, .aztec: return "Shorten the text, or use a QR code for long text."
        }
    }

    static func write(_ text: String, to url: URL) throws {
        do { try Data(text.utf8).write(to: url) } catch { throw ToolFailure("Couldn't save the barcode file.") }
    }

    // MARK: Two-dimensional codes

    static func matrix(for payload: String, symbology: Barcode.Symbology) throws -> BarcodeMatrix {
        let name = symbology == .pdf417 ? "CIPDF417BarcodeGenerator" : "CIAztecCodeGenerator"
        guard let filter = CIFilter(name: name) else {
            throw ToolFailure("This Mac can't make \(symbology.name) codes right now.", suggestion: "Restart FileCaddy and try again.")
        }
        guard let message = payload.data(using: .isoLatin1) ?? payload.data(using: .utf8), message.count <= 1_800 else {
            throw Barcode.Error.invalid("it's too long for one \(symbology.name) code")
        }
        filter.setValue(message, forKey: "inputMessage")
        guard let output = filter.outputImage, !output.extent.isInfinite, !output.extent.isEmpty else {
            throw Barcode.Error.invalid("Core Image couldn't make a \(symbology.name) code of it (it may be too long)")
        }
        let extent = output.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        guard let cg = context.createCGImage(output, from: extent),
              let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = bitmap.data else {
            throw ToolFailure("Couldn't draw the \(symbology.name) code.")
        }
        bitmap.interpolationQuality = .none
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: w, height: h))
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = data.bindMemory(to: UInt8.self, capacity: bitmap.bytesPerRow * h)
        var dark = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w { dark[y * w + x] = bytes[y * bitmap.bytesPerRow + x] < 128 }
        }
        guard let matrix = BarcodeMatrix.trimmed(dark: dark, width: w, height: h) else {
            throw ToolFailure("Couldn't read back the \(symbology.name) code Core Image made.")
        }
        return matrix
    }

    static func context(width: Int, height: Int) throws -> CGContext {
        guard width * height <= 100_000_000,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ToolFailure("A \(width)×\(height) px barcode is too big.", suggestion: "Choose narrower bars.")
        }
        ctx.setShouldAntialias(false)
        ctx.interpolationQuality = .none
        return ctx
    }

    static func image(matrix m: BarcodeMatrix, module: Int, margin: Int, foreground: CGColor, background: CGColor?) throws -> CGImage {
        let w = (m.width + 2 * margin) * module, h = (m.height + 2 * margin) * module
        let ctx = try context(width: w, height: h)
        if let background { ctx.setFillColor(background); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
        ctx.setFillColor(foreground)
        for y in 0..<m.height {
            for x in 0..<m.width where m[x: x, y: y] {
                ctx.fill(CGRect(x: (x + margin) * module, y: h - (y + margin + 1) * module, width: module, height: module))
            }
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw the barcode.") }
        return image
    }

    static func pdf(matrix m: BarcodeMatrix, module: Int, margin: Int, foreground: CGColor, background: CGColor?, to url: URL) throws {
        let unit = CGFloat(module) * 0.24
        var box = CGRect(x: 0, y: 0, width: CGFloat(m.width + 2 * margin) * unit, height: CGFloat(m.height + 2 * margin) * unit)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create the PDF.") }
        ctx.beginPDFPage(nil)
        if let background { ctx.setFillColor(background); ctx.fill(box) }
        ctx.setFillColor(foreground)
        for y in 0..<m.height {
            var x = 0
            while x < m.width {
                guard m[x: x, y: y] else { x += 1; continue }
                var end = x
                while end < m.width, m[x: end, y: y] { end += 1 }
                ctx.fill(CGRect(x: CGFloat(x + margin) * unit, y: box.height - CGFloat(y + margin + 1) * unit,
                                width: CGFloat(end - x) * unit, height: unit))
                x = end
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
    }

    // MARK: One-dimensional codes

    /// Text height under the bars, for a module width.
    static func fontSize(module: CGFloat) -> CGFloat { max(8, module * 9) }

    static func image(symbol: Barcode.Symbol, module: Int, height: Int, showText: Bool, foreground: CGColor, background: CGColor?) throws -> CGImage {
        let quiet = symbol.symbology.quietZone
        let w = (symbol.modules.count + 2 * quiet) * module
        let size = fontSize(module: CGFloat(module))
        let band = showText ? Int((size * 1.4).rounded(.up)) : 0
        let h = height + band
        let ctx = try context(width: w, height: h)
        if let background { ctx.setFillColor(background); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h)) }
        ctx.setFillColor(foreground)
        drawBars(symbol.modules, in: ctx, left: CGFloat(quiet * module), bottom: CGFloat(band), unit: CGFloat(module), height: CGFloat(height))
        if showText {
            ctx.setShouldAntialias(true)
            drawCentredText(symbol.text, in: ctx, centreX: CGFloat(w) / 2, baseline: CGFloat(band) - size * 1.05, size: size, color: foreground)
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw the barcode.") }
        return image
    }

    static func pdf(symbol: Barcode.Symbol, module: Int, height: Int, showText: Bool, foreground: CGColor, background: CGColor?, to url: URL) throws {
        let unit = CGFloat(module) * 0.24
        let quiet = symbol.symbology.quietZone
        let size = fontSize(module: unit)
        let band = showText ? size * 1.4 : 0
        var box = CGRect(x: 0, y: 0, width: CGFloat(symbol.modules.count + 2 * quiet) * unit, height: CGFloat(height) * 0.24 + band)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ToolFailure("Couldn't create the PDF.") }
        ctx.beginPDFPage(nil)
        if let background { ctx.setFillColor(background); ctx.fill(box) }
        ctx.setFillColor(foreground)
        drawBars(symbol.modules, in: ctx, left: CGFloat(quiet) * unit, bottom: band, unit: unit, height: CGFloat(height) * 0.24)
        if showText {
            drawCentredText(symbol.text, in: ctx, centreX: box.width / 2, baseline: band - size * 1.05, size: size, color: foreground)
        }
        ctx.endPDFPage()
        ctx.closePDF()
    }

    /// Fills each run of dark modules as one rectangle.
    static func drawBars(_ modules: [Bool], in ctx: CGContext, left: CGFloat, bottom: CGFloat, unit: CGFloat, height: CGFloat) {
        var i = 0
        while i < modules.count {
            guard modules[i] else { i += 1; continue }
            var j = i
            while j < modules.count, modules[j] { j += 1 }
            ctx.fill(CGRect(x: left + CGFloat(i) * unit, y: bottom, width: CGFloat(j - i) * unit, height: height))
            i = j
        }
    }

    static func drawCentredText(_ text: String, in ctx: CGContext, centreX: CGFloat, baseline: CGFloat, size: CGFloat, color: CGColor) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs) as CFAttributedString)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: centreX - width / 2, y: max(1, baseline + size * 0.25))
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
