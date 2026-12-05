import CoreGraphics
import FitCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Icon & Favicon Maker: one picture in, the icons a website, Windows, a Mac app or an iPhone
/// app needs out: a favicon set (favicon.ico with 16, 32 and 48 px, PNGs for Apple and Android,
/// `site.webmanifest` and the lines for the page's head), a Windows .ico, a macOS .icns and an
/// iOS AppIcon set. ImageIO writes .ico and .icns when this Mac lists those writers and the file
/// reads back with every size; otherwise our own containers in FitCore do (`ICOFile`, `ICNSFile`).
/// Also turns .ico and .icns files back into PNG.
public struct IconMakerTool: FileTool {
    public struct Options: ToolOptions {
        /// "favicon", "windows", "mac", "ios", "all" or "png" (an .ico or .icns back to PNG).
        public var make: String = "favicon"
        /// "fit" keeps the whole picture (see-through edges on a wide one); "crop" fills the square.
        public var shape: String = "fit"
        /// Space around the picture, in percent of the icon's side (0…30).
        public var padding: Int = 0
        /// A colour behind the picture (“#RRGGBB”, white, black); empty keeps it see-through.
        /// iOS icons can't be see-through, so they get white when this is empty.
        public var background: String = ""
        /// Sets of files come as a folder; this zips it instead.
        public var zip: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var windows = Options(); windows.make = "windows"
            var mac = Options(); mac.make = "mac"; mac.padding = 10
            var ios = Options(); ios.make = "ios"; ios.shape = "crop"
            var all = Options(); all.make = "all"
            var png = Options(); png.make = "png"
            return [
                ToolPreset("Favicon set", detail: "favicon.ico, PNGs, manifest and HTML", Options()),
                ToolPreset("Windows .ico", detail: "16 to 256 px in one file", windows),
                ToolPreset("Mac .icns", detail: "Every size, 16 to 1024 px", mac),
                ToolPreset("iOS app icon", detail: "AppIcon set for Xcode", ios),
                ToolPreset("Everything", detail: "Favicon, .ico, .icns and iOS", all),
                ToolPreset("ICO to PNG", detail: "The largest picture in an icon", png),
            ]
        }
    }

    static let iconExtensions: Set<String> = ["ico", "icns", "cur"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "icon-maker",
        name: "Icon & Favicon Maker",
        summary: "Make a favicon set, a Windows .ico, a Mac .icns or iPhone app icons from one picture; or turn an .ico into a PNG.",
        categories: [.images],
        accepts: [.image],
        keywords: ["favicon", "favicon generator", "icon", "ico", "png to ico", "ico to png", "icns", "png to icns", "app icon",
                   "icon generator", "apple touch icon", "webmanifest", "windows icon", "mac icon", "ios icon", "appiconset"],
        pickerRank: 62
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let make = o.make.lowercased()
        guard ["favicon", "windows", "mac", "ios", "all", "png"].contains(make) else {
            throw ToolFailure("“\(o.make)” isn't a kind of icon.", suggestion: "Use favicon, windows, mac, ios, all or png.")
        }
        guard ["fit", "crop"].contains(o.shape.lowercased()) else {
            throw ToolFailure("“\(o.shape)” isn't a shape.", suggestion: "Use fit or crop.")
        }
        guard (0...30).contains(o.padding) else { throw ToolFailure("Padding goes from 0 to 30 percent.") }
        var background: CGColor?
        if !o.background.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let colour = ImageToolSupport.color(from: o.background) else {
                throw ToolFailure("“\(o.background)” isn't a colour FileCaddy understands.", suggestion: "Use white, black or a colour like #1A73E8.")
            }
            background = colour
        }
        let isIcon = Self.iconExtensions.contains(input.pathExtension.lowercased())

        let source = try Self.largestImage(input)
        job.progress(0.1)
        let base = input.deletingPathExtension().lastPathComponent

        if make == "png" {
            guard isIcon else {
                throw ToolSkip("“\(input.lastPathComponent)” is already a picture. ICO to PNG works on .ico and .icns files.")
            }
            let out = job.output(for: input, suffix: "", ext: "png")
            try ImageIOSupport.write(source.image, to: out, format: .png)
            job.progress(1)
            let note = "Saved the largest picture, \(source.image.width)×\(source.image.height) px"
                + (source.count > 1 ? ", of the \(source.count) inside." : ".")
            return ToolProduct(file: out, notes: [note], detail: "PNG")
        }

        let renderer = IconRenderer(image: source.image, crop: o.shape.lowercased() == "crop", padding: Double(o.padding) / 100, background: background)
        var notes: [String] = []
        var details: [String] = []
        let short = min(source.image.width, source.image.height)
        let largest = make == "favicon" ? 512 : (make == "windows" ? 256 : 1024)
        if short < largest {
            notes.append("The picture is \(source.image.width)×\(source.image.height) px, so icons above \(short) px are enlarged and may look soft. Start from a picture of \(largest) px or more for the sharpest result.")
        }

        let product: ProducedFile
        switch make {
        case "windows":
            let out = job.output(for: input, suffix: "", ext: "ico")
            details.append(try Self.writeICO(renderer, sizes: IconSets.windowsICOSizes, to: out))
            product = ProducedFile(url: out)
            notes.insert("Sizes \(IconSets.windowsICOSizes.map(String.init).joined(separator: ", ")) px in one .ico.", at: 0)
        case "mac":
            let out = job.output(for: input, suffix: "", ext: "icns")
            details.append(try Self.writeICNS(renderer, to: out))
            product = ProducedFile(url: out)
            notes.insert("Every size from 16 to 1024 px, including Retina.", at: 0)
        default:
            let folder = job.workDirectory.appendingPathComponent("icons-\(UUID().uuidString)", isDirectory: true)
            try Self.makeFolder(folder)
            let name: String
            switch make {
            case "favicon":
                details.append(try Self.writeFavicon(renderer, name: base, into: folder))
                name = "\(base) favicon"
                notes.insert("Put the files at the top of your website and paste the lines in “add-to-head.html” into each page's <head>.", at: 0)
            case "ios":
                try Self.writeIOS(renderer, into: folder)
                name = "\(base).appiconset"
                notes.insert("Drag the .appiconset folder into your Xcode asset catalog. iPhone icons can't be see-through, so the background is \(background == nil ? "white" : "your colour").", at: 0)
                details.append("PNG")
            default:
                let favicon = folder.appendingPathComponent("favicon", isDirectory: true)
                let ios = folder.appendingPathComponent("\(base).appiconset", isDirectory: true)
                try Self.makeFolder(favicon)
                try Self.makeFolder(ios)
                details.append(try Self.writeFavicon(renderer, name: base, into: favicon))
                job.progress(0.4)
                details.append(try Self.writeICO(renderer, sizes: IconSets.windowsICOSizes, to: folder.appendingPathComponent("\(base).ico")))
                job.progress(0.6)
                details.append(try Self.writeICNS(renderer, to: folder.appendingPathComponent("\(base).icns")))
                job.progress(0.8)
                try Self.writeIOS(renderer, into: ios)
                name = "\(base) icons"
                notes.insert("A favicon set, a Windows .ico, a Mac .icns and an iOS AppIcon set.", at: 0)
            }
            if o.zip {
                let zipURL = job.output(named: name + ".zip")
                try Self.zipFolder(folder, to: zipURL)
                product = ProducedFile(url: zipURL, preferredName: name + ".zip")
            } else {
                product = ProducedFile(url: folder, preferredName: name)
            }
        }
        job.progress(1)
        let unique = Array(NSOrderedSet(array: details)).compactMap { $0 as? String }.filter { !$0.isEmpty }
        return ToolProduct(files: [product], notes: notes, detail: unique.isEmpty ? nil : unique.joined(separator: " · "))
    }

    // MARK: Reading

    /// The biggest picture in a file (an .ico or .icns holds several sizes).
    static func largestImage(_ url: URL) throws -> (image: CGImage, count: Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { throw ToolFailure.unreadable(url) }
        let count = CGImageSourceGetCount(source)
        if count == 1 || !iconExtensions.contains(url.pathExtension.lowercased()) {
            return (try ImageIOSupport.load(url).image, count)
        }
        var best: CGImage?
        for i in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            if best == nil || image.width * image.height > best!.width * best!.height { best = image }
        }
        guard let best else { throw ToolFailure.unreadable(url) }
        return (best, count)
    }

    // MARK: Writing

    static func makeFolder(_ url: URL) throws {
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) } catch {
            throw ToolFailure("Couldn't create a folder for the icons.", suggestion: "Check the disk has free space.")
        }
    }

    static func write(_ data: Data, to url: URL) throws {
        do { try data.write(to: url) } catch {
            throw ToolFailure("Couldn't save “\(url.lastPathComponent)”.", suggestion: "Check the disk has free space.")
        }
    }

    static func pngData(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw ToolFailure("Couldn't make a PNG on this Mac.")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw ToolFailure("Couldn't make a PNG on this Mac.") }
        return data as Data
    }

    /// Whether ImageIO on this Mac can write this type.
    static func imageIOWrites(_ type: UTType) -> Bool {
        let types = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return types.contains(type.identifier)
    }

    /// Writes with ImageIO and reads the result back; nil when it isn't complete.
    static func imageIOFile(_ type: UTType, images: [CGImage]) -> Data? {
        guard imageIOWrites(type) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, images.count, nil) else { return nil }
        for image in images { CGImageDestinationAddImage(dest, image, nil) }
        guard CGImageDestinationFinalize(dest),
              let check = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(check) >= images.count else { return nil }
        // Every size must read back.
        var widths = Set<Int>()
        for i in 0..<CGImageSourceGetCount(check) {
            if let image = CGImageSourceCreateImageAtIndex(check, i, nil) { widths.insert(image.width) }
        }
        guard Set(images.map(\.width)).isSubset(of: widths) else { return nil }
        return data as Data
    }

    /// Returns how it was written, for the result row.
    static func writeICO(_ renderer: IconRenderer, sizes: [Int], to url: URL) throws -> String {
        let images = try sizes.map { try renderer.image(size: $0) }
        if let data = imageIOFile(.ico, images: images) {
            try write(data, to: url)
            return "ICO (ImageIO)"
        }
        let entries = try Swift.zip(sizes, images).map { ICOFile.Image(width: $0.0, height: $0.0, data: try pngData($0.1)) }
        let data: Data
        do { data = try ICOFile.make(entries) } catch { throw ToolFailure("Couldn't build the .ico file.") }
        try write(data, to: url)
        return "ICO (PNG inside)"
    }

    static func writeICNS(_ renderer: IconRenderer, to url: URL) throws -> String {
        let sizes = ICNSFile.pixelSizes
        let images = try sizes.map { try renderer.image(size: $0) }
        if let data = imageIOFile(.icns, images: images) {
            try write(data, to: url)
            return "ICNS (ImageIO)"
        }
        var pngs: [Int: Data] = [:]
        for (size, image) in Swift.zip(sizes, images) { pngs[size] = try pngData(image) }
        let data: Data
        do { data = try ICNSFile.make(pngs: pngs) } catch { throw ToolFailure("Couldn't build the .icns file.") }
        try write(data, to: url)
        return "ICNS (PNG inside)"
    }

    static func writeFavicon(_ renderer: IconRenderer, name: String, into folder: URL) throws -> String {
        let how = try writeICO(renderer, sizes: IconSets.faviconICOSizes, to: folder.appendingPathComponent("favicon.ico"))
        for (file, pixels) in IconSets.faviconPNGs {
            try write(try pngData(try renderer.image(size: pixels)), to: folder.appendingPathComponent(file))
        }
        try write(Data(IconSets.webManifest(name: name).utf8), to: folder.appendingPathComponent("site.webmanifest"))
        try write(Data(IconSets.headHTML.utf8), to: folder.appendingPathComponent("add-to-head.html"))
        return how
    }

    static func writeIOS(_ renderer: IconRenderer, into folder: URL) throws {
        let opaque = renderer.opaque()
        var done: [Int: Data] = [:]
        for icon in IconSets.iosIcons {
            if done[icon.pixels] == nil { done[icon.pixels] = try pngData(try opaque.image(size: icon.pixels)) }
            try write(done[icon.pixels]!, to: folder.appendingPathComponent(icon.fileName))
        }
        try write(Data(IconSets.iosContentsJSON().utf8), to: folder.appendingPathComponent("Contents.json"))
    }

    /// A stored zip of a folder's files, named relative to it (PNGs are already compressed).
    static func zipFolder(_ folder: URL, to url: URL) throws {
        let fm = FileManager.default
        let items = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL } ?? []
        var files: [(path: String, data: Data)] = []
        let root = folder.standardizedFileURL.path + "/"
        for item in items.sorted(by: { $0.path < $1.path }) {
            guard (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let data = try? Data(contentsOf: item) else { continue }
            let path = item.standardizedFileURL.path.replacingOccurrences(of: root, with: "")
            files.append((path, data))
        }
        guard !files.isEmpty else { throw ToolFailure("There was nothing to zip.") }
        try write(ZipArchive.stored(files), to: url)
    }
}

