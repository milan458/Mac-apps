import Foundation

/// Base64 Encode & Decode: files to Base64 text or data: addresses and back, which way decided
/// from the file. Plain Foundation, so tested on Linux too.
public enum Base64Coding {
    public enum Direction: String, Sendable {
        case encode, decode
    }

    /// Files that are Base64 by name.
    public static let extensions: Set<String> = ["b64", "base64"]
    /// Text pasted into the app to be decoded or encoded.
    public static let typedExtension = "base64text"

    /// Text that is wholly Base64 (standard or URL-safe alphabet, with or without padding, any
    /// line breaks), or a data: address. Nil when it isn't, or doesn't decode.
    public static func decode(_ text: String) -> (data: Data, mimeType: String?)? {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var mime: String?
        if body.lowercased().hasPrefix("data:") {
            guard let comma = body.firstIndex(of: ",") else { return nil }
            let header = body[body.index(body.startIndex, offsetBy: 5)..<comma]
            let parts = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.contains(where: { $0.lowercased() == "base64" }) else {
                // A percent-encoded data: address.
                let rest = String(body[body.index(after: comma)...])
                guard let decoded = rest.removingPercentEncoding else { return nil }
                return (Data(decoded.utf8), parts.first.flatMap { $0.contains("/") ? $0 : nil })
            }
            mime = parts.first.flatMap { $0.contains("/") ? $0.lowercased() : nil }
            body = String(body[body.index(after: comma)...])
        }
        var cleaned = ""
        cleaned.reserveCapacity(body.utf8.count)
        for ch in body.unicodeScalars {
            switch ch {
            case "A"..."Z", "a"..."z", "0"..."9", "+", "/", "=": cleaned.unicodeScalars.append(ch)
            case "-": cleaned += "+"
            case "_": cleaned += "/"
            case " ", "\t", "\n", "\r": continue
            default: return nil
            }
        }
        // Padding only at the end.
        let unpadded = cleaned.replacingOccurrences(of: "=", with: "")
        guard !unpadded.isEmpty, cleaned.hasPrefix(unpadded) else { return nil }
        guard unpadded.count % 4 != 1 else { return nil }
        let padded = unpadded + String(repeating: "=", count: (4 - unpadded.count % 4) % 4)
        guard let data = Data(base64Encoded: padded) else { return nil }
        return (data, mime)
    }

    /// Which way to go for a file holding `data`: decode when it's named .b64, is a data: address,
    /// or is Base64 text that decodes into something recognisable; otherwise encode.
    public static func direction(for data: Data, fileExtension: String) -> Direction {
        let ext = fileExtension.lowercased()
        guard data.count < 200 * 1024 * 1024, let text = String(data: data, encoding: .utf8) else { return .encode }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("data:"), decode(trimmed) != nil { return .decode }
        guard let decoded = decode(trimmed) else { return .encode }
        if extensions.contains(ext) { return .decode }
        // A short word can happen to be valid Base64 ("Test"); ask for more before guessing.
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 16, compact.count % 4 == 0 || compact.contains("-") || compact.contains("_") else { return .encode }
        if fileType(of: decoded.data) != nil { return .decode }
        if let s = String(data: decoded.data, encoding: .utf8), !s.isEmpty,
           s.unicodeScalars.allSatisfy({ $0.value >= 0x20 || $0 == "\n" || $0 == "\r" || $0 == "\t" }) {
            return .decode
        }
        return compact.count >= 64 ? .decode : .encode
    }

