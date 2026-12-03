import CoreGraphics
import CryptoKit
import Foundation
import FitCore
import ImageIO
import PDFKit

/// Extract Images from PDF: saves the photos and pictures embedded in a PDF as they are stored,
/// not page renders. JPEG images are copied byte for byte (no quality lost); others are decoded
/// at their native resolution and saved as PNG. Found by walking each page's image objects
/// (including ones inside reusable drawings), so an image used on many pages is saved once.
/// Inline images and image masks are not extracted.
public struct ExtractPDFImagesTool: FileTool {
    public struct Options: ToolOptions {
        /// Skip images narrower or shorter than this, in pixels (icons, lines, spacers).
        public var minSize: Int = 50
        /// "original" keeps JPEGs as they are and saves the rest as PNG; "png" saves everything as PNG.
        public var format: String = "original"
        /// Pages to take images from ("all", "1-3, 7").
        public var pages: String = "all"
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<ExtractPDFImagesTool.Options>] {
            var everything = Options(); everything.minSize = 1
            var png = Options(); png.format = "png"
            var big = Options(); big.minSize = 400
            return [
                ToolPreset("Photos and pictures", detail: "Skips tiny icons", Options()),
                ToolPreset("Every image", detail: "Even the tiny ones", everything),
                ToolPreset("Large photos only", detail: "400 px and up", big),
                ToolPreset("All as PNG", png),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "extract-pdf-images",
        name: "Extract Images from PDF",
        summary: "Save the original photos and pictures inside a PDF, at full quality.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["extract images", "pdf images", "get photos", "save pictures", "embedded images", "export images"],
        pickerRank: 40
    )

    public init() {}

    struct FoundImage {
        let stream: CGPDFStreamRef
        let resources: CGPDFDictionaryRef?
        let page: Int
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let format = opts.format.lowercased()
        guard format == "original" || format == "png" else {
            throw ToolFailure("“\(opts.format)” isn't a format.", suggestion: "Use original or png.")
        }
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let targets = Array(Set(try PageSelection.pages(opts.pages, pageCount: count))).sorted()
        let digits = max(2, String(count).count)

        return try withExtendedLifetime(doc) { () throws -> ToolProduct in
            var seenStreams = Set<OpaquePointer>()
            var seenData = Set<Data>()
            var files: [ProducedFile] = []
            var found = 0, small = 0, duplicates = 0, unreadable = 0, masks = 0
            var jpegs = 0, pngs = 0, others = 0

            for (i, number) in targets.enumerated() {
                try Task.checkCancellation()
                guard let page = doc.page(at: number - 1)?.pageRef, let resources = Self.resources(of: page) else { continue }
                var images: [FoundImage] = []
                var visitedForms = Set<OpaquePointer>()
                Self.collect(resources, page: number, into: &images, seen: &seenStreams, forms: &visitedForms, depth: 0)
                var k = 0
                for image in images {
                    guard let dict = CGPDFStreamGetDictionary(image.stream) else { continue }
                    if Self.bool(dict, "ImageMask") { masks += 1; continue }
                    found += 1
                    let w = Self.int(dict, "Width"), h = Self.int(dict, "Height")
                    if w < opts.minSize || h < opts.minSize { small += 1; continue }
                    guard let extracted = Self.extract(image, dict: dict, keepJPEG: format == "original") else {
                        unreadable += 1; continue
                    }
                    let fingerprint = Data(SHA256.hash(data: extracted.data))
                    guard seenData.insert(fingerprint).inserted else { duplicates += 1; continue }
                    k += 1
                    let n = String(number)
                    let suffix = "-page-" + String(repeating: "0", count: max(0, digits - n.count)) + n + "-image-\(k)"
                    let url = job.output(for: job.input, suffix: suffix, ext: extracted.ext)
                    do {
                        try extracted.data.write(to: url)
                    } catch {
                        throw ToolFailure("Couldn't save an image from page \(number).", suggestion: "Check your disk has free space.")
                    }
                    files.append(ProducedFile(url: url))
                    switch extracted.ext {
                    case "jpg": jpegs += 1
                    case "png": pngs += 1
                    default: others += 1
                    }
                }
                job.progress(Double(i + 1) / Double(targets.count))
            }

            guard !files.isEmpty else {
                if found == 0 {
                    throw ToolSkip("No embedded images in this PDF: its pages are text and drawings. PDF to Images saves whole pages instead.")
                }
                if small == found {
                    throw ToolSkip("All \(found) image\(found == 1 ? " is" : "s are") smaller than \(opts.minSize) px. Lower the minimum size to include \(found == 1 ? "it" : "them").")
                }
                throw ToolFailure("Couldn't read the images in this PDF; they use a format macOS can't decode.",
                                  suggestion: "Try PDF to Images to save whole pages instead.")
            }

            var kinds: [String] = []
            if jpegs > 0 { kinds.append("\(jpegs) JPG") }
            if pngs > 0 { kinds.append("\(pngs) PNG") }
            if others > 0 { kinds.append("\(others) JPEG 2000") }
            var notes = ["Saved \(files.count) image\(files.count == 1 ? "" : "s") at full size (\(kinds.joined(separator: ", ")))."]
            if small > 0 { notes.append("Skipped \(small) smaller than \(opts.minSize) px.") }
            if duplicates > 0 { notes.append("Skipped \(duplicates) repeat\(duplicates == 1 ? "" : "s") of the same image.") }
            if unreadable > 0 { notes.append("\(unreadable) image\(unreadable == 1 ? "" : "s") used a colour format that couldn't be read.") }
            return ToolProduct(files: files, notes: notes)
        }
    }

    // MARK: Finding image objects

    /// A page's resources, inherited from its parents when the page has none of its own.
    static func resources(of page: CGPDFPage) -> CGPDFDictionaryRef? {
        guard var dict = page.dictionary else { return nil }
        for _ in 0..<32 {
            var res: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dict, "Resources", &res), let res { return res }
            var parent: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(dict, "Parent", &parent), let parent else { return nil }
            dict = parent
        }
        return nil
    }