/// Draws the picture on a square canvas at any size, with Core Graphics' best resampling.
struct IconRenderer {
    let image: CGImage
    let crop: Bool
    let padding: Double
    let background: CGColor?

    init(image: CGImage, crop: Bool, padding: Double, background: CGColor?) {
        self.image = image
        self.crop = crop
        self.padding = padding
        self.background = background
    }

    /// The same icon with white behind it when it had nothing behind it.
    func opaque() -> IconRenderer {
        IconRenderer(image: image, crop: crop, padding: padding, background: background ?? CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    }

    func image(size: Int) throws -> CGImage {
        let place = IconSets.square(width: image.width, height: image.height, crop: crop, padding: padding)
        let scale = Double(size) / place.side
        // With a background the icon is opaque, so it gets no alpha channel (the App Store refuses
        // iOS icons that have one).
        let alpha = background == nil ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue) else {
            throw ToolFailure("Not enough memory to draw a \(size) px icon.")
        }
        let canvas = CGRect(x: 0, y: 0, width: size, height: size)
        if let background {
            ctx.setFillColor(background)
            ctx.fill(canvas)
        }
        ctx.interpolationQuality = .high
        ctx.clip(to: canvas)
        // IconSets measures from the top-left; Core Graphics from the bottom-left.
        let rect = CGRect(x: place.x * scale, y: Double(size) - (place.y + place.h) * scale, width: place.w * scale, height: place.h * scale)
        ctx.draw(image, in: rect)
        guard let out = ctx.makeImage() else { throw ToolFailure("Couldn't draw a \(size) px icon.") }
        return out
    }
}
