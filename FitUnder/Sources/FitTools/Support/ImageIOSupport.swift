import CoreGraphics
import Foundation
import FitCore
import ImageIO
import UniformTypeIdentifiers

/// Formats the image tools can write. Availability is checked at runtime against ImageIO,
/// so an unsupported format fails with a clear message instead of silently.
public enum ImageFormat: String, Codable, Sendable, CaseIterable {
    case jpeg, png, heic, webp, tiff, gif

    public var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        case .webp: return .webP
        case .tiff: return .tiff
        case .gif: return .gif
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        case .webp: return "webp"
        case .tiff: return "tiff"
        case .gif: return "gif"
        }
    }

    public var title: String {
        switch self {
        case .jpeg: return "JPG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .webp: return "WebP"
        case .tiff: return "TIFF"
        case .gif: return "GIF"
        }
    }

    /// Lossy formats where a 0…1 quality applies.
    public var isLossy: Bool { self == .jpeg || self == .heic || self == .webp }
    public var supportsAlpha: Bool { self != .jpeg }

    /// Whether this Mac's ImageIO can encode the format (WebP and HEIC vary by OS/hardware).
    public var canWrite: Bool {
        let ids = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return ids.contains(utType.identifier)
    }

    public static func of(_ url: URL) -> ImageFormat? {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg", "jpe": return .jpeg
        case "png": return .png
        case "heic", "heif", "hif": return .heic
        case "webp": return .webp
        case "tif", "tiff": return .tiff
        case "gif": return .gif
        default: return nil
        }
    }
}

/// What to do with EXIF/GPS/IPTC when writing an image.
public enum MetadataPolicy: String, Codable, Sendable, CaseIterable {
    case keep
    case stripLocation
    case stripAll
}

/// An image decoded upright (EXIF orientation applied) with its original metadata.
public struct LoadedImage {
    public let image: CGImage
    /// Source properties (EXIF, GPS, TIFF, IPTC…) as read from the file.
    public let properties: [CFString: Any]
    public let format: ImageFormat?
    public var width: Int { image.width }
    public var height: Int { image.height }
    public var hasAlpha: Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: return true
        }
    }
}

public enum ImageIOSupport {
    /// Decodes the first frame upright. `maxPixelSize` downsamples during decode (fast, low memory).
    public static func load(_ url: URL, maxPixelSize: Int? = nil) throws -> LoadedImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { throw ToolFailure.unreadable(url) }
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let fullSize = max(w, h) > 0 ? max(w, h) : 16_384
        let target = min(maxPixelSize ?? fullSize, fullSize)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, target),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else {
            throw ToolFailure("Couldn't decode “\(url.lastPathComponent)”.", suggestion: "The image may be damaged or in a format macOS can't read.")
        }
        return LoadedImage(image: image, properties: props, format: ImageFormat.of(url))
    }

    /// Source properties without decoding pixels.
    public static func properties(_ url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        return (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
    }

    /// Pixel size without decoding.
    public static func pixelSize(_ url: URL) -> (width: Int, height: Int)? {
        let p = properties(url)
        guard let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue else { return nil }
        let o = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return o >= 5 ? (h, w) : (w, h)
    }

    /// Metadata to write, given the source properties and a policy. Orientation is always reset
    /// to "up" because loaded images are already upright, and stale pixel dimensions are dropped.
    public static func metadata(from source: [CFString: Any], policy: MetadataPolicy) -> [CFString: Any] {
        var out: [CFString: Any] = [kCGImagePropertyOrientation: 1]
        guard policy != .stripAll else { return out }
        for key in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary,
                    kCGImagePropertyGPSDictionary, kCGImagePropertyExifAuxDictionary] {
            guard var dict = source[key] as? [CFString: Any] else { continue }
            if key == kCGImagePropertyGPSDictionary && policy == .stripLocation { continue }
            if key == kCGImagePropertyTIFFDictionary { dict[kCGImagePropertyTIFFOrientation] = 1 }
            if key == kCGImagePropertyExifDictionary {
                dict.removeValue(forKey: kCGImagePropertyExifPixelXDimension)
                dict.removeValue(forKey: kCGImagePropertyExifPixelYDimension)
                dict.removeValue(forKey: kCGImagePropertyExifSubjectLocation)
            }
            out[key] = dict
        }
        for key in [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
            if let v = source[key] { out[key] = v }
        }
        return out
    }

    /// Encodes `image` to `url`. JPEG output is flattened onto `background` (white by default)
    /// because JPEG has no transparency.
    public static func write(_ image: CGImage, to url: URL, format: ImageFormat, quality: Double? = nil,
                             metadata: [CFString: Any] = [:], background: CGColor? = nil) throws {
        guard format.canWrite else {
            throw ToolFailure("This Mac can't save \(format.title) images.",
                              suggestion: format == .webp ? "WebP export needs a newer macOS; choose PNG or JPG for now." : "Choose another format.")
        }
        var img = image
        if !format.supportsAlpha {
            img = flatten(image, onto: background ?? CGColor(red: 1, green: 1, blue: 1, alpha: 1)) ?? image
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, format.utType.identifier as CFString, 1, nil) else {
            throw ToolFailure("Couldn't create “\(url.lastPathComponent)”.")
        }
        var props = metadata
        if format.isLossy, let q = quality {
            props[kCGImageDestinationLossyCompressionQuality] = min(max(q, 0), 1)
        }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ToolFailure("Couldn't encode the image as \(format.title).")
        }
    }

    /// High-quality resample so the image fits within `maxWidth`×`maxHeight` (aspect kept, never upscaled).
    public static func resized(_ image: CGImage, maxWidth: Int, maxHeight: Int) -> CGImage {
        let scale = min(Double(maxWidth) / Double(image.width), Double(maxHeight) / Double(image.height), 1)
        guard scale < 1 else { return image }
        return resized(image, width: max(1, Int((Double(image.width) * scale).rounded())),
                       height: max(1, Int((Double(image.height) * scale).rounded()))) ?? image
    }

    /// High-quality resample to an exact size (may upscale; may distort if the aspect differs).
    public static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = bitmapContext(width: width, height: height, like: image) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// Draws the image over a solid colour, removing transparency.
    public static func flatten(_ image: CGImage, onto color: CGColor) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(color)
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    /// An 8-bit RGBA context in the image's colour space when that's RGB, else sRGB.
    public static func bitmapContext(width: Int, height: Int, like image: CGImage? = nil) -> CGContext? {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        if let s = image?.colorSpace, s.model == .rgb,
           let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                               space: s, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            return ctx
        }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Capture date from EXIF (DateTimeOriginal), used by Batch Rename's {date} token.
    public static func captureDate(_ url: URL) -> Date? {
        guard FileKind.of(url) == .image else { return nil }
        let props = properties(url)
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard let raw = (exif?[kCGImagePropertyExifDateTimeOriginal] ?? tiff?[kCGImagePropertyTIFFDateTime]) as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: raw)
    }
}
