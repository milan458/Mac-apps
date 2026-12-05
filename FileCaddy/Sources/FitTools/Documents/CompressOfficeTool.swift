import CoreGraphics
import Foundation
import FitCore
import ImageIO
import UniformTypeIdentifiers

/// Compress PowerPoint & Word: a .pptx, .docx or .xlsx file is a ZIP of XML and pictures, and the
/// pictures are nearly always what makes it big. Each picture is scaled down to a sensible size
/// and saved again as JPEG with ImageIO; opaque PNG screenshots become JPEGs too (in Office files,
/// where the package is told about the new name). Everything else is copied across byte for byte,
/// so text, slides, animations and formulas are untouched. The ZIP code is `PackageZip` in FitCore.
public struct CompressOfficeTool: FileTool {
    public struct Options: ToolOptions {
        /// JPEG quality, 0.3...0.95.
        public var quality: Double = 0.75
        /// Longest side in pixels for pictures; 0 keeps their size.
        public var maxSize: Int = 1920
        /// Save opaque PNG, TIFF and BMP pictures as JPEG when that's much smaller.
        public var convertPNG: Bool = true

        public init() {}

        public static var presets: [ToolPreset<CompressOfficeTool.Options>] {
            var email = Options(); email.maxSize = 1600; email.quality = 0.65
            var high = Options(); high.maxSize = 2560; high.quality = 0.85
            var smallest = Options(); smallest.maxSize = 1280; smallest.quality = 0.55
            return [
                ToolPreset("Balanced", detail: "Pictures up to 1920 px", Options()),
                ToolPreset("Email", detail: "Pictures up to 1600 px", email),
                ToolPreset("High quality", detail: "Pictures up to 2560 px", high),
                ToolPreset("Smallest", detail: "Pictures up to 1280 px", smallest),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "compress-office",
        name: "Compress PowerPoint & Word",
        summary: "Shrink big PowerPoint, Word and Excel files by making the pictures inside them smaller.",
        categories: [.files],
        accepts: [.other],
        outputMustBeSmaller: true,
        keywords: ["pptx", "docx", "xlsx", "powerpoint", "word", "excel", "keynote", "slides", "deck", "presentation", "shrink",
                   "reduce", "email", "too big", "odp", "odt", "office"],
        pickerRank: 30,
        maxParallel: 2
    )

    public init() {}

    static let inputExtensions = OfficePackage.officeExtensions.union(OfficePackage.openDocumentExtensions)

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let name = input.lastPathComponent
        guard Self.inputExtensions.contains(input.pathExtension.lowercased()) else {
            throw ToolSkip("Compress PowerPoint & Word takes .pptx, .docx and .xlsx files (and OpenDocument ones), not “\(name)”.")
        }
        let opts = job.options
        let quality = min(max(opts.quality, 0.3), 0.95)
        let maxSize = opts.maxSize <= 0 ? 0 : max(opts.maxSize, 320)

        if let head = try? FileHandle(forReadingFrom: input), let first = try? head.read(upToCount: 4) {
            try? head.close()
            if Array(first) == [0xD0, 0xCF, 0x11, 0xE0] {
                throw ToolFailure("“\(name)” is password-protected or in an old Office format.",
                                  suggestion: "Remove the password, or save it as .pptx or .docx in PowerPoint or Word, then try again.")
            }
        }
        let zip: PackageZipReader
        do { zip = try PackageZipReader(url: input) } catch let e as PackageZipError { throw e.failure(for: name) }
        guard let kind = OfficePackage.kind(of: zip) else {
            throw ToolFailure("“\(name)” isn't a PowerPoint, Word or Excel file inside.",
                              suggestion: "Check it opens in PowerPoint, Word, Keynote or Pages.")
        }
        let pictures = zip.entries.filter { !$0.isDirectory && OfficePackage.isPicture($0.name, kind: kind) }
        guard !pictures.isEmpty else { throw ToolSkip("No pictures inside to shrink.") }
        job.progress(0.05)

        // Shrink each picture in memory; keep only the ones that got meaningfully smaller.
        var replaced: [String: (name: String, data: Data)] = [:]
        let existing = Set(zip.entries.map { $0.name.lowercased() })
        var claimed = Set<String>()
        var saved = 0
        var converted = 0
        for (i, entry) in pictures.enumerated() {
            try Task.checkCancellation()
            job.progress(0.05 + 0.85 * Double(i) / Double(pictures.count))
            guard let original = try? zip.data(for: entry) else { continue }
            let allowRename = opts.convertPNG && kind == .officeOpenXML
            guard let result = Self.shrink(original, name: entry.name, quality: quality, maxSize: maxSize,
                                           allowJPEGFromOpaque: allowRename) else { continue }
            var newName = entry.name
            if result.isJPEG && !Self.isJPEGName(entry.name) {
                let candidate = (entry.name as NSString).deletingPathExtension + ".jpeg"
                // Never clash with another part, and only convert when it's worth it (under half the size).
                guard !existing.contains(candidate.lowercased()), !claimed.contains(candidate.lowercased()),
                      result.data.count * 2 < original.count else { continue }
                newName = candidate
                converted += 1
            }
            guard result.data.count * 100 <= original.count * 95 else { continue }
            claimed.insert(newName.lowercased())
            replaced[entry.name] = (newName, result.data)
            saved += original.count - result.data.count
        }
        guard !replaced.isEmpty else { throw ToolSkip("The pictures inside are already as small as these settings make them.") }

        // Write the new package: same entries in the same order.
        let renames = replaced.reduce(into: [String: String]()) { map, item in
            if item.key != item.value.name { map[item.key] = item.value.name }
        }
        var writer = PackageZipWriter()
        do {
            for entry in zip.entries {
                if let new = replaced[entry.name] {
                    // Pictures are already compressed: store them.
                    try writer.add(new.name, data: new.data, compress: false, date: Self.date(entry))
                } else if !renames.isEmpty && (entry.name.hasSuffix(".rels") || entry.name == "[Content_Types].xml"),
                          let data = try zip.data(named: entry.name), let xml = String(data: data, encoding: .utf8) {
                    let fixed = entry.name == "[Content_Types].xml"
                        ? OfficePackage.rewriteContentTypes(xml, renames: renames)
                        : OfficePackage.rewriteRelationships(xml, path: entry.name, renames: renames)
                    if fixed == xml {
                        try writer.copy(entry, from: zip)
                    } else {
                        try writer.add(entry.name, data: Data(fixed.utf8), compress: true, date: Self.date(entry))
                    }
                } else {
                    try writer.copy(entry, from: zip)
                }
            }
        } catch let e as PackageZipError {
            throw e.failure(for: name)
        }
        let out = job.output(for: input, suffix: "-compressed")
        try DocumentSupport.write(writer.finish(), to: out)
        job.progress(0.98)

        var notes = ["Made \(DocumentSupport.plural(replaced.count, "picture")) of \(pictures.count) smaller, saving \(ByteCountFormatter.string(fromByteCount: Int64(saved), countStyle: .file))."]
        if converted > 0 { notes.append("Saved \(DocumentSupport.plural(converted, "screenshot or graphic")) as JPEG.") }
        if maxSize > 0 { notes.append("Pictures are now at most \(maxSize) pixels on their longest side.") }
        return ToolProduct(file: out, notes: notes, detail: "ImageIO · JPEG \(Int((quality * 100).rounded()))%")
    }

