import Foundation

/// What goes inside a QR code, and lists of them, for QR Code Maker. Plain Foundation, so it is
/// tested on Linux too. The pixels come from Core Image in FitTools; `QRMatrix` turns them into SVG.
public enum QRContent {
    public struct Entry: Sendable, Equatable {
        /// The exact text stored in the code.
        public var payload: String
        /// File name for its image, without extension.
        public var name: String

        public init(payload: String, name: String) {
            self.payload = payload
            self.name = name
        }
    }

    /// The most a QR code holds (version 40, lowest error correction, bytes).
    public static let maxBytes = 2_953
    /// Codes made from one list, at most.
    public static let maxEntries = 1_000
    /// Text typed into the app: always one code, whatever its lines.
    public static let typedExtension = "qrtext"

    // MARK: Wi-Fi and contacts

    /// What phones read as "join this network". `security` is WPA (also WPA2 and WPA3), WEP or
    /// none; no password means an open network.
    public static func wifi(ssid: String, password: String, security: String = "WPA", hidden: Bool = false) -> String {
        let kind: String
        switch security.trimmingCharacters(in: .whitespaces).uppercased() {
        case _ where password.isEmpty: kind = "nopass"
        case "WEP": kind = "WEP"
        case "NONE", "NOPASS", "OPEN", "": kind = password.isEmpty ? "nopass" : "WPA"
        default: kind = "WPA"
        }
        var s = "WIFI:T:\(kind);S:\(escapeWiFi(ssid));"
        if kind != "nopass" { s += "P:\(escapeWiFi(password));" }
        if hidden { s += "H:true;" }
        return s + ";"
    }

    static func escapeWiFi(_ s: String) -> String {
        var out = ""
        for c in s {
            if "\\;,:\"".contains(c) { out.append("\\") }
            out.append(c)
        }
        return out
    }

    /// A contact card (vCard 3.0), which the iPhone and Android cameras offer to add to Contacts.
    public static func contact(name: String, phone: String = "", email: String = "", organisation: String = "",
                               url: String = "", address: String = "") -> String {
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let full = clean(name)
        var parts = full.split(separator: " ").map(String.init)
        let last = parts.count > 1 ? parts.removeLast() : ""
        let first = parts.joined(separator: " ")
        var lines = ["BEGIN:VCARD", "VERSION:3.0", "N:\(escapeVCard(last));\(escapeVCard(first));;;", "FN:\(escapeVCard(full))"]
        if !clean(organisation).isEmpty { lines.append("ORG:\(escapeVCard(clean(organisation)))") }
        if !clean(phone).isEmpty { lines.append("TEL;TYPE=CELL:\(escapeVCard(clean(phone)))") }
        if !clean(email).isEmpty { lines.append("EMAIL:\(escapeVCard(clean(email)))") }
        if !clean(url).isEmpty { lines.append("URL:\(escapeVCard(clean(url)))") }
        if !clean(address).isEmpty { lines.append("ADR:;;\(escapeVCard(clean(address)));;;;") }
        lines.append("END:VCARD")
        return lines.joined(separator: "\r\n")
    }

