import Foundation
import FitCore

/// The engine behind Optimise Copied Images: shrinks one copied picture with Compress Images.
/// PNG stays PNG (lossless, so the saving comes from Largest side), JPEG and HEIC are re-encoded
/// at the chosen strength, and TIFF (what many apps copy, uncompressed) becomes PNG first.
public enum ClipboardImageShrinker {
    public struct Result: Sendable, Equatable {
        public let data: Data
        /// The pasteboard type of `data` ("public.png").
        public let type: String
        public let before: Int
    }

    static let extensions: [String: String] = [
        "public.png": "png", "public.jpeg": "jpg", "public.heic": "heic", "public.tiff": "tiff",
    ]

    /// A smaller copy of `data`, or nil when the type isn't one it handles or nothing smaller came out.
    public static func shrink(_ data: Data, type: String, strength: String = "balanced", maxSide: Int = 0) async throws -> Result? {
        guard let ext = extensions[type], !data.isEmpty else { return nil }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("FileCaddy-Clipboard-\(UUID().uuidString)", isDirectory: true)
        let work = dir.appendingPathComponent("work", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        var input = dir.appendingPathComponent("Copied image.\(ext)")
        try data.write(to: input)
        if ext == "tiff" {
            let loaded = try ImageIOSupport.load(input)
            let png = dir.appendingPathComponent("Copied image.png")
            try ImageIOSupport.write(loaded.image, to: png, format: .png)
            input = png
        }

        var options = CompressImagesTool.Options()
        options.level = CompressImagesTool.Options.Level(rawValue: strength) ?? .balanced
        options.maxLongEdge = max(0, maxSide)
        let product: ToolProduct
        do {
            product = try await CompressImagesTool().run(ToolJob(inputs: [input], options: options, workDirectory: work))
        } catch is ToolSkip {
            return nil
        }
        guard let out = product.files.first?.url, let shrunk = try? Data(contentsOf: out), !shrunk.isEmpty, shrunk.count < data.count else {
            return nil
        }
        let outType = extensions.first { $0.value == out.pathExtension.lowercased() }?.key ?? (ext == "tiff" ? "public.png" : type)
        return Result(data: shrunk, type: outType, before: data.count)
    }
}
