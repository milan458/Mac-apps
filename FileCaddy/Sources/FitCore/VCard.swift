import Foundation

/// Convert Contacts: vCard (2.1, 3.0 and 4.0) read and written by hand, so it behaves the same
/// everywhere and keeps every card's original text for splitting and merging. CSV uses the
/// column layouts Google Contacts and Outlook import and export.
public enum VCard {
    public struct Labeled: Sendable, Equatable {
        /// "home", "work", "mobile", "other", …
        public var label: String
        public var value: String
        public init(_ label: String, _ value: String) {
            self.label = label
            self.value = value
        }
    }

    public struct Address: Sendable, Equatable {
        public var label = "home"
        public var poBox = "", extended = "", street = "", city = "", region = "", postalCode = "", country = ""
        public init() {}
        public var isEmpty: Bool { [poBox, extended, street, city, region, postalCode, country].allSatisfy(\.isEmpty) }
        /// One line per part, as an address label would show it.
        public var formatted: String {
            [street, extended, poBox, [city, region, postalCode].filter { !$0.isEmpty }.joined(separator: " "), country]
                .filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    public struct Contact: Sendable, Equatable {
        public var fullName = ""
        public var prefix = "", firstName = "", middleName = "", lastName = "", suffix = ""
        public var nickname = ""
        public var organization = "", department = "", title = ""
        public var phones: [Labeled] = []
        public var emails: [Labeled] = []
        public var addresses: [Address] = []
        public var urls: [Labeled] = []
        public var birthday = ""
        public var note = ""
        public var categories: [String] = []
        /// The card exactly as it was in the file (empty for contacts made from CSV).
        public var original = ""
        public init() {}

        /// The name to show and to name files by.
        public var displayName: String {
            if !fullName.isEmpty { return fullName }
            let parts = [prefix, firstName, middleName, lastName, suffix].filter { !$0.isEmpty }.joined(separator: " ")
            if !parts.isEmpty { return parts }
            if !organization.isEmpty { return organization }
            return emails.first?.value ?? phones.first?.value ?? ""
        }

        public var isEmpty: Bool {
            displayName.isEmpty && phones.isEmpty && emails.isEmpty && addresses.isEmpty && note.isEmpty
        }

        /// For spotting the same person twice: name plus first email or phone, ignoring case and spaces.
        public var identity: String {
            let digits = phones.first.map { $0.value.filter { $0.isNumber } } ?? ""
            return [displayName.lowercased(), emails.first?.value.lowercased() ?? "", digits]
                .joined(separator: "|").replacingOccurrences(of: " ", with: "")
        }
    }

    // MARK: Reading

    /// The cards in a .vcf file's text, in order.
    public static func parse(_ text: String) -> [Contact] {
        var contacts: [Contact] = []
        var current: [String] = []
        var rawLines: [String] = []
        var inside = false
        for line in unfold(text) {
            let upper = line.uppercased()
            if upper.hasPrefix("BEGIN:VCARD") {
                inside = true
                current = []
                rawLines = [line]
                continue
            }
            guard inside else { continue }
            rawLines.append(line)
            if upper.hasPrefix("END:VCARD") {
                var c = contact(from: current)
                c.original = rawLines.joined(separator: "\r\n") + "\r\n"
                contacts.append(c)
                inside = false
                continue
            }
            current.append(line)
        }
        return contacts
    }

    /// Joins folded lines (a line starting with a space or tab continues the one before) and
    /// quoted-printable soft breaks ("=" at the end of a line).
    static func unfold(_ text: String) -> [String] {
        let normalised = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [String] = []
        var joiningSoftBreak = false
        for piece in normalised.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(piece)
            if joiningSoftBreak, !out.isEmpty {
                out[out.count - 1].removeLast() // the soft break's "="
                out[out.count - 1] += line
                joiningSoftBreak = out[out.count - 1].hasSuffix("=") && isQuotedPrintable(out[out.count - 1])
                continue
            }
            if let first = line.first, first == " " || first == "\t", !out.isEmpty {
                line.removeFirst()
                out[out.count - 1] += line
            } else {
                if line.isEmpty { continue }
                out.append(line)
            }
            joiningSoftBreak = out[out.count - 1].hasSuffix("=") && isQuotedPrintable(out[out.count - 1])
        }
        if out.last.map({ isQuotedPrintable($0) && $0.hasSuffix("=") }) == true {
            out[out.count - 1].removeLast()
        }
        return out
    }