    static func isJPEGName(_ name: String) -> Bool {
        ["jpg", "jpeg", "jpe"].contains((name as NSString).pathExtension.lowercased())
    }

    /// The entry's date as a Date, so rewritten entries keep it.
    static func date(_ entry: PackageZipEntry) -> Date {
        var c = DateComponents()
        c.year = 1980 + Int(entry.dosDate >> 9)
        c.month = max(1, Int((entry.dosDate >> 5) & 0x0F))
        c.day = max(1, Int(entry.dosDate & 0x1F))
        c.hour = Int(entry.dosTime >> 11)
        c.minute = Int((entry.dosTime >> 5) & 0x3F)
        c.second = Int(entry.dosTime & 0x1F) * 2
        return Calendar(identifier: .gregorian).date(from: c) ?? Date()
    }

    /// A smaller version of one picture, or nil if it can't be read. JPEGs stay JPEG; PNG, TIFF
    /// and BMP stay in their format unless they are opaque and `allowJPEGFromOpaque` is set.
    static func shrink(_ data: Data, name: String, quality: Double, maxSize: Int, allowJPEGFromOpaque: Bool) -> (data: Data, isJPEG: Bool)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) >= 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, width > 0, height > 0 else { return nil }
        let longest = max(width, height)
        let target = maxSize > 0 ? min(longest, maxSize) : longest
        // Thumbnails apply the EXIF orientation, so the pixels come out upright.
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else { return nil }

        let wasJPEG = isJPEGName(name) || (CGImageSourceGetType(source) as String?) == UTType.jpeg.identifier
        let opaque = !hasTransparency(image)
        let makeJPEG = wasJPEG || (allowJPEGFromOpaque && opaque)
        let type: UTType
        if makeJPEG {
            type = .jpeg
        } else {
            switch (name as NSString).pathExtension.lowercased() {
            case "tif", "tiff": type = .tiff
            case "bmp": type = .bmp
            default: type = .png
            }
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, type.identifier as CFString, 1, nil) else { return nil }
        var options: [CFString: Any] = [:]
        if makeJPEG { options[kCGImageDestinationLossyCompressionQuality] = quality }
        if type == .tiff { options[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: 5] } // LZW
        // The colour profile travels with the image; other metadata (camera, location) is dropped.
        CGImageDestinationAddImage(dest, makeJPEG && !opaque ? flattened(image) ?? image : image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (out as Data, makeJPEG)
    }

    /// Whether any pixel is see-through (not just whether the format allows it).
    static func hasTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        // Check the alpha channel at a reduced size: a fully opaque picture with an alpha channel is common.
        let w = min(image.width, 512), h = min(image.height, 512)
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let buffer = ctx.data else { return true }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = buffer.bindMemory(to: UInt8.self, capacity: w * h)
        for i in 0..<(w * h) where bytes[i] < 250 { return true }
        return false
    }

    /// A JPEG source that had (barely any) transparency, drawn onto white.
    static func flattened(_ image: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}
