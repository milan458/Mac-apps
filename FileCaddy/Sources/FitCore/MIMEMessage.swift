import Foundation

/// Our own reader for .eml files (RFC 5322 and MIME): headers with encoded words, multipart
/// alternative/related/mixed bodies, quoted-printable and base64, character sets and inline
/// pictures referenced as `cid:`.
public enum MIMEMessage {
    public struct Header: Sendable, Equatable {
        /// Lower-cased name ("content-type").
        public let name: String
        public let value: String
    }

    /// One part of a message: its headers and its still-encoded body bytes.
    struct Part {
        var headers: [Header]
        var body: [UInt8]

        func header(_ name: String) -> String? { headers.first { $0.name == name }?.value }

        var contentType: (type: String, params: [String: String]) {
            MIMEMessage.parameters(header("content-type") ?? "text/plain")
        }

        var disposition: (type: String, params: [String: String]) {
            MIMEMessage.parameters(header("content-disposition") ?? "")
        }

        /// The body with its transfer encoding undone.
        var decoded: Data {
            switch (header("content-transfer-encoding") ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
            case "base64": return MIMEMessage.base64(body)
            case "quoted-printable": return MIMEMessage.quotedPrintable(body, header: false)
            default: return Data(body)
            }
        }

        var text: String {
            MailBytes.decode(decoded, charset: contentType.params["charset"])
        }

        var fileName: String? {
            let name = disposition.params["filename"] ?? contentType.params["name"]
            return name.map { MIMEMessage.decodeWords($0) }
        }

        var contentID: String? {
            header("content-id").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t")) }
        }
    }

