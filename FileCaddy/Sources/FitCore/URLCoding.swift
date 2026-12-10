import Foundation

/// URL Encode & Decode: percent-encoding for one value (a query parameter, a path segment) or a
/// whole web address, decoding it back, HTML entities both ways, and a query string laid out as a
/// readable list. Works on UTF-8 bytes, so the result is the same on every platform.
public enum URLCoding {
    public enum Action: String, Codable, Sendable, CaseIterable {
        /// One value: everything except A–Z a–z 0–9 - . _ ~ becomes %XX.
        case encodeComponent
        /// A whole address: keeps : / ? # & = and the other characters that give it its shape,
        /// and %XX codes that are already there.
        case encodeURL
        /// %XX codes back to text.
        case decode
        /// & < > " ' as HTML entities.
        case encodeHTML
        /// HTML entities (named and numbered) back to text.
        case decodeHTML
        /// The address's parts and its query parameters, one per line, decoded.
        case queryList
    }

    /// What a run did, for the tool's notes.
    public struct Result: Sendable, Equatable {
        public var text: String
        /// Decode: %XX codes that weren't valid and were left as they are.
        public var invalidCodes: Int = 0
        /// Decode: the bytes weren't UTF-8, so they were read as Latin-1.
        public var readAsLatin1 = false
        /// Decode: the result still has %XX codes in it, so it was probably encoded twice.
        public var stillEncoded = false
        /// HTML decode: entities that aren't known and were left as they are.
        public var unknownEntities: [String] = []
        /// Query list: how many parameters were found.
        public var parameters = 0

        public init(text: String) { self.text = text }
    }