    static func isQuotedPrintable(_ line: String) -> Bool {
        guard let colon = line.firstIndex(of: ":") else { return false }
        return line[..<colon].uppercased().contains("QUOTED-PRINTABLE")
    }

    struct Property {
        var name: String
        var params: [String: [String]]
        var types: [String]
        var value: String
    }

    static func property(_ line: String) -> Property? {
        guard let colon = colonIndex(line) else { return nil }
        let head = line[..<colon]
        let rawValue = String(line[line.index(after: colon)...])
        var pieces = splitUnquoted(String(head), on: ";")
        guard !pieces.isEmpty else { return nil }
        var name = pieces.removeFirst().uppercased()
        if let dot = name.lastIndex(of: ".") { name = String(name[name.index(after: dot)...]) }
        var params: [String: [String]] = [:]
        var types: [String] = []
        for p in pieces {
            if let eq = p.firstIndex(of: "=") {
                let key = p[..<eq].uppercased()
                let values = p[p.index(after: eq)...].split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                params[key, default: []] += values
                if key == "TYPE" { types += values.map { $0.lowercased() } }
            } else {
                // vCard 2.1: bare "HOME", "QUOTED-PRINTABLE", "CHARSET" style parameters.
                let bare = p.uppercased()
                if bare == "QUOTED-PRINTABLE" || bare == "BASE64" || bare == "B" {
                    params["ENCODING", default: []].append(bare)
                } else {
                    types.append(p.lowercased())
                }
            }
        }
        var value = rawValue
        if params["ENCODING"]?.contains(where: { $0.uppercased() == "QUOTED-PRINTABLE" }) == true {
            value = decodeQuotedPrintable(value, charset: params["CHARSET"]?.first)
        }
        return Property(name: name, params: params, types: types, value: value)
    }

    /// The colon that ends the property name and parameters (not one inside a quoted parameter).
    static func colonIndex(_ line: String) -> String.Index? {
        var inQuotes = false
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if c == "\"" { inQuotes.toggle() } else if c == ":" && !inQuotes { return i }
            i = line.index(after: i)
        }
        return nil
    }

    static func splitUnquoted(_ s: String, on separator: Character) -> [String] {
        var out: [String] = []
        var current = ""
        var inQuotes = false
        for c in s {
            if c == "\"" { inQuotes.toggle() }
            if c == separator && !inQuotes {
                out.append(current)
                current = ""
            } else {
                current.append(c)
            }
        }
        out.append(current)
        return out
    }

    static func decodeQuotedPrintable(_ s: String, charset: String?) -> String {
        var bytes: [UInt8] = []
        let u = Array(s.utf8)
        var i = 0
        while i < u.count {
            if u[i] == UInt8(ascii: "="), i + 2 < u.count,
               let v = UInt8(String(decoding: u[(i + 1)...(i + 2)], as: UTF8.self), radix: 16) {
                bytes.append(v)
                i += 3
            } else {
                bytes.append(u[i])
                i += 1
            }
        }
        let lower = (charset ?? "utf-8").lowercased()
        if lower.contains("8859") || lower.contains("1252") || lower.contains("latin") {
            return CSV.windowsLatin1(Data(bytes))
        }
        return String(data: Data(bytes), encoding: .utf8) ?? CSV.windowsLatin1(Data(bytes))
    }

    /// Splits a structured value on unescaped semicolons, then unescapes each part.
    static func components(_ value: String) -> [String] {
        var out: [String] = []
        var current = ""
        var escape = false
        for c in value {
            if escape {
                current.append("\\")
                current.append(c)
                escape = false
            } else if c == "\\" {
                escape = true
            } else if c == ";" {
                out.append(unescape(current))
                current = ""
            } else {
                current.append(c)
            }
        }
        if escape { current.append("\\") }
        out.append(unescape(current))
        return out
    }

    static func unescape(_ s: String) -> String {
        var out = ""
        var escape = false
        for c in s {
            if escape {
                switch c {
                case "n", "N": out.append("\n")
                default: out.append(c)
                }
                escape = false
            } else if c == "\\" {
                escape = true
            } else {
                out.append(c)
            }
        }
        if escape { out.append("\\") }
        return out
    }

