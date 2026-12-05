import Foundation

/// Icon & Favicon Maker's containers and lists, in plain Swift so they are tested on Linux too:
/// Windows .ico (PNG images inside, as Windows Vista and every browser read them), macOS .icns
/// (PNG images under Apple's type codes), the web favicon set with its `site.webmanifest`, and an
/// iOS app icon set with its `Contents.json`. The PNGs themselves are drawn by Core Graphics.
public enum ICOFile {
    public struct Image: Sendable, Equatable {
        public var width: Int
        public var height: Int
        public var data: Data
        /// The image is a PNG (otherwise a Windows bitmap).
        public var isPNG: Bool { data.starts(with: [0x89, 0x50, 0x4E, 0x47]) }
        public init(width: Int, height: Int, data: Data) {
            self.width = width
            self.height = height
            self.data = data
        }
    }

    public enum Failure: Error, Equatable {
        case notAnIcon, damaged, tooLarge
    }

    /// An .ico holding these PNGs (sizes up to 256), smallest first.
    public static func make(_ images: [Image]) throws -> Data {
        guard !images.isEmpty, images.count < 256 else { throw Failure.notAnIcon }
        guard images.allSatisfy({ (1...256).contains($0.width) && (1...256).contains($0.height) }) else { throw Failure.tooLarge }
        let sorted = images.sorted { $0.width < $1.width }
        var out = Data()
        out.appendLE16(0) // reserved
        out.appendLE16(1) // 1 = icon (2 = cursor)
        out.appendLE16(UInt16(sorted.count))
        var offset = 6 + 16 * sorted.count
        for image in sorted {
            out.append(UInt8(image.width == 256 ? 0 : image.width))
            out.append(UInt8(image.height == 256 ? 0 : image.height))
            out.append(0) // colours in palette: none
            out.append(0) // reserved
            out.appendLE16(1) // colour planes
            out.appendLE16(32) // bits per pixel
            out.appendLE32(UInt32(image.data.count))
            out.appendLE32(UInt32(offset))
            offset += image.data.count
        }
        for image in sorted { out.append(image.data) }
        return out
    }

    /// The images in an .ico (or .cur), as stored.
    public static func read(_ data: Data) throws -> [Image] {
        let bytes = [UInt8](data)
        guard bytes.count >= 6, bytes[0] == 0, bytes[1] == 0, bytes[2] == 1 || bytes[2] == 2, bytes[3] == 0 else { throw Failure.notAnIcon }
        let count = Int(bytes[4]) | Int(bytes[5]) << 8
        guard count > 0, bytes.count >= 6 + 16 * count else { throw Failure.damaged }
        var images: [Image] = []
        for i in 0..<count {
            let e = 6 + 16 * i
            let w = bytes[e] == 0 ? 256 : Int(bytes[e])
            let h = bytes[e + 1] == 0 ? 256 : Int(bytes[e + 1])
            let size = Int(readLE32(bytes, e + 8)), offset = Int(readLE32(bytes, e + 12))
            guard size > 0, offset >= 6 + 16 * count, offset + size <= bytes.count else { throw Failure.damaged }
            images.append(Image(width: w, height: h, data: Data(bytes[offset..<offset + size])))
        }
        return images
    }

    static func readLE32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}

public enum ICNSFile {
    /// Apple's type codes for PNG icon images: (code, pixels). Retina entries repeat a size.
    public static let slots: [(type: String, pixels: Int)] = [
        ("icp4", 16), ("ic11", 32), ("icp5", 32), ("ic12", 64), ("ic07", 128),
        ("ic13", 256), ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1024),
    ]

    /// Every pixel size an .icns needs.
    public static var pixelSizes: [Int] { Array(Set(slots.map(\.pixels))).sorted() }

    /// An .icns with each slot filled from `pngs[pixels]`. Missing sizes are left out.
    public static func make(pngs: [Int: Data]) throws -> Data {
        var body = Data()
        for slot in slots {
            guard let png = pngs[slot.pixels] else { continue }
            body.append(contentsOf: Array(slot.type.utf8))
            body.appendBE32(UInt32(8 + png.count))
            body.append(png)
        }
        guard !body.isEmpty else { throw ICOFile.Failure.notAnIcon }
        var out = Data("icns".utf8)
        out.appendBE32(UInt32(8 + body.count))
        out.append(body)
        return out
    }

    /// The entries of an .icns: type code and data.
    public static func read(_ data: Data) throws -> [(type: String, data: Data)] {
        let b = [UInt8](data)
        guard b.count >= 8, String(decoding: b[0..<4], as: UTF8.self) == "icns" else { throw ICOFile.Failure.notAnIcon }
        let total = Int(readBE32(b, 4))
        guard total <= b.count, total >= 8 else { throw ICOFile.Failure.damaged }
        var out: [(String, Data)] = []
        var i = 8
        while i + 8 <= total {
            let type = String(decoding: b[i..<i + 4], as: UTF8.self)
            let length = Int(readBE32(b, i + 4))
            guard length >= 8, i + length <= total else { throw ICOFile.Failure.damaged }
            out.append((type, Data(b[i + 8..<i + length])))
            i += length
        }
        return out
    }

    static func readBE32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
    }
}