    /// A stream's address, for spotting repeats. Older SDKs import CGPDFStreamRef as OpaquePointer and
    /// newer ones as a typed pointer; both are one pointer wide.
    private static func identity(_ stream: CGPDFStreamRef) -> OpaquePointer {
        unsafeBitCast(stream, to: OpaquePointer.self)
    }

    /// Image XObjects in `resources`, and in the form XObjects it uses, in name order.
    static func collect(_ resources: CGPDFDictionaryRef, page: Int, into found: inout [FoundImage],
                        seen: inout Set<OpaquePointer>, forms: inout Set<OpaquePointer>, depth: Int) {
        var xobjects: CGPDFDictionaryRef?
        guard depth < 12, CGPDFDictionaryGetDictionary(resources, "XObject", &xobjects), let xobjects else { return }
        var entries: [(String, CGPDFStreamRef)] = []
        CGPDFDictionaryApplyBlock(xobjects, { key, object, _ in
            var stream: CGPDFStreamRef?
            if CGPDFObjectGetValue(object, .stream, &stream), let stream {
                entries.append((String(cString: key), stream))
            }
            return true
        }, nil)
        for (_, stream) in entries.sorted(by: { $0.0 < $1.0 }) {
            guard let dict = CGPDFStreamGetDictionary(stream) else { continue }
            switch name(dict, "Subtype") {
            case "Image":
                if seen.insert(identity(stream)).inserted { found.append(FoundImage(stream: stream, resources: resources, page: page)) }
            case "Form":
                guard forms.insert(identity(stream)).inserted else { continue }
                var formResources: CGPDFDictionaryRef?
                let inner = CGPDFDictionaryGetDictionary(dict, "Resources", &formResources) ? formResources : nil
                collect(inner ?? resources, page: page, into: &found, seen: &seen, forms: &forms, depth: depth + 1)
            default:
                continue
            }
        }
    }

    // MARK: Decoding

    struct Extracted {
        let data: Data
        let ext: String
    }

    /// The image's bytes ready to save: the JPEG as stored when possible, else a PNG.
    static func extract(_ image: FoundImage, dict: CGPDFDictionaryRef, keepJPEG: Bool) -> Extracted? {
        var softMask: CGPDFStreamRef?
        let hasSoftMask = CGPDFDictionaryGetStream(dict, "SMask", &softMask) && softMask != nil

        var format = CGPDFDataFormat.raw
        guard let cfData = CGPDFStreamCopyData(image.stream, &format) else { return nil }
        let data = cfData as Data
        if keepJPEG, !hasSoftMask, format != .raw, decodable(data) {
            return Extracted(data: data, ext: format == .jpegEncoded ? "jpg" : "jp2")
        }
        guard var cg = decode(data, format: format, dict: dict, resources: image.resources) else { return nil }
        if let softMask, let maskDict = CGPDFStreamGetDictionary(softMask) {
            var maskFormat = CGPDFDataFormat.raw
            if let maskData = CGPDFStreamCopyData(softMask, &maskFormat),
               let mask = decode(maskData as Data, format: maskFormat, dict: maskDict, resources: image.resources),
               let masked = applySoftMask(cg, mask: mask) {
                cg = masked
            }
        }
        guard let png = pngData(normalized(cg)) else { return nil }
        return Extracted(data: png, ext: "png")
    }