    static func label(_ types: [String], kind: String) -> String {
        let t = Set(types.map { $0.lowercased() })
        if kind == "tel" {
            if t.contains("cell") || t.contains("mobile") || t.contains("iphone") { return "mobile" }
            if t.contains("fax") { return t.contains("home") ? "home fax" : "work fax" }
            if t.contains("pager") { return "pager" }
            if t.contains("main") { return "main" }
        }
        if t.contains("home") { return "home" }
        if t.contains("work") { return "work" }
        if kind == "url", t.contains("homepage") { return "homepage" }
        return "other"
    }

    static func contact(from lines: [String]) -> Contact {
        var c = Contact()
        for line in lines {
            guard let p = property(line) else { continue }
            switch p.name {
            case "FN": c.fullName = unescape(p.value)
            case "N":
                let parts = components(p.value)
                func part(_ i: Int) -> String { i < parts.count ? parts[i] : "" }
                c.lastName = part(0)
                c.firstName = part(1)
                c.middleName = part(2)
                c.prefix = part(3)
                c.suffix = part(4)
            case "NICKNAME": c.nickname = unescape(p.value)
            case "ORG":
                let parts = components(p.value)
                c.organization = parts.first ?? ""
                c.department = parts.dropFirst().filter { !$0.isEmpty }.joined(separator: ", ")
            case "TITLE": c.title = unescape(p.value)
            case "TEL":
                var v = unescape(p.value)
                if v.lowercased().hasPrefix("tel:") { v = String(v.dropFirst(4)) }
                if !v.isEmpty { c.phones.append(Labeled(label(p.types, kind: "tel"), v)) }
            case "EMAIL":
                let v = unescape(p.value)
                if !v.isEmpty { c.emails.append(Labeled(label(p.types, kind: "email"), v)) }
            case "ADR":
                let parts = components(p.value)
                func part(_ i: Int) -> String { i < parts.count ? parts[i] : "" }
                var a = Address()
                a.label = label(p.types, kind: "adr")
                a.poBox = part(0)
                a.extended = part(1)
                a.street = part(2)
                a.city = part(3)
                a.region = part(4)
                a.postalCode = part(5)
                a.country = part(6)
                if !a.isEmpty { c.addresses.append(a) }
            case "URL":
                let v = unescape(p.value)
                if !v.isEmpty { c.urls.append(Labeled(label(p.types, kind: "url"), v)) }
            case "BDAY": c.birthday = unescape(p.value)
            case "NOTE": c.note = unescape(p.value)
            case "CATEGORIES":
                c.categories = splitUnescaped(p.value, on: ",").map(unescape).filter { !$0.isEmpty }
            default: break
            }
        }
        return c
    }

    static func splitUnescaped(_ s: String, on separator: Character) -> [String] {
        var out: [String] = []
        var current = ""
        var escape = false
        for c in s {
            if escape {
                current.append("\\")
                current.append(c)
                escape = false
            } else if c == "\\" {
                escape = true
            } else if c == separator {
                out.append(current)
                current = ""
            } else {
                current.append(c)
            }
        }
        out.append(current)
        return out
    }

    // MARK: Writing

    public enum Version: String, Sendable {
        case v3 = "3.0", v4 = "4.0"
    }

