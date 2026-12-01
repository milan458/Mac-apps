import CoreGraphics
import Foundation
import FitCore

/// Small helpers shared by the image tools.
enum ImageToolSupport {
    /// The format to write when "keep the format" is asked: the input's own format if this Mac can
    /// write it (GIF excluded: re-encoding would drop animation), else PNG for images with
    /// transparency and JPG otherwise.
    static func keepFormat(for input: URL, hasAlpha: Bool) -> ImageFormat {
        if let f = ImageFormat.of(input), f != .gif, f.canWrite { return f }
        return hasAlpha ? .png : .jpeg
    }

    /// Keeps "photo.jpeg" as ".jpeg" when the format didn't change.
    static func fileExtension(for format: ImageFormat, input: URL) -> String {
        ImageFormat.of(input) == format ? input.pathExtension : format.fileExtension
    }

    /// Encodes an upright image at `scale` (≤ 1) and `quality` to `url`.
    static func encode(_ image: CGImage, scale: Double = 1, quality: Double?, format: ImageFormat,
                       metadata: [CFString: Any], background: CGColor? = nil, to url: URL) throws {
        var img = image
        if scale < 0.999 {
            let w = max(1, Int((Double(image.width) * scale).rounded()))
            let h = max(1, Int((Double(image.height) * scale).rounded()))
            guard let r = ImageIOSupport.resized(image, width: w, height: h) else {
                throw ToolFailure("Not enough memory to resize this image.")
            }
            img = r
        }
        try ImageIOSupport.write(img, to: url, format: format, quality: format.isLossy ? quality : nil,
                                 metadata: metadata, background: background)
    }

    /// Moves a scratch file to its final name in the work folder.
    static func finalize(_ scratch: URL, as final: URL) throws -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
        try fm.moveItem(at: scratch, to: final)
        return final
    }

    /// "white", "black", "#RGB", "#RRGGBB" → colour in sRGB (so "#FF0000" comes out as exactly
    /// that in an sRGB image). nil for "transparent" or anything unreadable.
    static func color(from text: String) -> CGColor? {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        switch s {
        case "", "transparent", "none": return nil
        case "white": return srgb(1, 1, 1)
        case "black": return srgb(0, 0, 0)
        default: break
        }
        var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        return srgb(CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255)
    }

    static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1) -> CGColor {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        return CGColor(colorSpace: space, components: [r, g, b, alpha]) ?? CGColor(red: r, green: g, blue: b, alpha: alpha)
    }

    static func percent(_ q: Double) -> String { "\(Int((q * 100).rounded()))%" }
}