    static func decodable(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return false }
        return ((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0) > 0
    }

    /// A CGImage from an image stream's data: through ImageIO for JPEG and JPEG 2000, else from
    /// the raw samples using the stream's size, bit depth, colour space and Decode array.
    static func decode(_ data: Data, format: CGPDFDataFormat, dict: CGPDFDictionaryRef, resources: CGPDFDictionaryRef?) -> CGImage? {
        if format != .raw {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        let width = int(dict, "Width"), height = int(dict, "Height"), bpc = int(dict, "BitsPerComponent", default: 8)
        guard width > 0, height > 0, [1, 2, 4, 8, 16].contains(bpc) else { return nil }
        var csObject: CGPDFObjectRef?
        guard CGPDFDictionaryGetObject(dict, "ColorSpace", &csObject), let csObject,
              let space = colorSpace(csObject, resources: resources) else { return nil }
        let components = space.components
        let bitsPerPixel = bpc * components
        let bytesPerRow = (width * bitsPerPixel + 7) / 8
        guard data.count >= bytesPerRow * height, let provider = CGDataProvider(data: data as CFData) else { return nil }

        var decodeValues: [CGFloat] = []
        var decodeArray: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(dict, "Decode", &decodeArray), let decodeArray {
            for i in 0..<CGPDFArrayGetCount(decodeArray) {
                var value: CGPDFReal = 0
                if CGPDFArrayGetNumber(decodeArray, i, &value) { decodeValues.append(value) }
            }
        }
        var info = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)
        if bpc == 16 { info.insert(.byteOrder16Big) }
        func make(_ decode: UnsafePointer<CGFloat>?) -> CGImage? {
            CGImage(width: width, height: height, bitsPerComponent: bpc, bitsPerPixel: bitsPerPixel, bytesPerRow: bytesPerRow,
                    space: space.space, bitmapInfo: info, provider: provider, decode: decode,
                    shouldInterpolate: false, intent: .defaultIntent)
        }
        if decodeValues.count == components * 2 {
            return decodeValues.withUnsafeBufferPointer { make($0.baseAddress) }
        }
        return make(nil)
    }

    struct ImageSpace {
        let space: CGColorSpace
        let components: Int
    }

    /// The colour spaces images use in practice. Lab, Separation and DeviceN return nil.
    static func colorSpace(_ object: CGPDFObjectRef, resources: CGPDFDictionaryRef?, depth: Int = 0) -> ImageSpace? {
        guard depth < 6 else { return nil }
        var namePointer: UnsafePointer<Int8>?
        if CGPDFObjectGetValue(object, .name, &namePointer), let namePointer {
            let name = String(cString: namePointer)
            if let device = deviceSpace(name) { return device }
            // A named colour space defined in the page's resources.
            var spaces: CGPDFDictionaryRef?
            var named: CGPDFObjectRef?
            guard let resources, CGPDFDictionaryGetDictionary(resources, "ColorSpace", &spaces), let spaces,
                  CGPDFDictionaryGetObject(spaces, name, &named), let named else { return nil }
            return colorSpace(named, resources: resources, depth: depth + 1)
        }
        var array: CGPDFArrayRef?
        var familyPointer: UnsafePointer<Int8>?
        guard CGPDFObjectGetValue(object, .array, &array), let array,
              CGPDFArrayGetName(array, 0, &familyPointer), let familyPointer else { return nil }
        switch String(cString: familyPointer) {
        case "ICCBased":
            var stream: CGPDFStreamRef?
            guard CGPDFArrayGetStream(array, 1, &stream), let stream, let streamDict = CGPDFStreamGetDictionary(stream) else { return nil }
            let n = int(streamDict, "N")
            var format = CGPDFDataFormat.raw
            if let icc = CGPDFStreamCopyData(stream, &format), format == .raw,
               let space = CGColorSpace(iccData: icc), space.numberOfComponents == n {
                return ImageSpace(space: space, components: n)
            }
            return deviceSpace(n == 1 ? "DeviceGray" : n == 4 ? "DeviceCMYK" : n == 3 ? "DeviceRGB" : "")
        case "CalGray": return deviceSpace("DeviceGray")
        case "CalRGB": return deviceSpace("DeviceRGB")
        case "Indexed", "I":
            var baseObject: CGPDFObjectRef?
            var hival: CGPDFInteger = 0
            guard CGPDFArrayGetCount(array) >= 4, CGPDFArrayGetObject(array, 1, &baseObject), let baseObject,
                  let base = colorSpace(baseObject, resources: resources, depth: depth + 1),
                  CGPDFArrayGetInteger(array, 2, &hival), hival >= 0, hival <= 255 else { return nil }
            var table: Data?
            var string: CGPDFStringRef?
            var tableStream: CGPDFStreamRef?
            if CGPDFArrayGetString(array, 3, &string), let string, let bytes = CGPDFStringGetBytePtr(string) {
                table = Data(bytes: bytes, count: CGPDFStringGetLength(string))
            } else if CGPDFArrayGetStream(array, 3, &tableStream), let tableStream {
                var format = CGPDFDataFormat.raw
                table = CGPDFStreamCopyData(tableStream, &format) as Data?
            }
            let entries = Int(hival) + 1
            guard let table, table.count >= entries * base.components else { return nil }
            let space = table.withUnsafeBytes { raw -> CGColorSpace? in
                guard let pointer = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
                return CGColorSpace(indexedBaseSpace: base.space, last: Int(hival), colorTable: pointer)
            }
            return space.map { ImageSpace(space: $0, components: 1) }
        default:
            return nil
        }
    }

