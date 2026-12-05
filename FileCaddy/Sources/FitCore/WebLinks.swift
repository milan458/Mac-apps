import Foundation

/// Web addresses as inputs. The job runner needs files, so a typed or pasted address becomes a
/// .webloc in a private temporary folder; tools that take links (`ToolDescriptor.acceptsLinks`)
/// read the address back out. Used by the app's address field, the CLI and AI apps alike.
public enum WebLinks {
    /// Link files: .webloc from Safari or Finder, .url from Windows.
    public static let linkExtensions: Set<String> = ["webloc", "url"]

    /// Where typed links live: a temporary folder macOS cleans up on its own.
    public static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("FileCaddy Links", isDirectory: true)
    }

    /// True for link files made here, so their results can go somewhere people will find them.
    public static func isTyped(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
    }

    public static func isLinkFile(_ url: URL) -> Bool {
        linkExtensions.contains(url.pathExtension.lowercased())
    }

    /// True when `text` is meant as a web address rather than a path: it starts with http:// or https://.
    public static func looksLikeAddress(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.hasPrefix("http://") || t.hasPrefix("https://")
    }

    /// "example.com/page" → https://example.com/page. Only http and https; needs a real host.
    public static func address(from text: String) throws -> URL {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ToolFailure("Type or paste a web address.") }
        guard !t.contains(where: { $0.isWhitespace }) else {
            throw ToolFailure("“\(t)” isn't a web address.", suggestion: "Paste one address, like https://example.com/page.")
        }
        if !t.contains("://") { t = "https://" + t }
        guard let url = URL(string: t), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, host.contains(".") || host == "localhost" else {
            throw ToolFailure("“\(text.trimmingCharacters(in: .whitespacesAndNewlines))” isn't a web address.",
                              suggestion: "Use an address like https://example.com/page.")
        }
        return url
    }

    /// Writes a .webloc for the address and returns it. Named after the page, so a PDF of it is too.
    public static func makeLinkFile(for text: String) throws -> URL {
        let url = try address(from: text)
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(fileName(for: url)).appendingPathExtension("webloc")
        let data = try PropertyListSerialization.data(fromPropertyList: ["URL": url.absoluteString], format: .xml, options: 0)
        try data.write(to: file)
        return file
    }

    /// Typed text that isn't a link (a QR code's contents) as a file in the same private folder,
    /// so, like a typed address, its results go to Downloads.
    public static func makeTypedFile(named name: String, ext: String, contents: String) throws -> URL {
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = OutputNaming.sanitize(String(name.prefix(80)))
        let file = dir.appendingPathComponent(base).appendingPathExtension(ext)
        try Data(contents.utf8).write(to: file)
        return file
    }

    /// The address inside a .webloc or .url file. `schemes` are the ones the caller can use.
    public static func address(inFile file: URL, schemes: Set<String> = ["http", "https"]) throws -> URL {
        guard let data = try? Data(contentsOf: file) else { throw ToolFailure.unreadable(file) }
        var address: String?
        if file.pathExtension.lowercased() == "webloc" {
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
            address = (plist as? [String: Any])?["URL"] as? String
        } else {
            let text = String(decoding: data, as: UTF8.self)
            for line in text.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.lowercased().hasPrefix("url=") {
                    address = String(trimmed.dropFirst(4))
                    break
                }
            }
        }
        guard let address = address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty,
              let url = URL(string: address), let scheme = url.scheme?.lowercased() else {
            throw ToolFailure("“\(file.lastPathComponent)” doesn't contain a web address.",
                              suggestion: "Drag the address from Safari's address bar to the desktop to make a working link file.")
        }
        guard schemes.contains(scheme) else {
            throw ToolFailure("“\(address)” isn't a web page address.", suggestion: "Use a link that starts with https://.")
        }
        return url
    }

    /// "https://www.example.com/blog/post-1?x=1" → "example.com blog post-1".
    static func fileName(for url: URL) -> String {
        var host = url.host ?? "web page"
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let parts = url.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }.suffix(2)
        let raw = ([host] + parts).joined(separator: " ")
        let cleaned = raw.map { "/:\\?%*|\"<>".contains($0) ? "-" : $0 }
        let name = String(cleaned).trimmingCharacters(in: .whitespaces)
        return String(name.prefix(80)).isEmpty ? "web page" : String(name.prefix(80))
    }

    /// The user's Downloads folder.
    public static var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    /// Where results go. "Next to the original" makes no sense for a typed address (its link file
    /// is in a temporary folder) or for a tool whose results come from the internet, so those go
    /// to Downloads. A folder the user chose always wins.
    public static func location(for inputs: [URL], tool: ToolDescriptor? = nil, preferred: OutputLocation,
                                downloads: URL = WebLinks.downloadsFolder) -> OutputLocation {
        guard preferred == .nextToOriginal else { return preferred }
        if tool?.savesToDownloads == true || inputs.contains(where: isTyped) { return .folder(downloads) }
        return preferred
    }
}