    /// Runs `action` on `text`. With `eachLine`, each line is done on its own and line breaks
    /// are kept (a list of links or values); otherwise the whole text is one value.
    public static func run(_ action: Action, on text: String, eachLine: Bool = true, spaceAsPlus: Bool = false,
                           encodeNonASCII: Bool = false) -> Result {
        if action == .queryList { return queryList(text) }
        // Split on "\n" scalars: as Characters, "\r\n" is one and wouldn't split.
        let lines = eachLine
            ? text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String(String.UnicodeScalarView($0)) }
            : [text]
        var combined = Result(text: "")
        var out: [String] = []
        for rawLine in lines {
            // Keep a Windows line ending's \r out of the encoded value.
            var line = rawLine
            var ending = ""
            if eachLine, line.hasSuffix("\r") { line.removeLast(); ending = "\r" }
            switch action {
            case .encodeComponent:
                out.append(encodeComponent(line, spaceAsPlus: spaceAsPlus) + ending)
            case .encodeURL:
                out.append(encodeURL(line) + ending)
            case .decode:
                let r = decode(line, plusAsSpace: spaceAsPlus)
                combined.invalidCodes += r.invalidCodes
                combined.readAsLatin1 = combined.readAsLatin1 || r.readAsLatin1
                combined.stillEncoded = combined.stillEncoded || r.stillEncoded
                out.append(r.text + ending)
            case .encodeHTML:
                out.append(encodeHTML(line, nonASCII: encodeNonASCII) + ending)
            case .decodeHTML:
                let r = decodeHTML(line)
                for e in r.unknownEntities where !combined.unknownEntities.contains(e) { combined.unknownEntities.append(e) }
                out.append(r.text + ending)
            case .queryList:
                break
            }
        }
        combined.text = out.joined(separator: "\n")
        return combined
    }

    // MARK: Percent encoding

    static let hexDigits = Array("0123456789ABCDEF".utf8)

    static func isUnreserved(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) || b == 0x2D || b == 0x2E || b == 0x5F || b == 0x7E
    }

    /// RFC 3986 reserved characters, which give an address its shape: : / ? # [ ] @ ! $ & ' ( ) * + , ; =
    static let reserved: Set<UInt8> = Set(":/?#[]@!$&'()*+,;=".utf8)

    static func hexValue(_ b: UInt8) -> UInt8? {
        switch b {
        case 0x30...0x39: return b - 0x30
        case 0x41...0x46: return b - 0x41 + 10
        case 0x61...0x66: return b - 0x61 + 10
        default: return nil
        }
    }

    private static func appendEncoded(_ b: UInt8, to out: inout [UInt8]) {
        out.append(0x25)
        out.append(hexDigits[Int(b >> 4)])
        out.append(hexDigits[Int(b & 0x0F)])
    }

    /// One value, ready to put after `?name=`: "a b&c" → "a%20b%26c" (or "a+b%26c" for forms).
    public static func encodeComponent(_ text: String, spaceAsPlus: Bool = false) -> String {
        var out: [UInt8] = []
        out.reserveCapacity(text.utf8.count * 3)
        for b in text.utf8 {
            if isUnreserved(b) {
                out.append(b)
            } else if spaceAsPlus && b == 0x20 {
                out.append(0x2B)
            } else {
                appendEncoded(b, to: &out)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// A whole address: spaces, accents, quotes and the like become %XX; the characters that
    /// separate its parts, and %XX codes already there, are kept, so it isn't encoded twice.
    public static func encodeURL(_ text: String) -> String {
        let bytes = Array(text.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count * 2)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x25, i + 2 < bytes.count, hexValue(bytes[i + 1]) != nil, hexValue(bytes[i + 2]) != nil {
                out.append(contentsOf: bytes[i...(i + 2)])
                i += 3
                continue
            }
            if isUnreserved(b) || reserved.contains(b) {
                out.append(b)
            } else {
                appendEncoded(b, to: &out)
            }
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// %XX codes back to text. Codes that aren't valid are left as they are and counted.
    public static func decode(_ text: String, plusAsSpace: Bool = false) -> Result {
        let bytes = Array(text.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var invalid = 0
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x25 {
                if i + 2 < bytes.count, let hi = hexValue(bytes[i + 1]), let lo = hexValue(bytes[i + 2]) {
                    out.append(hi << 4 | lo)
                    i += 3
                    continue
                }
                invalid += 1
                out.append(b)
            } else if plusAsSpace && b == 0x2B {
                out.append(0x20)
            } else {
                out.append(b)
            }
            i += 1
        }
        var result: Result
        if let s = String(bytes: out, encoding: .utf8) {
            result = Result(text: s)
        } else {
            result = Result(text: String(bytes: out, encoding: .isoLatin1) ?? String(decoding: out, as: UTF8.self))
            result.readAsLatin1 = true
        }
        result.invalidCodes = invalid
        result.stillEncoded = containsPercentCode(result.text)
        return result
    }

    /// True when `text` has at least one %XX code in it.
    public static func containsPercentCode(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count >= 3 else { return false }
        for i in 0..<(bytes.count - 2) where bytes[i] == 0x25 {
            if hexValue(bytes[i + 1]) != nil && hexValue(bytes[i + 2]) != nil { return true }
        }
        return false
    }

    // MARK: HTML entities

    /// & < > " ' as entities; with `nonASCII`, every character beyond ASCII as &#x…; too.
    public static func encodeHTML(_ text: String, nonASCII: Bool = false) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default:
                if nonASCII && scalar.value > 0x7E {
                    out += "&#x" + String(scalar.value, radix: 16, uppercase: true) + ";"
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    /// Named entities (&amp;, &eacute;, &hellip; …) and numbered ones (&#233; &#xE9;) back to
    /// characters. Unknown names are left as they are.
    public static func decodeHTML(_ text: String) -> Result {
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var unknown: [String] = []
        var i = 0
        while i < scalars.count {
            guard scalars[i] == "&" else {
                out.append(scalars[i])
                i += 1
                continue
            }
            // Look for the ";" within a sensible distance.
            var j = i + 1
            while j < scalars.count && j - i <= 32 && scalars[j] != ";" && scalars[j] != "&" && !CharacterSet.whitespacesAndNewlines.contains(scalars[j]) {
                j += 1
            }
            guard j < scalars.count, scalars[j] == ";", j > i + 1 else {
                out.append(scalars[i])
                i += 1
                continue
            }
            let body = String(String.UnicodeScalarView(scalars[(i + 1)..<j]))
            if let decoded = entity(body) {
                out.append(decoded)
            } else {
                let whole = "&" + body + ";"
                if !unknown.contains(whole) { unknown.append(whole) }
                out.append(contentsOf: whole.unicodeScalars)
            }
            i = j + 1
        }
        var result = Result(text: String(out))
        result.unknownEntities = unknown
        return result
    }

    /// The character an entity's body (between & and ;) stands for.
    static func entity(_ body: String) -> Unicode.Scalar? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits, radix: 10)
            }
            guard let value, value > 0 else { return nil }
            return Unicode.Scalar(value)
        }
        if let v = namedEntities[body] { return Unicode.Scalar(v) }
        return nil
    }

    /// HTML's common named entities: the five XML ones, all of Latin-1, and the typographic ones.
    static let namedEntities: [String: UInt32] = {
        var map: [String: UInt32] = [
            "amp": 38, "lt": 60, "gt": 62, "quot": 34, "apos": 39,
            "OElig": 338, "oelig": 339, "Scaron": 352, "scaron": 353, "Yuml": 376, "fnof": 402, "circ": 710, "tilde": 732,
            "ensp": 8194, "emsp": 8195, "thinsp": 8201, "zwnj": 8204, "zwj": 8205, "lrm": 8206, "rlm": 8207,
            "ndash": 8211, "mdash": 8212, "lsquo": 8216, "rsquo": 8217, "sbquo": 8218, "ldquo": 8220, "rdquo": 8221, "bdquo": 8222,
            "dagger": 8224, "Dagger": 8225, "bull": 8226, "hellip": 8230, "permil": 8240, "prime": 8242, "Prime": 8243,
            "lsaquo": 8249, "rsaquo": 8250, "oline": 8254, "frasl": 8260, "euro": 8364, "trade": 8482, "larr": 8592,
            "uarr": 8593, "rarr": 8594, "darr": 8595, "harr": 8596, "minus": 8722, "infin": 8734, "ne": 8800, "le": 8804, "ge": 8805,
            "asymp": 8776, "sum": 8721, "radic": 8730, "alpha": 945, "beta": 946, "gamma": 947, "delta": 948, "pi": 960, "mu": 956,
            "Omega": 937, "omega": 969, "hearts": 9829, "check": 10003,
        ]
        let latin1 = ["nbsp", "iexcl", "cent", "pound", "curren", "yen", "brvbar", "sect", "uml", "copy", "ordf", "laquo", "not", "shy",
                      "reg", "macr", "deg", "plusmn", "sup2", "sup3", "acute", "micro", "para", "middot", "cedil", "sup1", "ordm",
                      "raquo", "frac14", "frac12", "frac34", "iquest", "Agrave", "Aacute", "Acirc", "Atilde", "Auml", "Aring", "AElig",
                      "Ccedil", "Egrave", "Eacute", "Ecirc", "Euml", "Igrave", "Iacute", "Icirc", "Iuml", "ETH", "Ntilde", "Ograve",
                      "Oacute", "Ocirc", "Otilde", "Ouml", "times", "Oslash", "Ugrave", "Uacute", "Ucirc", "Uuml", "Yacute", "THORN",
                      "szlig", "agrave", "aacute", "acirc", "atilde", "auml", "aring", "aelig", "ccedil", "egrave", "eacute", "ecirc",
                      "euml", "igrave", "iacute", "icirc", "iuml", "eth", "ntilde", "ograve", "oacute", "ocirc", "otilde", "ouml",
                      "divide", "oslash", "ugrave", "uacute", "ucirc", "uuml", "yacute", "thorn", "yuml"]
        for (k, name) in latin1.enumerated() { map[name] = UInt32(160 + k) }
        return map
    }()

    // MARK: Query strings

    /// One parameter of a query string, decoded ("+" is a space there).
    public struct Parameter: Sendable, Equatable {
        public var name: String
        public var value: String?

        public init(name: String, value: String?) {
            self.name = name
            self.value = value
        }
    }

    /// The parameters of `query` ("a=1&b=two+words", with or without the leading "?").
    public static func parameters(inQuery query: String) -> [Parameter] {
        var q = Substring(query)
        if q.hasPrefix("?") { q = q.dropFirst() }
        return q.split(whereSeparator: { $0 == "&" || $0 == ";" }).compactMap { pair -> Parameter? in
            guard !pair.isEmpty else { return nil }
            if let eq = pair.firstIndex(of: "=") {
                return Parameter(name: decode(String(pair[..<eq]), plusAsSpace: true).text,
                                 value: decode(String(pair[pair.index(after: eq)...]), plusAsSpace: true).text)
            }
            return Parameter(name: decode(String(pair), plusAsSpace: true).text, value: nil)
        }
    }

    /// Each line of `text` taken as an address or a query string, written out as its parts and
    /// one parameter per line.
    public static func queryList(_ text: String) -> Result {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var blocks: [String] = []
        var count = 0
        for line in lines {
            var out: [String] = []
            var query = line
            var fragment: String?
            if let hash = query.firstIndex(of: "#") {
                fragment = String(query[query.index(after: hash)...])
                query = String(query[..<hash])
            }
            if let mark = query.firstIndex(of: "?") {
                let base = String(query[..<mark])
                if !base.isEmpty { out.append("Address: " + decode(base).text) }
                query = String(query[query.index(after: mark)...])
            } else if line.contains("://") || (!line.contains("=") && !line.contains("&")) {
                // An address with no query.
                out.append("Address: " + decode(query).text)
                query = ""
            }
            let params = parameters(inQuery: query)
            count += params.count
            if params.isEmpty {
                out.append("No parameters.")
            } else {
                out.append("Parameters (\(params.count)):")
                for p in params {
                    if let v = p.value {
                        out.append("  \(p.name) = \(v)")
                    } else {
                        out.append("  \(p.name)")
                    }
                }
            }
            if let fragment, !fragment.isEmpty { out.append("Fragment: " + decode(fragment).text) }
            blocks.append(out.joined(separator: "\n"))
        }
        var result = Result(text: blocks.joined(separator: "\n\n"))
        result.parameters = count
        return result
    }
}