    static func deviceSpace(_ name: String) -> ImageSpace? {
        switch name {
        case "DeviceGray", "G", "CalGray": return ImageSpace(space: CGColorSpaceCreateDeviceGray(), components: 1)
        case "DeviceRGB", "RGB", "CalRGB": return ImageSpace(space: CGColorSpaceCreateDeviceRGB(), components: 3)
        case "DeviceCMYK", "CMYK": return ImageSpace(space: CGColorSpaceCreateDeviceCMYK(), components: 4)
        default: return nil
        }
    }

    /// Gray and RGB images at 8 or 16 bits are saved as they are; anything else (CMYK, indexed,
    /// 1-bit) is redrawn into 8-bit gray or sRGB so PNG can hold it.
    static func normalized(_ image: CGImage) -> CGImage {
        let model = image.colorSpace?.model
        let deep = image.bitsPerComponent == 8 || image.bitsPerComponent == 16
        if deep && (model == .rgb || model == .monochrome) { return image }
        let w = image.width, h = image.height
        let gray = model == .monochrome
        let space = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!
        let info = gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else {
            return image
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    /// Applies a PDF soft mask (gray: white = opaque) as the image's transparency.
    static func applySoftMask(_ image: CGImage, mask: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        guard let rgba = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let alpha = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let colourData = rgba.data, let alphaData = alpha.data else { return nil }
        rgba.draw(image, in: rect)
        alpha.interpolationQuality = .high
        alpha.draw(mask, in: rect)
        let p = colourData.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let m = alphaData.bindMemory(to: UInt8.self, capacity: w * h)
        for i in 0..<(w * h) {
            let a = UInt32(m[i])
            p[i * 4] = UInt8(UInt32(p[i * 4]) * a / 255)
            p[i * 4 + 1] = UInt8(UInt32(p[i * 4 + 1]) * a / 255)
            p[i * 4 + 2] = UInt8(UInt32(p[i * 4 + 2]) * a / 255)
            p[i * 4 + 3] = UInt8(a)
        }
        return rgba.makeImage()
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: Dictionary access

    static func name(_ dict: CGPDFDictionaryRef, _ key: String) -> String? {
        var value: UnsafePointer<Int8>?
        guard CGPDFDictionaryGetName(dict, key, &value), let value else { return nil }
        return String(cString: value)
    }

    static func int(_ dict: CGPDFDictionaryRef, _ key: String, default fallback: Int = 0) -> Int {
        var value: CGPDFInteger = 0
        return CGPDFDictionaryGetInteger(dict, key, &value) ? Int(value) : fallback
    }

    static func bool(_ dict: CGPDFDictionaryRef, _ key: String) -> Bool {
        var value: CGPDFBoolean = 0
        return CGPDFDictionaryGetBoolean(dict, key, &value) && value != 0
    }
}
