import FitCore
import Foundation

/// Shared by URL Encode & Decode and Regex Tester: reading a dropped or typed text file, and
/// saving a text result.
enum TextInput {
    /// The most text these tools take from one file.
    static let maxBytes = 50 * 1_024 * 1_024

    /// The text of `url`: a typed entry, a text file of any kind (UTF-8, UTF-16 or Latin-1), or the
    /// address inside a .webloc or .url link. Skips files that aren't text.
    static func read(_ url: URL, toolName: String) throws -> String {
        if WebLinks.isLinkFile(url) {
            return try WebLinks.address(inFile: url, schemes: ["http", "https", "ftp", "mailto", "tel", "sms", "file"]).absoluteString
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else {
            throw ToolFailure("“\(url.lastPathComponent)” is \(ByteSize.format(Int64(size))), too much text for \(toolName).",
                              suggestion: "Use a file under \(ByteSize.format(Int64(maxBytes))), or split it with Split & Join Files.")
        }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
        // A zero byte near the start means a binary file (a picture, a program), not text.
        guard !data.prefix(8_192).contains(0) || data.prefix(2) == Data([0xFF, 0xFE]) || data.prefix(2) == Data([0xFE, 0xFF]) else {
            throw ToolSkip("“\(url.lastPathComponent)” isn't a text file. \(toolName) works on text: type it in, or drop a .txt file.")
        }
        guard let text = CSV.decode(data)?.text else {
            throw ToolFailure("Couldn't read the text in “\(url.lastPathComponent)”.", suggestion: "Save it as plain text (UTF-8) and try again.")
        }
        return text
    }

    /// "the text you typed" or "notes.txt", for reports.
    static func describe(_ url: URL) -> String {
        WebLinks.isTyped(url) ? "the text you typed" : url.lastPathComponent
    }

    static func write(_ text: String, to url: URL) throws {
        do { try Data(text.utf8).write(to: url, options: .atomic) } catch {
            throw ToolFailure("Couldn't write “\(url.lastPathComponent)”: \(error.localizedDescription)",
                              suggestion: "Check there's enough free space on the disk.")
        }
    }
}
