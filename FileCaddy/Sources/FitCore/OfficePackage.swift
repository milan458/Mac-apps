import Foundation

/// What Compress PowerPoint & Word needs to know about Office (OOXML) and OpenDocument packages:
/// which entries are pictures, and how to point the package at a picture saved in another format
/// (image1.png → image1.jpeg) by fixing its relationship files and content types.
public enum OfficePackage {
    public enum Kind: Sendable, Equatable {
        /// Word, PowerPoint, Excel (.docx, .pptx, .xlsx and their macro and template forms).
        case officeOpenXML
        /// OpenDocument (.odt, .odp, .ods): pictures can be shrunk but keep their format.
        case openDocument
    }

    public static let officeExtensions: Set<String> = ["docx", "docm", "dotx", "dotm", "pptx", "pptm", "potx", "potm", "ppsx", "ppsm",
                                                       "xlsx", "xlsm", "xltx", "xltm"]
    public static let openDocumentExtensions: Set<String> = ["odt", "odp", "ods", "odg", "ott", "otp"]

    public static func kind(of zip: PackageZipReader) -> Kind? {
        if zip.contains("[Content_Types].xml") { return .officeOpenXML }
        if zip.contains("mimetype") || zip.contains("META-INF/manifest.xml") { return .openDocument }
        return nil
    }

    static let pictureExtensions: Set<String> = ["jpg", "jpeg", "jpe", "png", "tif", "tiff", "bmp"]

    /// Whether an entry is a picture worth recompressing (not icons for embedded objects or thumbnails).
    public static func isPicture(_ name: String, kind: Kind) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard pictureExtensions.contains(ext) else { return false }
        switch kind {
        case .officeOpenXML: return name.contains("/media/")
        case .openDocument: return name.hasPrefix("Pictures/") || name.hasPrefix("media/")
        }
    }

    /// The part a relationship points at, as an entry name ("ppt/media/image1.png"), or nil for
    /// external links. `relationshipsPath` is the .rels file the target came from.
    public static func resolve(target: String, relationshipsPath: String) -> String? {
        let decoded = target.removingPercentEncoding ?? target
        if decoded.contains("://") || decoded.hasPrefix("mailto:") || decoded.hasPrefix("#") { return nil }
        var parts: [String]
        if decoded.hasPrefix("/") {
            parts = []
        } else {
            // "ppt/slides/_rels/slide1.xml.rels" describes "ppt/slides/slide1.xml": targets are relative to "ppt/slides".
            var source = relationshipsPath.split(separator: "/").map(String.init)
            if source.count >= 2 { source.removeLast(2) } else { source = [] }
            parts = source
        }
        for piece in decoded.split(separator: "/") {
            switch piece {
            case ".", "": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(String(piece))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// A relationships file with targets of renamed parts changed to their new extension.
    /// `renames` maps old entry names to new ones (only the extension differs).
    public static func rewriteRelationships(_ xml: String, path: String, renames: [String: String]) -> String {
        guard !renames.isEmpty else { return xml }
        var out = ""
        var rest = Substring(xml)
        while let open = rest.range(of: "<Relationship") {
            out += rest[..<open.lowerBound]
            guard let close = rest[open.upperBound...].firstIndex(of: ">") else { rest = rest[open.lowerBound...]; break }
            var tag = String(rest[open.lowerBound...close])
            rest = rest[rest.index(after: close)...]
            if !tag.contains("External"), let target = attributeValue("Target", in: tag),
               let part = resolve(target: target, relationshipsPath: path), let renamed = renames[part] {
                let oldExt = (part as NSString).pathExtension
                let newExt = (renamed as NSString).pathExtension
                if target.lowercased().hasSuffix("." + oldExt.lowercased()) {
                    let newTarget = String(target.dropLast(oldExt.count)) + newExt
                    tag = tag.replacingOccurrences(of: "\"\(target)\"", with: "\"\(newTarget)\"")
                        .replacingOccurrences(of: "'\(target)'", with: "'\(newTarget)'")
                }
            }
            out += tag
        }
        out += rest
        return out
    }

    /// [Content_Types].xml with a default type for each new extension and overrides for renamed parts.
    public static func rewriteContentTypes(_ xml: String, renames: [String: String]) -> String {
        guard !renames.isEmpty else { return xml }
        var out = xml
        for (old, new) in renames {
            let newExt = (new as NSString).pathExtension
            out = out.replacingOccurrences(of: "PartName=\"/\(old)\"", with: "PartName=\"/\(new)\"")
            if let range = out.range(of: "PartName=\"/\(new)\"") {
                // Fix that override's content type too.
                let tail = out[range.upperBound...]
                if let ct = tail.range(of: "ContentType=\""), let end = tail[ct.upperBound...].firstIndex(of: "\""),
                   tail[..<ct.lowerBound].contains(">") == false {
                    out.replaceSubrange(ct.upperBound..<end, with: mimeType(forExtension: newExt))
                }
            }
            let lower = out.lowercased()
            if !lower.contains("extension=\"\(newExt.lowercased())\""), let end = out.range(of: "</Types>") {
                out.insert(contentsOf: "<Default Extension=\"\(newExt)\" ContentType=\"\(mimeType(forExtension: newExt))\"/>", at: end.lowerBound)
            }
        }
        return out
    }

    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg", "jpe": return "image/jpeg"
        case "png": return "image/png"
        case "tif", "tiff": return "image/tiff"
        case "bmp": return "image/bmp"
        case "gif": return "image/gif"
        default: return "application/octet-stream"
        }
    }

    static func attributeValue(_ name: String, in tag: String) -> String? {
        for quote in ["\"", "'"] {
            if let r = tag.range(of: " \(name)=\(quote)") ?? tag.range(of: "\n\(name)=\(quote)") ?? tag.range(of: "\t\(name)=\(quote)"),
               let end = tag[r.upperBound...].range(of: quote) {
                return String(tag[r.upperBound..<end.lowerBound])
            }
        }
        return nil
    }
}
