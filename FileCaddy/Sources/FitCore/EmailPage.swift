import Foundation

/// The page Email to PDF prints: a header block (subject, from, to, cc, date), the attachment
/// list, then the message body. Inline pictures are embedded; pictures stored online are never
/// fetched (they would tell the sender the message was opened).
public enum EmailPage {
    public struct Result: Sendable {
        public var html: String
        /// Pictures that point at the internet and were left out.
        public var remoteImages: Int
    }

    public static func html(for m: EmailMessage, dateStyle: (Date) -> String) -> Result {
        var remote = 0
        var body: String
        var styles = ""
        if let html = m.html, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var page = html
            page = removeElements("script", from: page)
            page = removeElements("iframe", from: page)
            page = removeElements("object", from: page)
            page = removeElements("title", from: page)
            page = page.replacingOccurrences(of: "<meta[^>]*http-equiv[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
            styles = elements("style", in: page).joined(separator: "\n")
            page = removeElements("style", from: page)
            if let open = page.range(of: "<body", options: .caseInsensitive),
               let start = page[open.upperBound...].firstIndex(of: ">") {
                let end = page.range(of: "</body>", options: [.caseInsensitive, .backwards])?.lowerBound ?? page.endIndex
                if start < end { page = String(page[page.index(after: start)..<end]) }
            } else {
                page = removeElements("head", from: page)
                page = page.replacingOccurrences(of: "</?html[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
            }
            page = embedInlinePictures(page, parts: m.inlineParts)
            let blocked = blockRemotePictures(page)
            page = blocked.html
            remote = blocked.count
            body = "<div class=\"mail-html\">\(page)</div>"
        } else {
            let text = m.text ?? ""
            body = "<div class=\"mail-text\">\(linkified(PackageXML.escape(text)))</div>"
        }

        var rows: [(String, String)] = []
        rows.append(("From", m.from))
        if !m.to.isEmpty { rows.append(("To", m.to)) }
        if !m.cc.isEmpty { rows.append(("Cc", m.cc)) }
        if let d = m.date { rows.append(("Date", dateStyle(d))) } else if !m.dateText.isEmpty { rows.append(("Date", m.dateText)) }
        if !m.attachments.isEmpty {
            let list = m.attachments.map { "\(PackageXML.escape($0.name)) <span class=\"size\">(\(ByteSize.format(Int64($0.data.count))))</span>" }
            rows.append(("Attached", list.joined(separator: "<br>")))
        }
        let table = rows.filter { !$0.1.isEmpty }.map { label, value in
            let shown = label == "Attached" ? value : PackageXML.escape(value)
            return "<tr><th>\(label)</th><td>\(shown)</td></tr>"
        }.joined()
        let subject = m.subject.isEmpty ? "(No subject)" : m.subject

        let page = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(PackageXML.escape(subject))</title>
        <style>
        body { font: 13px -apple-system, Helvetica, Arial, sans-serif; color: #111; margin: 0; }
        .mail-head { border-bottom: 1px solid #ccc; padding: 0 0 12px; margin: 0 0 18px; }
        .mail-head h1 { font-size: 19px; margin: 0 0 10px; font-weight: 600; }
        .mail-head table { border-collapse: collapse; }
        .mail-head th { text-align: left; vertical-align: top; color: #666; font-weight: 500; padding: 2px 14px 2px 0; white-space: nowrap; }
        .mail-head td { padding: 2px 0; word-break: break-word; }
        .mail-head .size { color: #888; }
        .mail-text { white-space: pre-wrap; word-wrap: break-word; font: 13px Menlo, monospace; }
        .mail-html img { max-width: 100%; height: auto; }
        .mail-html { word-wrap: break-word; }
        </style>
        <style>\(styles)</style>
        </head><body>
        <div class="mail-head"><h1>\(PackageXML.escape(subject))</h1><table>\(table)</table></div>
        \(body)
        </body></html>
        """
        return Result(html: page, remoteImages: remote)
    }

    /// The contents of every `<name>…</name>` element.
    static func elements(_ name: String, in html: String) -> [String] {
        var out: [String] = []
        var rest = html[...]
        while let open = rest.range(of: "<\(name)", options: .caseInsensitive) {
            guard let tagEnd = rest[open.upperBound...].firstIndex(of: ">") else { break }
            guard let close = rest[tagEnd...].range(of: "</\(name)>", options: .caseInsensitive) else { break }
            out.append(String(rest[rest.index(after: tagEnd)..<close.lowerBound]))
            rest = rest[close.upperBound...]
        }
        return out
    }

    /// The page without any `<name …>…</name>` element (or a lone `<name …>` tag).
    static func removeElements(_ name: String, from html: String) -> String {
        var out = html.replacingOccurrences(of: "<\(name)\\b[^>]*>[\\s\\S]*?</\(name)\\s*>", with: "",
                                            options: [.regularExpression, .caseInsensitive])
        out = out.replacingOccurrences(of: "<\(name)\\b[^>]*/?>", with: "", options: [.regularExpression, .caseInsensitive])
        return out
    }

    /// `cid:` addresses replaced with the pictures themselves, as data: addresses.
    static func embedInlinePictures(_ html: String, parts: [EmailAttachment]) -> String {
        var out = html
        for p in parts {
            guard let id = p.contentID, !id.isEmpty else { continue }
            let uri = "data:\(p.mimeType);base64,\(p.data.base64EncodedString())"
            out = out.replacingOccurrences(of: "cid:\(id)", with: uri, options: .caseInsensitive)
        }
        return out
    }

    /// Picture addresses on the internet emptied (`<img src="https://…">`, `background="http…"`,
    /// CSS `url(http…)`). Returns the page and how many were left out.
    static func blockRemotePictures(_ html: String) -> (html: String, count: Int) {
        var count = 0
        var out = ""
        var rest = html[...]
        let pattern = "(src|background|srcset|poster)\\s*=\\s*([\"']?)\\s*(https?:|//)"
        while let match = rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
            let quote: Character? = {
                let text = rest[match]
                if text.contains("\"") { return "\"" }
                if text.contains("'") { return "'" }
                return nil
            }()
            out += rest[..<match.lowerBound]
            let attribute = rest[match].prefix { $0 != "=" && $0 != " " }
            // Skip to the end of the value.
            var end = match.upperBound
            if let q = quote {
                end = rest[match.upperBound...].firstIndex(of: q) ?? rest.endIndex
                if end < rest.endIndex { end = rest.index(after: end) }
            } else {
                end = rest[match.upperBound...].firstIndex { $0 == " " || $0 == ">" || $0 == "\t" || $0 == "\n" } ?? rest.endIndex
            }
            out += "data-blocked-\(attribute)=\"\""
            count += 1
            rest = rest[end...]
        }
        out += rest
        let css = "url\\(\\s*['\"]?\\s*(https?:|//)[^)]*\\)"
        let cssCount = out.components(separatedBy: "url(").count - 1
        if cssCount > 0 {
            let before = out
            out = out.replacingOccurrences(of: css, with: "none", options: [.regularExpression, .caseInsensitive])
            if before != out {
                count += before.regexMatchCount(css)
            }
        }
        return (out, count)
    }

    /// Web addresses in plain text made into links (shown in the PDF, clickable there too).
    static func linkified(_ escaped: String) -> String {
        escaped.replacingOccurrences(of: "(https?://[^\\s<>&\"]+)", with: "<a href=\"$1\">$1</a>", options: .regularExpression)
    }
}

extension String {
    /// How many times a regular expression matches.
    fileprivate func regexMatchCount(_ pattern: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        return re.numberOfMatches(in: self, range: NSRange(location: 0, length: (self as NSString).length))
    }
}