/// The files in each kind of icon set.
public enum IconSets {
    /// The sizes in a favicon.ico.
    public static let faviconICOSizes = [16, 32, 48]
    /// The sizes in a Windows app .ico.
    public static let windowsICOSizes = [16, 24, 32, 48, 64, 128, 256]

    /// Favicon PNGs: (file name, pixels).
    public static let faviconPNGs: [(name: String, pixels: Int)] = [
        ("favicon-16x16.png", 16), ("favicon-32x32.png", 32), ("apple-touch-icon.png", 180),
        ("android-chrome-192x192.png", 192), ("android-chrome-512x512.png", 512),
    ]

    /// `site.webmanifest` for the favicon set.
    public static func webManifest(name: String, themeColour: String = "#ffffff") -> String {
        let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
        {
          "name": "\(escaped)",
          "short_name": "\(escaped)",
          "icons": [
            { "src": "/android-chrome-192x192.png", "sizes": "192x192", "type": "image/png" },
            { "src": "/android-chrome-512x512.png", "sizes": "512x512", "type": "image/png" }
          ],
          "theme_color": "\(themeColour)",
          "background_color": "\(themeColour)",
          "display": "standalone"
        }

        """
    }

    /// What to paste into a page's `<head>`.
    public static let headHTML = """
    <!-- Put the files at the top of your site, then paste these lines into <head>. -->
    <link rel="icon" href="/favicon.ico" sizes="48x48">
    <link rel="icon" type="image/png" sizes="32x32" href="/favicon-32x32.png">
    <link rel="icon" type="image/png" sizes="16x16" href="/favicon-16x16.png">
    <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png">
    <link rel="manifest" href="/site.webmanifest">

    """

    /// One image in an iOS app icon set.
    public struct IOSIcon: Sendable, Equatable {
        public var idiom: String
        /// Points, e.g. "60x60".
        public var size: String
        public var scale: Int
        public var pixels: Int
        public var fileName: String { "Icon-\(size.split(separator: "x").first ?? "")@\(scale)x.png" }
    }

    /// The classic iPhone, iPad and App Store icon sizes. Xcode 14 and later only need the 1024
    /// one, but older projects and some build tools want every size.
    public static let iosIcons: [IOSIcon] = {
        let list: [(String, Double, [Int])] = [
            ("iphone", 20, [2, 3]), ("iphone", 29, [2, 3]), ("iphone", 40, [2, 3]), ("iphone", 60, [2, 3]),
            ("ipad", 20, [1, 2]), ("ipad", 29, [1, 2]), ("ipad", 40, [1, 2]), ("ipad", 76, [1, 2]), ("ipad", 83.5, [2]),
            ("ios-marketing", 1024, [1]),
        ]
        var out: [IOSIcon] = []
        for (idiom, points, scales) in list {
            let p = points == points.rounded() ? String(Int(points)) : String(points)
            for scale in scales {
                out.append(IOSIcon(idiom: idiom, size: "\(p)x\(p)", scale: scale, pixels: Int((points * Double(scale)).rounded())))
            }
        }
        return out
    }()

    /// The `Contents.json` Xcode reads in `AppIcon.appiconset`.
    public static func iosContentsJSON() -> String {
        let images = iosIcons.map { icon in
            "    { \"idiom\" : \"\(icon.idiom)\", \"size\" : \"\(icon.size)\", \"scale\" : \"\(icon.scale)x\", \"filename\" : \"\(icon.fileName)\" }"
        }
        return "{\n  \"images\" : [\n" + images.joined(separator: ",\n") + "\n  ],\n  \"info\" : { \"version\" : 1, \"author\" : \"FileCaddy\" }\n}\n"
    }

    /// Where a picture goes on a square canvas: cropped to the centre square, or fitted whole with
    /// see-through edges, and shrunk by `padding` (a share of the side, 0…0.4) on every side.
    /// Returns the canvas side and the picture's rectangle on it, in the picture's own pixels.
    public static func square(width: Int, height: Int, crop: Bool, padding: Double) -> (side: Double, x: Double, y: Double, w: Double, h: Double) {
        let w = Double(max(1, width)), h = Double(max(1, height))
        let side = crop ? min(w, h) : max(w, h)
        let s = 1 - 2 * min(max(padding, 0), 0.4)
        return (side, (side - w * s) / 2, (side - h * s) / 2, w * s, h * s)
    }
}

fileprivate extension Data {
    mutating func appendLE16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func appendLE32(_ v: UInt32) { for s in stride(from: 0, to: 32, by: 8) { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
    mutating func appendBE32(_ v: UInt32) { for s in stride(from: 24, through: 0, by: -8) { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
}