    /// One card. Long lines are folded at 75 bytes, never inside a character.
    public static func format(_ c: Contact, version: Version = .v3) -> String {
        var lines = ["BEGIN:VCARD", "VERSION:\(version.rawValue)"]
        let n = [c.lastName, c.firstName, c.middleName, c.prefix, c.suffix].map(escape).joined(separator: ";")
        lines.append("N:\(n)")
        var fn = c.displayName
        if fn.isEmpty { fn = "No name" }
        lines.append("FN:\(escape(fn))")
        if !c.nickname.isEmpty { lines.append("NICKNAME:\(escape(c.nickname))") }
        if !c.organization.isEmpty || !c.department.isEmpty {
            lines.append("ORG:\(escape(c.organization))" + (c.department.isEmpty ? "" : ";\(escape(c.department))"))
        }
        if !c.title.isEmpty { lines.append("TITLE:\(escape(c.title))") }
        for p in c.phones {
            lines.append("TEL;TYPE=\(phoneType(p.label, version)):\(escape(p.value))")
        }
        for e in c.emails {
            let type = typeWord(e.label, version)
            lines.append(version == .v3 ? "EMAIL;TYPE=INTERNET\(type.isEmpty ? "" : ",\(type)"):\(escape(e.value))"
                                        : "EMAIL\(type.isEmpty ? "" : ";TYPE=\(type)"):\(escape(e.value))")
        }
        for a in c.addresses {
            let value = [a.poBox, a.extended, a.street, a.city, a.region, a.postalCode, a.country].map(escape).joined(separator: ";")
            let type = typeWord(a.label, version)
            lines.append("ADR\(type.isEmpty ? "" : ";TYPE=\(type)"):\(value)")
        }
        for u in c.urls {
            let type = typeWord(u.label, version)
            lines.append("URL\(type.isEmpty ? "" : ";TYPE=\(type)"):\(u.value)")
        }
        if !c.birthday.isEmpty { lines.append("BDAY:\(escape(c.birthday))") }
        if !c.note.isEmpty { lines.append("NOTE:\(escape(c.note))") }
        if !c.categories.isEmpty { lines.append("CATEGORIES:\(c.categories.map(escape).joined(separator: ","))") }
        lines.append("END:VCARD")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    static func typeWord(_ label: String, _ version: Version) -> String {
        let l = label.lowercased()
        var word = ""
        if l.contains("home") { word = "home" } else if l.contains("work") || l.contains("business") { word = "work" }
        return version == .v3 ? word.uppercased() : word
    }

    static func phoneType(_ label: String, _ version: Version) -> String {
        let l = label.lowercased()
        var t: [String]
        if l.contains("mobile") || l.contains("cell") {
            t = ["cell"]
        } else if l.contains("fax") {
            t = [l.contains("home") ? "home" : "work", "fax"]
        } else if l.contains("pager") {
            t = ["pager"]
        } else if l.contains("home") {
            t = ["home", "voice"]
        } else if l.contains("work") || l.contains("business") {
            t = ["work", "voice"]
        } else if l.contains("main") {
            t = ["main"]
        } else {
            t = ["voice"]
        }
        if version == .v4 { t = t.filter { $0 != "main" } ; if t.isEmpty { t = ["voice"] } }
        let joined = t.joined(separator: ",")
        return version == .v3 ? joined.uppercased() : joined
    }

    static func escape(_ s: String) -> String {
        var out = ""
        for c in s {
            switch c {
            case "\\": out += "\\\\"
            case ";": out += "\\;"
            case ",": out += "\\,"
            case "\n", "\r\n": out += "\\n"
            case "\r": break
            default: out.append(c)
            }
        }
        return out
    }

    static func fold(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var out = ""
        var count = 0
        var limit = 75
        for ch in line {
            let size = String(ch).utf8.count
            if count + size > limit {
                out += "\r\n "
                count = 0
                limit = 74
            }
            out.append(ch)
            count += size
        }
        return out
    }

    /// The first part of a card's original text that names it ("FN:" line), for file names.
    public static func fileName(for c: Contact, fallback: String) -> String {
        let name = c.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : OutputNaming.sanitize(String(name.prefix(80)))
    }
}

// MARK: - CSV layouts

public enum ContactsCSV {
    public enum Layout: String, Sendable, CaseIterable {
        case google, outlook
    }

    /// Contacts as CSV rows (header first) in Google's or Outlook's import layout.
    public static func rows(_ contacts: [VCard.Contact], layout: Layout) -> [[String]] {
        switch layout {
        case .google: return googleRows(contacts)
        case .outlook: return outlookRows(contacts)
        }
    }

    private static func googleLabel(_ label: String) -> String {
        switch label.lowercased() {
        case "mobile": return "Mobile"
        case "home": return "Home"
        case "work": return "Work"
        case "main": return "Main"
        case "home fax": return "Home Fax"
        case "work fax": return "Work Fax"
        case "pager": return "Pager"
        case "homepage": return "Homepage"
        default: return label.isEmpty ? "Other" : label.prefix(1).uppercased() + label.dropFirst()
        }
    }