    static func escapeVCard(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    // MARK: Lists

    /// The codes in a dropped file. A .vcf gives one code per contact; a .csv or .tsv one per row
    /// (see `entries(inTable:)`); anything else one per line, or the whole text as one code when
    /// `onePerLine` is off.
    public static func entries(in text: String, fileExtension: String, onePerLine: Bool, baseName: String) throws -> [Entry] {
        let ext = fileExtension.lowercased()
        var result: [Entry]
        switch ext {
        case "vcf", "vcard":
            result = contacts(in: text)
        case "csv", "tsv":
            let table = CSV.parse(text, delimiter: ext == "tsv" ? "\t" : nil)
            result = entries(inTable: [table.header] + table.rows)
        case typedExtension:
            let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
            result = whole.isEmpty ? [] : [Entry(payload: whole, name: baseName)]
        default:
            if onePerLine {
                result = text.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .map { Entry(payload: $0, name: name(for: $0)) }
            } else {
                let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
                result = whole.isEmpty ? [] : [Entry(payload: whole, name: baseName)]
            }
        }
        if result.count == 1, ext != "csv", ext != "tsv" { result[0].name = baseName }
        guard result.count <= maxEntries else {
            throw ToolFailure("That's \(result.count) codes; one list can make at most \(maxEntries).",
                              suggestion: "Split the list into smaller files.")
        }
        for entry in result where entry.payload.utf8.count > maxBytes {
            throw ToolFailure("“\(String(entry.payload.prefix(40)))…” is too long for a QR code (\(entry.payload.utf8.count) bytes; the most is \(maxBytes)).",
                              suggestion: "Shorten it, or put it on a web page and make a code for the link.")
        }
        return result
    }

    /// Rows of a spreadsheet. With a header row, columns are found by name: Wi-Fi (ssid,
    /// password, security, hidden), plain content (content, text, url, link, data, value) or a
    /// contact (name, phone, email, organisation, website, address). A name, file name or label
    /// column names the images. Without a known header, the first column is the content and the
    /// second, if any, the file name.
    public static func entries(inTable rows: [[String]]) -> [Entry] {
        guard let header = rows.first else { return [] }
        let keys = header.map { $0.trimmingCharacters(in: .whitespaces).lowercased().filter { $0.isLetter } }
        func column(_ names: [String]) -> Int? {
            for n in names { if let i = keys.firstIndex(of: n) { return i } }
            return nil
        }
        func value(_ row: [String], _ i: Int?) -> String {
            guard let i, i < row.count else { return "" }
            return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let fileColumn = column(["filename", "file", "label", "title"])
        let body = Array(rows.dropFirst())

        if let ssid = column(["ssid", "network", "networkname", "wifi", "wifiname"]) {
            let password = column(["password", "pass", "key", "passphrase"])
            let security = column(["security", "type", "encryption", "auth"])
            let hidden = column(["hidden"])
            return body.compactMap { row in
                let name = value(row, ssid)
                guard !name.isEmpty else { return nil }
                let isHidden = ["yes", "true", "1", "y"].contains(value(row, hidden).lowercased())
                let sec = value(row, security)
                let payload = wifi(ssid: name, password: value(row, password), security: sec.isEmpty ? "WPA" : sec, hidden: isHidden)
                let label = value(row, fileColumn)
                return Entry(payload: payload, name: label.isEmpty ? "Wi-Fi \(name)" : label)
            }
        }
        if let content = column(["content", "text", "url", "link", "data", "value", "payload", "qr", "qrcode", "address", "website"]),
           column(["phone", "email", "mobile", "tel", "telephone"]) == nil {
            let nameColumn = fileColumn ?? column(["name"])
            return body.compactMap { row in
                let text = value(row, content)
                guard !text.isEmpty else { return nil }
                let label = value(row, nameColumn)
                return Entry(payload: text, name: label.isEmpty ? name(for: text) : label)
            }
        }
        let nameColumn = column(["name", "fullname", "contact", "person"])
        let phone = column(["phone", "mobile", "tel", "telephone", "phonenumber", "mobilenumber"])
        let email = column(["email", "emailaddress", "mail"])
        if nameColumn != nil || phone != nil || email != nil {
            let org = column(["organisation", "organization", "company", "org"])
            let site = column(["website", "url", "web", "link"])
            let address = column(["address", "postaladdress"])
            return body.compactMap { row in
                let n = value(row, nameColumn), p = value(row, phone), e = value(row, email)
                guard !(n.isEmpty && p.isEmpty && e.isEmpty) else { return nil }
                let payload = contact(name: n, phone: p, email: e, organisation: value(row, org), url: value(row, site),
                                      address: value(row, address))
                let label = value(row, fileColumn)
                return Entry(payload: payload, name: !label.isEmpty ? label : (n.isEmpty ? name(for: p.isEmpty ? e : p) : n))
            }
        }
        // No header we know: every row is data.
        return rows.compactMap { row in
            let text = value(row, 0)
            guard !text.isEmpty else { return nil }
            let label = value(row, 1)
            return Entry(payload: text, name: label.isEmpty ? name(for: text) : label)
        }
    }

    /// One code per vCard in a contacts file, each kept exactly as written.
    static func contacts(in text: String) -> [Entry] {
        var result: [Entry] = []
        var current: [String]?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let upper = line.trimmingCharacters(in: .whitespaces).uppercased()
            if upper == "BEGIN:VCARD" { current = [line.trimmingCharacters(in: .whitespaces)]; continue }
            guard current != nil else { continue }
            if line.isEmpty { continue }
            current?.append(line)
            if upper == "END:VCARD", let card = current {
                let payload = card.joined(separator: "\r\n")
                result.append(Entry(payload: payload, name: name(for: payload)))
                current = nil
            }
        }
        return result
    }

    // MARK: Names

    /// A short file name for a code: the network for Wi-Fi, the person for a contact, the site
    /// and page for a link, else the start of the text.
    public static func name(for payload: String) -> String {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.uppercased().hasPrefix("WIFI:"), let ssid = field("S", inWiFi: text), !ssid.isEmpty {
            return "Wi-Fi " + safe(ssid)
        }
        if text.uppercased().hasPrefix("BEGIN:VCARD") {
            for line in text.components(separatedBy: .newlines) where line.uppercased().hasPrefix("FN:") || line.uppercased().hasPrefix("FN;") {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let fn = String(line[line.index(after: colon)...]).replacingOccurrences(of: "\\,", with: ",")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !fn.isEmpty { return safe(fn) }
            }
            return "Contact"
        }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://"), let url = URL(string: text), url.host != nil {
            return WebLinks.fileName(for: url)
        }
        for prefix in ["mailto:", "tel:", "sms:", "smsto:"] where lower.hasPrefix(prefix) {
            let rest = String(text.dropFirst(prefix.count)).split(separator: "?").first.map(String.init) ?? ""
            if !rest.isEmpty { return safe(rest) }
        }
        let firstLine = text.components(separatedBy: .newlines).first ?? text
        let words = firstLine.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let s = safe(String(words.prefix(40)))
        return s.isEmpty ? "QR code" : s
    }

