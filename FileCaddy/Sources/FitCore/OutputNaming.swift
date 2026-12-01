import Foundation

/// Where results go. Originals are never overwritten.
public enum OutputLocation: Sendable, Equatable, Codable {
    /// Same folder as the (first) input file.
    case nextToOriginal
    /// A folder the user chose.
    case folder(URL)
}

public enum OutputNaming {
    /// "photo.jpg" + "-compressed" → "photo-compressed.jpg". `ext` replaces the extension when given.
    public static func fileName(for input: URL, suffix: String, ext: String? = nil) -> String {
        let base = input.deletingPathExtension().lastPathComponent
        let e = ext ?? input.pathExtension
        let name = base + suffix
        return e.isEmpty ? name : "\(name).\(e)"
    }

    /// Finder-style collision handling: "name.ext", "name 2.ext", "name 3.ext", …
    /// `taken` lets a caller reserve names that don't exist on disk yet.
    public static func uniqueURL(in directory: URL, preferredName: String, taken: Set<String> = [],
                                 exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        let first = directory.appendingPathComponent(preferredName, isDirectory: false)
        if !exists(first) && !taken.contains(first.path) { return first }
        let ns = NSString(string: preferredName)
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            let url = directory.appendingPathComponent(name, isDirectory: false)
            if !exists(url) && !taken.contains(url.path) { return url }
            n += 1
        }
    }

    /// Characters that can't appear in a macOS file name, or would confuse Finder.
    public static func sanitize(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        return s.isEmpty ? "Untitled" : s
    }
}

/// Moves finished results from scratch folders to their destination. An actor, so parallel
/// items never pick the same "name 2.ext".
public actor OutputFinalizer {
    public let location: OutputLocation
    private var reserved = Set<String>()

    public init(location: OutputLocation) {
        self.location = location
    }

    public func destinationDirectory(for inputs: [URL]) -> URL {
        switch location {
        case .nextToOriginal:
            return (inputs.first ?? FileManager.default.temporaryDirectory).deletingLastPathComponent()
        case .folder(let url):
            return url
        }
    }

    /// Moves each produced file to a unique name in the destination and returns where they landed.
    public func save(_ files: [ProducedFile], for inputs: [URL]) throws -> [URL] {
        let fm = FileManager.default
        let dir = destinationDirectory(for: inputs)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var saved: [URL] = []
        for file in files {
            let dest = OutputNaming.uniqueURL(in: dir, preferredName: OutputNaming.sanitize(file.preferredName), taken: reserved)
            reserved.insert(dest.path)
            do {
                try fm.moveItem(at: file.url, to: dest)
            } catch {
                throw ToolFailure("Couldn't save “\(dest.lastPathComponent)” in \(dir.lastPathComponent).",
                                  suggestion: "Check the folder isn't read-only and the disk has space, or choose another output folder.")
            }
            saved.append(dest)
        }
        return saved
    }
}
