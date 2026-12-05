import CoreGraphics
import CoreImage
import Foundation
import FitCore

/// QR Code Maker: a QR code (Core Image's generator) for each link, text, Wi-Fi network or
/// contact, as a crisp PNG drawn module by module and/or an SVG built from the same modules.
/// Takes the codes typed in the app (saved as small files, see `WebLinks.makeTypedFile`), or lists:
/// a .txt (one per line), a .csv or .tsv (one per row, see `QRContent.entries(inTable:)`), a
/// contacts .vcf (one per contact), or a .webloc/.url link.
public struct QRCodeMakerTool: FileTool {
    public struct Options: ToolOptions {
        /// "png", "svg" or "both".
        public var format: String = "png"
        /// PNG width and height in pixels.
        public var size: Int = 1024
        /// "L", "M", "Q" or "H": how much of the code can be damaged or covered and still scan.
        public var errorCorrection: String = "M"
        /// Light border around the code, in modules. Scanners want 4.
        public var margin: Int = 4
        public var foreground: String = "#000000"
        public var background: String = "#FFFFFF"
        public var transparentBackground: Bool = false
        /// Text files: one code per line, or the whole file as one code.
        public var onePerLine: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var svg = Options(); svg.format = "svg"
            var both = Options(); both.format = "both"; both.errorCorrection = "Q"
            var small = Options(); small.size = 512
            var logo = Options(); logo.errorCorrection = "H"
            return [
                ToolPreset("PNG", detail: "1024 px, for screens and documents", Options()),
                ToolPreset("SVG", detail: "Sharp at any size, for print", svg),
                ToolPreset("Print", detail: "PNG and SVG, sturdier code", both),
                ToolPreset("Small PNG", detail: "512 px, for emails and chats", small),
                ToolPreset("Room for a logo", detail: "Highest error correction", logo),
            ]
        }
    }

    /// Files a list can come in.
    static let extensions: Set<String> = ["txt", "text", "csv", "tsv", "vcf", "vcard", "webloc", "url", QRContent.typedExtension]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "qr-code-maker",
        name: "QR Code Maker",
        summary: "Make QR codes for links, text, Wi-Fi and contacts as PNG or SVG, one at a time or from a list.",
        categories: [.images, .files],
        accepts: [.other],
        keywords: ["qr", "qr code", "qrcode", "code", "wifi", "wi-fi", "vcard", "contact", "link", "url", "generator", "make"],
        pickerRank: 75
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't a list of codes. QR Code Maker reads .txt, .csv, .vcf and link files.")
        }
        let format = o.format.lowercased()
        guard ["png", "svg", "both"].contains(format) else {
            throw ToolFailure("“\(o.format)” isn't a format QR Code Maker saves.", suggestion: "Use png, svg or both.")
        }
        let level = o.errorCorrection.uppercased()
        guard ["L", "M", "Q", "H"].contains(level) else {
            throw ToolFailure("“\(o.errorCorrection)” isn't an error correction level.", suggestion: "Use L, M, Q or H.")
        }
        guard (64...4_096).contains(o.size) else { throw ToolFailure("The size must be between 64 and 4096 pixels.") }
        guard (0...16).contains(o.margin) else { throw ToolFailure("The border must be between 0 and 16 squares.") }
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

        let baseName = input.deletingPathExtension().lastPathComponent
        let entries: [QRContent.Entry]
        if WebLinks.isLinkFile(input) {
            let url = try WebLinks.address(inFile: input, schemes: ["http", "https", "mailto", "tel", "sms", "facetime"])
            entries = [QRContent.Entry(payload: url.absoluteString, name: baseName)]
        } else {
            guard let data = try? Data(contentsOf: input) else { throw ToolFailure.unreadable(input) }
            guard let text = CSV.decode(data)?.text else {
                throw ToolFailure("“\(input.lastPathComponent)” isn't text.", suggestion: "Save the list as plain text (UTF-8).")
            }
            entries = try QRContent.entries(in: text, fileExtension: ext, onePerLine: o.onePerLine, baseName: baseName)
        }
        guard !entries.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” is empty, so there's nothing to make a code of.") }

        var files: [ProducedFile] = []
        var modules = 0
        for (i, entry) in entries.enumerated() {
            try Task.checkCancellation()
            let matrix = try Self.matrix(for: entry.payload, level: level)
            modules = matrix.size
            let name = entry.name + " QR"
            if format != "svg" {
                let image = try Self.image(matrix, size: o.size, margin: o.margin, foreground: foreground, background: background)
                let url = job.scratchFile(ext: "png")
                try ImageIOSupport.write(image, to: url, format: .png)
                files.append(ProducedFile(url: url, preferredName: name + ".png"))
            }
            if format != "png" {
                let svg = matrix.svg(margin: o.margin, foreground: Self.hex(foreground),
                                     background: background.map(Self.hex), pixels: o.size)
                let url = job.scratchFile(ext: "svg")
                do { try Data(svg.utf8).write(to: url) } catch { throw ToolFailure("Couldn't write the SVG file.") }
                files.append(ProducedFile(url: url, preferredName: name + ".svg"))
            }
            job.progress(Double(i + 1) / Double(entries.count))
        }

        var notes: [String] = []
        if entries.count > 1 { notes.append("Made \(entries.count) QR codes.") }
        if o.size < (modules + 2 * o.margin) * 3 && format != "svg" {
            notes.append("At \(o.size) px each square is under 3 pixels; choose a larger size if it's hard to scan.")
        }
        if let background {
            let fg = Self.luminance(foreground), bg = Self.luminance(background)
            if fg > bg {
                notes.append("Light codes on a dark background don't scan in every app. Dark on light is safest.")
            } else if bg - fg < 0.4 {
                notes.append("These colours are close together, so some phones may not read the code.")
            }
        }
        let text = entries.count == 1 ? entries[0].payload : nil
        return ToolProduct(files: files, notes: notes, text: text,
                           detail: "\(entries.count) code\(entries.count == 1 ? "" : "s") · \(modules)×\(modules) squares · error correction \(level)")
    }

    // MARK: Drawing

    /// The code's modules from Core Image's generator (one pixel per module).
    static func matrix(for payload: String, level: String) throws -> QRMatrix {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            throw ToolFailure("This Mac can't make QR codes right now.", suggestion: "Restart FileCaddy and try again.")
        }
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue(level, forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage, !output.extent.isInfinite, !output.extent.isEmpty else {
            throw ToolFailure("“\(String(payload.prefix(40)))” is too long for a QR code at this error correction level.",
                              suggestion: "Choose a lower error correction, or shorten it.")
        }
        let extent = output.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        guard let cg = context.createCGImage(output, from: extent),
              let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = bitmap.data else {
            throw ToolFailure("Couldn't draw the QR code.")
        }
        bitmap.interpolationQuality = .none
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: w, height: h))
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Bitmap memory starts with the top row.
        let bytes = data.bindMemory(to: UInt8.self, capacity: bitmap.bytesPerRow * h)
        var dark = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w { dark[y * w + x] = bytes[y * bitmap.bytesPerRow + x] < 128 }
        }
        guard let matrix = QRMatrix.trimmed(dark: dark, width: w, height: h) else {
            throw ToolFailure("Couldn't read back the QR code Core Image made.", suggestion: "Please send us this message.")
        }
        return matrix
    }

    /// A `size`-pixel square image, each module filled exactly (no smoothing), so it stays crisp.
    static func image(_ m: QRMatrix, size requested: Int, margin: Int, foreground: CGColor, background: CGColor?) throws -> CGImage {
        let total = m.size + 2 * margin
        let size = max(requested, total)
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ToolFailure("Not enough memory for a \(size) px QR code.")
        }
        ctx.setShouldAntialias(false)
        ctx.setAllowsAntialiasing(false)
        if let background {
            ctx.setFillColor(background)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        let edges = (0...total).map { Int((Double($0) * Double(size) / Double(total)).rounded()) }
        ctx.setFillColor(foreground)
        for y in 0..<m.size {
            let top = edges[y + margin], bottom = edges[y + margin + 1]
            for x in 0..<m.size where m[x: x, y: y] {
                let left = edges[x + margin], right = edges[x + margin + 1]
                ctx.fill(CGRect(x: left, y: size - bottom, width: right - left, height: bottom - top))
            }
        }
        guard let image = ctx.makeImage() else { throw ToolFailure("Couldn't draw the QR code.") }
        return image
    }

    static func hex(_ color: CGColor) -> String {
        let c = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? color.components ?? [0, 0, 0]
        let rgb = c.count >= 3 ? Array(c.prefix(3)) : [c[0], c[0], c[0]]
        return "#" + rgb.map { String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded())) }.joined()
    }

    static func luminance(_ color: CGColor) -> Double {
        let c = color.components ?? [0, 0, 0]
        let rgb = c.count >= 3 ? Array(c.prefix(3)) : [c[0], c[0], c[0]]
        return 0.2126 * Double(rgb[0]) + 0.7152 * Double(rgb[1]) + 0.0722 * Double(rgb[2])
    }
}