    public static func isLikelyMessage(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(4096), as: UTF8.self).lowercased()
        return head.contains("from:") || head.contains("subject:") || head.contains("received:") || head.contains("mime-version:")
    }

    /// Reads a whole message.
    public static func parse(_ data: Data) -> EmailMessage {
        let root = part(from: [UInt8](data))
        var m = EmailMessage()
        m.subject = decodeWords(root.header("subject") ?? "")
        m.from = decodeWords(root.header("from") ?? "")
        m.to = decodeWords(root.header("to") ?? "")
        m.cc = decodeWords(root.header("cc") ?? "")
        let date = root.header("date") ?? ""
        m.dateText = date.trimmingCharacters(in: .whitespaces)
        m.date = parseDate(date)
        var collector = Collector()
        collector.walk(root, depth: 0)
        m.html = collector.html
        m.text = collector.text
        // Inline pictures the HTML doesn't use are listed with the attachments instead.
        for inline in collector.inline {
            if let id = inline.contentID, let html = m.html, html.range(of: "cid:\(id)", options: .caseInsensitive) != nil {
                m.inlineParts.append(inline)
            } else {
                collector.attachments.append(inline)
            }
        }
        let names = MailBytes.uniqueNames(collector.attachments.enumerated().map { k, a in
            MailBytes.safeFileName(a.name, fallback: "attachment \(k + 1).\(MailBytes.fileExtension(forMIMEType: a.mimeType))")
        })
        m.attachments = collector.attachments.enumerated().map { k, a in
            var a = a
            a.name = names[k]
            return a
        }
        return m
    }

    /// Picks the body and the attachments out of the part tree.
    struct Collector {
        var html: String?
        var text: String?
        var attachments: [EmailAttachment] = []
        var inline: [EmailAttachment] = []

        mutating func walk(_ p: Part, depth: Int) {
            guard depth < 40 else { return }
            let (type, params) = p.contentType
            let disposition = p.disposition.type
            if type.hasPrefix("multipart/"), let boundary = params["boundary"], !boundary.isEmpty {
                let children = MIMEMessage.split(p.body, boundary: boundary).map(MIMEMessage.part(from:))
                if type == "multipart/alternative" {
                    // The richest version: HTML (or a related group holding it) over text.
                    let rich = children.last { $0.contentType.type == "text/html" || $0.contentType.type.hasPrefix("multipart/") }
                    let plain = children.first { $0.contentType.type == "text/plain" }
                    if let rich { walk(rich, depth: depth + 1) } else if let plain { walk(plain, depth: depth + 1) }
                    // Keep the plain version too, for a text-only fallback.
                    if text == nil, let plain { text = plain.text }
                    // Other versions (a calendar invitation) are kept as attachments.
                    for c in children where c.contentType.type != "text/plain" && c.contentType.type != "text/html"
                        && !c.contentType.type.hasPrefix("multipart/") {
                        add(c, asInline: false)
                    }
                } else {
                    for c in children { walk(c, depth: depth + 1) }
                }
                return
            }
            let isAttachment = disposition == "attachment"
            if !isAttachment, type == "text/html", html == nil {
                html = p.text
                return
            }
            if !isAttachment, type == "text/plain", p.fileName == nil {
                if text == nil { text = p.text } else if html == nil { text! += "\n\n" + p.text }
                return
            }
            let inlinePicture = !isAttachment && p.contentID != nil && type.hasPrefix("image/")
            add(p, asInline: inlinePicture)
        }

        mutating func add(_ p: Part, asInline: Bool) {
            let type = p.contentType.type
            var name = p.fileName ?? ""
            if name.isEmpty, type == "message/rfc822" {
                let inner = MIMEMessage.part(from: [UInt8](p.decoded))
                let subject = MIMEMessage.decodeWords(inner.header("subject") ?? "")
                name = subject.isEmpty ? "" : "\(subject).eml"
            }
            let a = EmailAttachment(name: name, mimeType: type.isEmpty ? "application/octet-stream" : type, data: p.decoded,
                                    contentID: p.contentID)
            if asInline { inline.append(a) } else { attachments.append(a) }
        }
    }

    // MARK: Structure

    /// Splits a part into headers and body at the first blank line.
    static func part(from b: [UInt8]) -> Part {
        var i = 0
        var headerEnd = b.count
        var bodyStart = b.count
        // A part that starts with a blank line has no headers.
        if b.first == 10 { return Part(headers: [], body: Array(b.dropFirst())) }
        if b.count >= 2, b[0] == 13, b[1] == 10 { return Part(headers: [], body: Array(b.dropFirst(2))) }
        while i < b.count {
            if b[i] == 10 {
                if i + 1 < b.count, b[i + 1] == 10 { headerEnd = i; bodyStart = i + 2; break }
                if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { headerEnd = i; bodyStart = i + 3; break }
            }
            i += 1
        }
        let headerText = MailBytes.decode(Data(b[0..<headerEnd]), charset: "utf-8")
        return Part(headers: headers(of: headerText), body: bodyStart < b.count ? Array(b[bodyStart...]) : [])
    }

    /// Header lines, unfolded, with lower-cased names.
    public static func headers(of text: String) -> [Header] {
        var out: [Header] = []
        var name = ""
        var value = ""
        func flush() {
            if !name.isEmpty { out.append(Header(name: name.lowercased(), value: value.trimmingCharacters(in: .whitespaces))) }
            name = ""
            value = ""
        }
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            var line = String(raw)
            if line.hasSuffix("\r") { line.removeLast() }
            if line.isEmpty { continue }
            if line.first == " " || line.first == "\t" {
                value += " " + line.trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            flush()
            name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            value = String(line[line.index(after: colon)...])
        }
        flush()
        return out
    }

    /// The parts of a multipart body.
    static func split(_ body: [UInt8], boundary: String) -> [[UInt8]] {
        let marker = Array(("--" + boundary).utf8)
        var parts: [[UInt8]] = []
        var lineStart = 0
        var partStart: Int?
        var i = 0
        func isMarker(at s: Int) -> Bool {
            guard s + marker.count <= body.count else { return false }
            for k in 0..<marker.count where body[s + k] != marker[k] { return false }
            return true
        }
        while lineStart <= body.count {
            var lineEnd = lineStart
            while lineEnd < body.count, body[lineEnd] != 10 { lineEnd += 1 }
            if isMarker(at: lineStart) {
                let after = lineStart + marker.count
                let closing = after + 1 < body.count && body[after] == UInt8(ascii: "-") && body[after + 1] == UInt8(ascii: "-")
                if let s = partStart {
                    // The line break before the boundary belongs to the boundary.
                    var e = lineStart
                    if e > s, body[e - 1] == 10 { e -= 1 }
                    if e > s, body[e - 1] == 13 { e -= 1 }
                    parts.append(Array(body[s..<max(s, e)]))
                }
                if closing { return parts }
                partStart = min(lineEnd + 1, body.count)
            }
            lineStart = lineEnd + 1
            i += 1
        }
        if let s = partStart, s < body.count { parts.append(Array(body[s...])) }
        return parts
    }

    /// "text/html; charset=\"utf-8\"; name*=UTF-8''r%C3%A9sum%C3%A9.pdf" → type and parameters
    /// (lower-cased names; RFC 2231 continuations and character sets joined and decoded).
    static func parameters(_ value: String) -> (type: String, params: [String: String]) {
        var pieces: [String] = []
        var current = ""
        var quoted = false
        for ch in value {
            if ch == "\"" { quoted.toggle(); current.append(ch); continue }
            if ch == ";" && !quoted { pieces.append(current); current = ""; continue }
            current.append(ch)
        }
        pieces.append(current)
        let type = pieces.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        var plain: [String: String] = [:]
        var extended: [String: [(index: Int, encoded: Bool, value: String)]] = [:]
        for piece in pieces.dropFirst() {
            guard let eq = piece.firstIndex(of: "=") else { continue }
            var key = piece[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            var v = piece[piece.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if v.hasPrefix("\"") && v.hasSuffix("\"") && v.count >= 2 { v = String(v.dropFirst().dropLast()) }
            v = v.replacingOccurrences(of: "\\\"", with: "\"")
            if let star = key.firstIndex(of: "*") {
                let base = String(key[..<star])
                let rest = key[key.index(after: star)...]
                let encoded = rest.hasSuffix("*") || rest.isEmpty
                let index = Int(rest.replacingOccurrences(of: "*", with: "")) ?? 0
                extended[base, default: []].append((index, encoded, v))
                continue
            }
            key = key.trimmingCharacters(in: .whitespaces)
            plain[key] = v
        }
        for (key, list) in extended {
            var charset = "utf-8"
            var bytes: [UInt8] = []
            for (n, item) in list.sorted(by: { $0.index < $1.index }).enumerated() {
                var v = item.value
                if item.encoded {
                    if n == 0 {
                        let parts = v.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
                        if parts.count == 3 {
                            charset = parts[0].isEmpty ? "utf-8" : String(parts[0])
                            v = String(parts[2])
                        }
                    }
                    bytes += percentDecoded(v)
                } else {
                    bytes += Array(v.utf8)
                }
            }
            plain[key] = MailBytes.decode(Data(bytes), charset: charset)
        }
        return (type, plain)
    }

    static func percentDecoded(_ s: String) -> [UInt8] {
        let b = Array(s.utf8)
        var out: [UInt8] = []
        var i = 0
        while i < b.count {
            if b[i] == UInt8(ascii: "%"), i + 2 < b.count, let v = hexValue(b[i + 1], b[i + 2]) {
                out.append(v)
                i += 3
            } else {
                out.append(b[i])
                i += 1
            }
        }
        return out
    }

    // MARK: Encodings

    static func hexValue(_ a: UInt8, _ b: UInt8) -> UInt8? {
        func h(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 65...70: return c - 55
            case 97...102: return c - 87
            default: return nil
            }
        }
        guard let x = h(a), let y = h(b) else { return nil }
        return x << 4 | y
    }

    /// Base64 that tolerates line breaks, spaces and missing padding.
    static func base64(_ body: [UInt8]) -> Data {
        var clean = body.filter { c in
            (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 43 || c == 47
        }
        while clean.count % 4 != 0 { clean.append(UInt8(ascii: "=")) }
        if clean.count % 4 == 0, let d = Data(base64Encoded: Data(clean)) { return d }
        // A broken last group: drop it.
        clean = Array(clean.prefix(clean.count - 4))
        return Data(base64Encoded: Data(clean)) ?? Data()
    }

    /// Quoted-printable (RFC 2045). In headers (`header: true`), "_" is a space.
    static func quotedPrintable(_ body: [UInt8], header: Bool) -> Data {
        var out: [UInt8] = []
        out.reserveCapacity(body.count)
        var i = 0
        while i < body.count {
            let c = body[i]
            if c == UInt8(ascii: "=") {
                if i + 2 < body.count, let v = hexValue(body[i + 1], body[i + 2]) {
                    out.append(v)
                    i += 3
                    continue
                }
                // A soft line break: "=" at the end of a line (maybe with trailing spaces).
                var j = i + 1
                while j < body.count, body[j] == 32 || body[j] == 9 { j += 1 }
                if j < body.count, body[j] == 13 { j += 1 }
                if j < body.count, body[j] == 10 { i = j + 1; continue }
                if j >= body.count { break }
                out.append(c)
                i += 1
            } else if header && c == UInt8(ascii: "_") {
                out.append(32)
                i += 1
            } else {
                out.append(c)
                i += 1
            }
        }
        return Data(out)
    }

    /// Decodes RFC 2047 encoded words ("=?utf-8?B?…?=", "=?iso-8859-1?Q?…?="). Whitespace between
    /// two encoded words is dropped, as the standard says.
    public static func decodeWords(_ text: String) -> String {
        guard text.contains("=?") else { return text }
        var out = ""
        var rest = Substring(text)
        var pendingSpace = ""
        var lastWasEncoded = false
        while let start = rest.range(of: "=?") {
            let before = rest[..<start.lowerBound]
            // =?charset?enc?text?=
            let afterStart = rest[start.upperBound...]
            guard let q1 = afterStart.firstIndex(of: "?") else { break }
            let charset = afterStart[..<q1]
            let afterCharset = afterStart[afterStart.index(after: q1)...]
            guard let q2 = afterCharset.firstIndex(of: "?") else { break }
            let encoding = afterCharset[..<q2].uppercased()
            let afterEncoding = afterCharset[afterCharset.index(after: q2)...]
            guard let end = afterEncoding.range(of: "?="), encoding == "B" || encoding == "Q" else {
                out += before + "=?"
                rest = afterStart
                lastWasEncoded = false
                continue
            }
            let payload = Array(afterEncoding[..<end.lowerBound].utf8)
            let bytes = encoding == "B" ? base64(payload) : quotedPrintable(payload, header: true)
            // RFC 2231 language suffix: "utf-8*en".
            let cs = charset.split(separator: "*").first.map(String.init) ?? String(charset)
            let decoded = MailBytes.decode(bytes, charset: cs)
            if lastWasEncoded && before.allSatisfy({ $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" }) {
                // Adjacent encoded words join without the space between them.
            } else {
                out += pendingSpace + before
            }
            pendingSpace = ""
            out += decoded
            lastWasEncoded = true
            rest = afterEncoding[end.upperBound...]
        }
        out += rest
        return out
    }

    /// RFC 5322 dates ("Tue, 3 Dec 2026 09:12:00 +0000", with or without the weekday or seconds,
    /// and old zone names like "GMT" or "PST").
    public static func parseDate(_ text: String) -> Date? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let paren = s.firstIndex(of: "(") { s = String(s[..<paren]).trimmingCharacters(in: .whitespaces) }
        if let comma = s.firstIndex(of: ",") { s = String(s[s.index(after: comma)...]).trimmingCharacters(in: .whitespaces) }
        let zones = ["UT": "+0000", "UTC": "+0000", "GMT": "+0000", "Z": "+0000", "EST": "-0500", "EDT": "-0400", "CST": "-0600",
                     "CDT": "-0500", "MST": "-0700", "MDT": "-0600", "PST": "-0800", "PDT": "-0700"]
        var parts = s.split(separator: " ").map(String.init)
        if let last = parts.last, let z = zones[last.uppercased()] { parts[parts.count - 1] = z }
        if let last = parts.last, !(last.hasPrefix("+") || last.hasPrefix("-")) { parts.append("+0000") }
        s = parts.joined(separator: " ")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        let shortYear = parts.count > 2 && parts[2].count == 2
        let formats = shortYear ? ["d MMM yy HH:mm:ss Z", "d MMM yy HH:mm Z"] : ["d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm Z"]
        for format in formats {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}