    static func googleRows(_ contacts: [VCard.Contact]) -> [[String]] {
        let emails = max(1, contacts.map(\.emails.count).max() ?? 0)
        let phones = max(1, contacts.map(\.phones.count).max() ?? 0)
        let addresses = max(1, contacts.map(\.addresses.count).max() ?? 0)
        let urls = contacts.map(\.urls.count).max() ?? 0
        var header = ["First Name", "Middle Name", "Last Name", "Name Prefix", "Name Suffix", "Nickname",
                      "Organization Name", "Organization Title", "Organization Department", "Birthday", "Notes", "Labels"]
        for i in 1...emails { header += ["E-mail \(i) - Label", "E-mail \(i) - Value"] }
        for i in 1...phones { header += ["Phone \(i) - Label", "Phone \(i) - Value"] }
        for i in 1...addresses {
            header += ["Address \(i) - Label", "Address \(i) - Formatted", "Address \(i) - Street", "Address \(i) - City",
                       "Address \(i) - PO Box", "Address \(i) - Region", "Address \(i) - Postal Code", "Address \(i) - Country",
                       "Address \(i) - Extended Address"]
        }
        if urls > 0 { for i in 1...urls { header += ["Website \(i) - Label", "Website \(i) - Value"] } }
        var rows = [header]
        for c in contacts {
            var first = c.firstName, last = c.lastName
            if first.isEmpty && last.isEmpty && c.organization.isEmpty { first = c.displayName }
            if first.isEmpty && last.isEmpty && !c.fullName.isEmpty && c.fullName != c.organization { (first, last) = splitName(c.fullName) }
            var row = [first, c.middleName, last, c.prefix, c.suffix, c.nickname, c.organization, c.title, c.department,
                       c.birthday, c.note, (["* myContacts"] + c.categories).joined(separator: " ::: ")]
            for i in 0..<emails {
                row += i < c.emails.count ? [googleLabel(c.emails[i].label), c.emails[i].value] : ["", ""]
            }
            for i in 0..<phones {
                row += i < c.phones.count ? [googleLabel(c.phones[i].label), c.phones[i].value] : ["", ""]
            }
            for i in 0..<addresses {
                if i < c.addresses.count {
                    let a = c.addresses[i]
                    row += [googleLabel(a.label), a.formatted, a.street, a.city, a.poBox, a.region, a.postalCode, a.country, a.extended]
                } else {
                    row += [String](repeating: "", count: 9)
                }
            }
            for i in 0..<urls {
                row += i < c.urls.count ? [googleLabel(c.urls[i].label), c.urls[i].value] : ["", ""]
            }
            rows.append(row)
        }
        return rows
    }

    static func splitName(_ name: String) -> (String, String) {
        let parts = name.split(separator: " ")
        guard parts.count > 1 else { return (name, "") }
        return (parts.dropLast().joined(separator: " "), String(parts.last!))
    }

    static let outlookHeader = ["Title", "First Name", "Middle Name", "Last Name", "Suffix", "Nickname", "Company", "Department", "Job Title",
                                "Business Street", "Business City", "Business State", "Business Postal Code", "Business Country/Region",
                                "Home Street", "Home City", "Home State", "Home Postal Code", "Home Country/Region",
                                "Other Street", "Other City", "Other State", "Other Postal Code", "Other Country/Region",
                                "Business Fax", "Business Phone", "Business Phone 2", "Home Fax", "Home Phone", "Home Phone 2",
                                "Mobile Phone", "Other Phone", "Pager", "Primary Phone",
                                "E-mail Address", "E-mail Display Name", "E-mail 2 Address", "E-mail 3 Address",
                                "Web Page", "Birthday", "Notes", "Categories"]