    /// A field of a WIFI: string, unescaped.
    static func field(_ key: String, inWiFi text: String) -> String? {
        let body = text.dropFirst(5)
        var parts: [String] = []
        var current = ""
        var escaped = false
        for c in body {
            if escaped { current.append(c); escaped = false; continue }
            if c == "\\" { escaped = true; continue }
            if c == ";" { parts.append(current); current = ""; continue }
            current.append(c)
        }
        for part in parts where part.hasPrefix(key + ":") {
            return String(part.dropFirst(key.count + 1))
        }
        return nil
    }

    static func safe(_ s: String) -> String {
        let cleaned = s.map { "/:\\?%*|\"<>\n\r\t".contains($0) ? "-" : $0 }
        var out = String(cleaned).trimmingCharacters(in: .whitespaces)
        while out.hasPrefix(".") { out.removeFirst() }
        return String(out.prefix(80))
    }
}

/// A QR code's modules, top row first: `true` is dark.
public struct QRMatrix: Sendable, Equatable {
    public let size: Int
    public let modules: [Bool]

    public init(size: Int, modules: [Bool]) {
        precondition(modules.count == size * size)
        self.size = size
        self.modules = modules
    }

    public subscript(x x: Int, y y: Int) -> Bool { modules[y * size + x] }

    /// The symbol inside a rendered bitmap with one pixel per module (Core Image's QR generator
    /// output, which has a margin of its own): the box around the dark pixels, which the three
    /// finder patterns fix exactly. Nil if that box isn't square or isn't a QR code size.
    public static func trimmed(dark: [Bool], width: Int, height: Int) -> QRMatrix? {
        guard dark.count == width * height else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where dark[y * width + x] {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        let w = maxX - minX + 1, h = maxY - minY + 1
        guard w == h, w >= 21, (w - 21) % 4 == 0 else { return nil }
        var modules: [Bool] = []
        modules.reserveCapacity(w * w)
        for y in minY...maxY {
            for x in minX...maxX { modules.append(dark[y * width + x]) }
        }
        return QRMatrix(size: w, modules: modules)
    }

    /// The code as an SVG: `margin` light modules around it (4 is the standard quiet zone), one
    /// path of dark runs, and a background unless `background` is nil (transparent).
    /// `pixels` sets the width and height the SVG asks for.
    public func svg(margin: Int = 4, foreground: String = "#000000", background: String? = "#FFFFFF", pixels: Int? = nil) -> String {
        let total = size + 2 * max(0, margin)
        let m = max(0, margin)
        var d = ""
        for y in 0..<size {
            var x = 0
            while x < size {
                guard self[x: x, y: y] else { x += 1; continue }
                let start = x
                while x < size && self[x: x, y: y] { x += 1 }
                d += "M\(start + m) \(y + m)h\(x - start)v1h-\(x - start)z"
            }
        }
        let side = pixels.map(String.init) ?? String(total * 8)
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        s += "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(total) \(total)\" width=\"\(side)\" height=\"\(side)\" shape-rendering=\"crispEdges\">\n"
        if let background { s += "<rect width=\"\(total)\" height=\"\(total)\" fill=\"\(background)\"/>\n" }
        s += "<path fill=\"\(foreground)\" d=\"\(d)\"/>\n</svg>\n"
        return s
    }
}