    /// Base64 text for `data`. `lineLength` 76 wraps like email (MIME); 0 is one line.
    public static func encode(_ data: Data, urlSafe: Bool = false, lineLength: Int = 0) -> String {
        var s = data.base64EncodedString()
        if urlSafe {
            s = s.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        guard lineLength > 0, s.count > lineLength else { return s }
        var lines: [Substring] = []
        var start = s.startIndex
        while start < s.endIndex {
            let end = s.index(start, offsetBy: lineLength, limitedBy: s.endIndex) ?? s.endIndex
            lines.append(s[start..<end])
            start = end
        }
        return lines.joined(separator: "\r\n")
    }

    /// "data:image/png;base64,…", for HTML, CSS and JSON.
    public static func dataURI(_ data: Data, mimeType: String) -> String {
        "data:\(mimeType);base64,\(data.base64EncodedString())"
    }

    /// What the bytes are, by their first bytes: (extension, MIME type). Nil when unknown.
    public static func fileType(of data: Data) -> (ext: String, mime: String)? {
        let b = [UInt8](data.prefix(16))
        func starts(_ p: [UInt8], at offset: Int = 0) -> Bool {
            b.count >= offset + p.count && Array(b[offset..<(offset + p.count)]) == p
        }
        if starts([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return ("png", "image/png") }
        if starts([0xFF, 0xD8, 0xFF]) { return ("jpg", "image/jpeg") }
        if starts(Array("GIF8".utf8)) { return ("gif", "image/gif") }
        if starts(Array("%PDF".utf8)) { return ("pdf", "application/pdf") }
        if starts(Array("RIFF".utf8)), starts(Array("WEBP".utf8), at: 8) { return ("webp", "image/webp") }
        if starts(Array("RIFF".utf8)), starts(Array("WAVE".utf8), at: 8) { return ("wav", "audio/wav") }
        if starts(Array("ftyp".utf8), at: 4) {
            let brand = b.count >= 12 ? String(decoding: b[8..<12], as: UTF8.self) : ""
            if ["heic", "heix", "mif1", "msf1"].contains(brand) { return ("heic", "image/heic") }
            if brand.hasPrefix("M4A") { return ("m4a", "audio/mp4") }
            if brand == "qt  " { return ("mov", "video/quicktime") }
            return ("mp4", "video/mp4")
        }
        if starts([0x50, 0x4B, 0x03, 0x04]) { return ("zip", "application/zip") }
        if starts(Array("ID3".utf8)) || starts([0xFF, 0xFB]) { return ("mp3", "audio/mpeg") }
        if starts([0x00, 0x00, 0x01, 0x00]) { return ("ico", "image/x-icon") }
        if starts(Array("BM".utf8)) && b.count >= 14 { return ("bmp", "image/bmp") }
        if starts([0x49, 0x49, 0x2A, 0x00]) || starts([0x4D, 0x4D, 0x00, 0x2A]) { return ("tiff", "image/tiff") }
        if starts(Array("{\\rtf".utf8)) { return ("rtf", "application/rtf") }
        if starts([0x1F, 0x8B]) { return ("gz", "application/gzip") }
        let head = String(decoding: data.prefix(256), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if head.hasPrefix("<svg") || (head.hasPrefix("<?xml") && head.contains("<svg")) { return ("svg", "image/svg+xml") }
        if head.hasPrefix("<!doctype html") || head.hasPrefix("<html") { return ("html", "text/html") }
        return nil
    }

    /// The file extension for a MIME type from a data: address.
    public static func fileExtension(forMIME mime: String) -> String? {
        switch mime.lowercased() {
        case "image/png": return "png"
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/svg+xml": return "svg"
        case "image/heic": return "heic"
        case "image/x-icon", "image/vnd.microsoft.icon": return "ico"
        case "application/pdf": return "pdf"
        case "text/plain": return "txt"
        case "text/html": return "html"
        case "text/css": return "css"
        case "application/json": return "json"
        case "audio/mpeg": return "mp3"
        case "audio/wav", "audio/x-wav": return "wav"
        case "video/mp4": return "mp4"
        case "font/woff2": return "woff2"
        case "font/woff": return "woff"
        case "font/ttf": return "ttf"
        default: return nil
        }
    }

    /// The MIME type for a file extension, for a data: address.
    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "heic", "heif": return "image/heic"
        case "ico": return "image/x-icon"
        case "pdf": return "application/pdf"
        case "txt", "text", "md": return "text/plain"
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "js": return "text/javascript"
        case "json": return "application/json"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "m4a": return "audio/mp4"
        case "mp4": return "video/mp4"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        default: return "application/octet-stream"
        }
    }
}
