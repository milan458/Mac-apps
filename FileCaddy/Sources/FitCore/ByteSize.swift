import Foundation

/// Byte counts formatted and parsed the way Finder shows them (decimal units: 1 MB = 1,000,000 bytes).
public enum ByteSize {
    public static let kb: Int64 = 1_000
    public static let mb: Int64 = 1_000_000
    public static let gb: Int64 = 1_000_000_000

    /// "512 bytes", "820 KB", "58.2 MB", "1.24 GB".
    public static func format(_ bytes: Int64) -> String {
        let b = Double(bytes)
        if bytes < kb { return bytes == 1 ? "1 byte" : "\(bytes) bytes" }
        if bytes < mb { return "\(Int((b / 1e3).rounded())) KB" }
        if bytes < gb { return trimmed(String(format: "%.1f", b / 1e6)) + " MB" }
        return trimmed(String(format: "%.2f", b / 1e9)) + " GB"
    }

    /// "58.2 MB → 12.1 MB (−79%)".
    public static func change(from before: Int64, to after: Int64) -> String {
        "\(format(before)) → \(format(after)) (\(percentChange(from: before, to: after)))"
    }

    /// "−79%", "+3%", "0%".
    public static func percentChange(from before: Int64, to after: Int64) -> String {
        guard before > 0 else { return "0%" }
        let pct = (Double(after) - Double(before)) / Double(before) * 100
        let rounded = Int(pct.rounded())
        if rounded == 0 { return "0%" }
        return rounded < 0 ? "−\(-rounded)%" : "+\(rounded)%"
    }

    /// Parses "10MB", "10 mb", "1.5 GB", "800k", "250kb", "2000000" (plain number = bytes unless `defaultUnit` given).
    public static func parse(_ text: String, defaultUnit: Int64 = 1) -> Int64? {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty else { return nil }
        let units: [(String, Int64)] = [
            ("gb", gb), ("g", gb), ("mb", mb), ("m", mb), ("kb", kb), ("k", kb), ("bytes", 1), ("b", 1),
        ]
        for (suffix, mult) in units where s.hasSuffix(suffix) {
            let number = String(s.dropLast(suffix.count))
            guard let v = Double(number), v > 0 else { return nil }
            return Int64((v * Double(mult)).rounded())
        }
        guard let v = Double(s), v > 0 else { return nil }
        return Int64((v * Double(defaultUnit)).rounded())
    }

    private static func trimmed(_ s: String) -> String {
        guard s.contains(".") else { return s }
        var out = s
        while out.hasSuffix("0") { out.removeLast() }
        if out.hasSuffix(".") { out.removeLast() }
        return out
    }

    /// Size of a file on disk, 0 if it can't be read.
    public static func of(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Size of a file, or of everything in a folder (a result can be a folder: Unzip's).
    public static func ofItem(_ url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return of(url) }
        var total: Int64 = 0
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        while let item = files?.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }
}