    static func outlookRows(_ contacts: [VCard.Contact]) -> [[String]] {
        var rows = [outlookHeader]
        let index = Dictionary(uniqueKeysWithValues: outlookHeader.enumerated().map { ($1, $0) })
        for c in contacts {
            var row = [String](repeating: "", count: outlookHeader.count)
            func set(_ column: String, _ value: String) {
                if let i = index[column], row[i].isEmpty { row[i] = value }
            }
            var first = c.firstName, last = c.lastName
            if first.isEmpty && last.isEmpty && !c.fullName.isEmpty && c.fullName != c.organization { (first, last) = splitName(c.fullName) }
            set("Title", c.prefix)
            set("First Name", first)
            set("Middle Name", c.middleName)
            set("Last Name", last)
            set("Suffix", c.suffix)
            set("Nickname", c.nickname)
            set("Company", c.organization)
            set("Department", c.department)
            set("Job Title", c.title)
            for a in c.addresses {
                let kind = a.label == "work" ? "Business" : a.label == "home" ? "Home" : "Other"
                let street = [a.street, a.extended, a.poBox].filter { !$0.isEmpty }.joined(separator: "\n")
                guard let i = index["\(kind) Street"], row[i].isEmpty else { continue }
                set("\(kind) Street", street)
                set("\(kind) City", a.city)
                set("\(kind) State", a.region)
                set("\(kind) Postal Code", a.postalCode)
                set("\(kind) Country/Region", a.country)
            }
            for p in c.phones {
                let candidates: [String]
                switch p.label {
                case "mobile": candidates = ["Mobile Phone", "Other Phone"]
                case "home": candidates = ["Home Phone", "Home Phone 2", "Other Phone"]
                case "work": candidates = ["Business Phone", "Business Phone 2", "Other Phone"]
                case "home fax": candidates = ["Home Fax"]
                case "work fax": candidates = ["Business Fax"]
                case "pager": candidates = ["Pager"]
                case "main": candidates = ["Primary Phone", "Other Phone"]
                default: candidates = ["Other Phone", "Mobile Phone", "Home Phone 2", "Business Phone 2"]
                }
                if let column = candidates.first(where: { index[$0].map { row[$0].isEmpty } ?? false }) { set(column, p.value) }
            }
            for (k, e) in c.emails.prefix(3).enumerated() {
                set(k == 0 ? "E-mail Address" : "E-mail \(k + 1) Address", e.value)
            }
            if let e = c.emails.first { set("E-mail Display Name", c.displayName.isEmpty ? e.value : "\(c.displayName) (\(e.value))") }
            set("Web Page", c.urls.first?.value ?? "")
            set("Birthday", c.birthday)
            set("Notes", c.note)
            set("Categories", c.categories.joined(separator: ";"))
            rows.append(row)
        }
        return rows
    }

    // MARK: Reading

    /// Contacts from a CSV table (header first) in Google's (old or new), Outlook's, Apple's or a
    /// plain "Name, Email, Phone" layout, matched by column names.
    public static func contacts(from rows: [[String]]) -> [VCard.Contact] {
        guard let header = rows.first else { return [] }
        let keys = header.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        var out: [VCard.Contact] = []
        for row in rows.dropFirst() {
            var c = VCard.Contact()
            var pendingLabels: [String: String] = [:]
            var address: [String: VCard.Address] = [:]
            var addressOrder: [String] = []
            func addr(_ key: String, _ label: String) -> VCard.Address {
                if let a = address[key] { return a }
                var a = VCard.Address()
                a.label = label
                if !addressOrder.contains(key) { addressOrder.append(key) }
                return a
            }
            for (i, key) in keys.enumerated() where i < row.count {
                let value = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty { continue }
                switch key {
                case "name", "full name", "display name", "fn": c.fullName = value
                case "first name", "given name", "firstname": c.firstName = value
                case "middle name", "additional name": c.middleName = value
                case "last name", "family name", "surname", "lastname": c.lastName = value
                case "name prefix", "prefix": c.prefix = value
                case "title":
                    if keys.contains("job title") { c.prefix = value } else { c.title = value }
                case "name suffix", "suffix": c.suffix = value
                case "nickname": c.nickname = value
                case "organization name", "organization 1 - name", "company", "organisation", "organization": c.organization = value
                case "organization title", "organization 1 - title", "job title": c.title = value
                case "organization department", "organization 1 - department", "department": c.department = value
                case "birthday": c.birthday = value
                case "notes", "note": c.note = value
                case "labels", "group membership", "categories":
                    c.categories = value.components(separatedBy: " ::: ").flatMap { $0.components(separatedBy: ";") }
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty && !$0.hasPrefix("*") }
                case "web page", "website", "url": c.urls.append(VCard.Labeled("homepage", value))
                default:
                    handleNumbered(key, value, keys: keys, row: row, contact: &c, pendingLabels: &pendingLabels)
                    // Outlook-style address columns: "Home Street", "Business City", …
                    for (prefix, label) in [("business ", "work"), ("home ", "home"), ("other ", "other")] where key.hasPrefix(prefix) {
                        let field = String(key.dropFirst(prefix.count))
                        var a = addr(prefix, label)
                        switch field {
                        case "street": a.street = value
                        case "street 2", "street 3": a.extended = a.extended.isEmpty ? value : a.extended + ", " + value
                        case "city": a.city = value
                        case "state": a.region = value
                        case "postal code": a.postalCode = value
                        case "country/region", "country": a.country = value
                        case "po box": a.poBox = value
                        default: continue
                        }
                        address[prefix] = a
                    }
                    // Outlook-style phones and emails.
                    if key.hasSuffix("phone") || key.hasSuffix("phone 2") || key.hasSuffix("fax") || key == "pager" || key == "mobile" {
                        let label = outlookPhoneLabel(key)
                        if !key.contains(" - ") { c.phones.append(VCard.Labeled(label, value)) }
                    } else if (key == "e-mail address" || key == "email" || key == "e-mail" || key == "email address"
                               || (key.hasPrefix("e-mail ") && key.hasSuffix(" address"))) {
                        c.emails.append(VCard.Labeled("other", value))
                    }
                }
            }
            c.addresses = c.addresses.filter { !$0.isEmpty }
            for key in addressOrder { if let a = address[key], !a.isEmpty { c.addresses.append(a) } }
            if !c.isEmpty { out.append(c) }
        }
        return out
    }

    /// "Business Phone 2" → "work", "Mobile Phone" → "mobile".
    static func outlookPhoneLabel(_ key: String) -> String {
        if key.contains("mobile") { return "mobile" }
        if key.contains("fax") { return key.contains("home") ? "home fax" : "work fax" }
        if key.contains("pager") { return "pager" }
        if key.contains("home") { return "home" }
        if key.contains("business") { return "work" }
        if key.contains("primary") { return "main" }
        return "other"
    }

    /// Google's numbered columns: "E-mail 1 - Label/Type" then "E-mail 1 - Value", and the same
    /// for phones, addresses and websites. Several values in one cell are split on " ::: ".
    private static func handleNumbered(_ key: String, _ value: String, keys: [String], row: [String],
                                       contact c: inout VCard.Contact, pendingLabels: inout [String: String]) {
        guard let dash = key.range(of: " - ") else { return }
        let group = String(key[..<dash.lowerBound])
        let field = String(key[dash.upperBound...])
        func labelFor() -> String {
            for suffix in [" - label", " - type"] {
                if let i = keys.firstIndex(of: group + suffix), i < row.count {
                    return row[i].replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces).lowercased()
                }
            }
            return "other"
        }
        let values = value.components(separatedBy: " ::: ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if group.hasPrefix("e-mail") || group.hasPrefix("email") {
            if field == "value" { for v in values { c.emails.append(VCard.Labeled(labelFor(), v)) } }
        } else if group.hasPrefix("phone") {
            if field == "value" { for v in values { c.phones.append(VCard.Labeled(labelFor(), v)) } }
        } else if group.hasPrefix("website") {
            if field == "value" { for v in values { c.urls.append(VCard.Labeled(labelFor(), v)) } }
        } else if group.hasPrefix("address") {
            let marker = "\u{1}" + group
            var a: VCard.Address
            if let existing = c.addresses.last, pendingLabels[marker] != nil { a = existing; c.addresses.removeLast() } else {
                a = VCard.Address()
                a.label = labelFor()
            }
            pendingLabels[marker] = "1"
            switch field {
            case "street": a.street = value
            case "city": a.city = value
            case "po box": a.poBox = value
            case "region": a.region = value
            case "postal code": a.postalCode = value
            case "country": a.country = value
            case "extended address": a.extended = value
            case "formatted": if a.street.isEmpty { a.street = value.replacingOccurrences(of: "\n", with: ", ") }
            default: break
            }
            c.addresses.append(a)
        }
    }
}
