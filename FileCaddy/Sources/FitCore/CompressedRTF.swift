import Foundation

/// Outlook's compressed RTF ("LZFu", MS-OXRTFCP), the form message bodies take inside winmail.dat
/// and .msg files.
public enum CompressedRTF {
    public enum Failure: Error, Equatable {
        case tooShort
        case unknownKind
        case damaged
    }

    /// The dictionary starts out holding this text, so common RTF words compress from the first byte.
    static let prebuffer: [UInt8] = Array(("{\\rtf1\\ansi\\mac\\deff0\\deftab720{\\fonttbl;}{\\f0\\fnil \\froman \\fswiss \\fmodern \\fscript "
        + "\\fdecor MS Sans SerifSymbolArialTimes New RomanCourier{\\colortbl\\red0\\green0\\blue0\r\n\\par "
        + "\\pard\\plain\\f0\\fs20\\b\\i\\u\\tab\\tx").utf8)

    static let compressed = 0x7546_5A4C // "LZFu"
    static let uncompressed = 0x414C_454D // "MELA"

    /// The RTF text inside a compressed RTF stream.
    public static func decompress(_ data: Data) throws -> Data {
        let b = [UInt8](data)
        guard b.count >= 16 else { throw Failure.tooShort }
        let compSize = MailBytes.u32(b, 0)
        let rawSize = MailBytes.u32(b, 4)
        let kind = MailBytes.u32(b, 8)
        let end = min(b.count, compSize + 4)
        if kind == uncompressed {
            return Data(b[16..<min(end, 16 + rawSize)])
        }
        guard kind == compressed else { throw Failure.unknownKind }

        var dictionary = [UInt8](repeating: 0, count: 4096)
        for (i, c) in prebuffer.enumerated() { dictionary[i] = c }
        var write = prebuffer.count
        var out: [UInt8] = []
        out.reserveCapacity(rawSize)
        var i = 16
        outer: while i < end {
            let control = b[i]
            i += 1
            for bit in 0..<8 {
                guard i < end else { break outer }
                if control & (1 << bit) == 0 {
                    let c = b[i]
                    i += 1
                    out.append(c)
                    dictionary[write] = c
                    write = (write + 1) & 0xFFF
                } else {
                    guard i + 1 < end else { break outer }
                    let token = Int(b[i]) << 8 | Int(b[i + 1])
                    i += 2
                    let offset = token >> 4
                    let length = (token & 0xF) + 2
                    if offset == write { break outer } // the end marker
                    for k in 0..<length {
                        let c = dictionary[(offset + k) & 0xFFF]
                        out.append(c)
                        dictionary[write] = c
                        write = (write + 1) & 0xFFF
                    }
                }
            }
        }
        if out.count > rawSize { out.removeLast(out.count - rawSize) }
        return Data(out)
    }

    /// The HTML an RTF body wraps, when Outlook made the RTF from HTML (`\fromhtml1`); nil otherwise.
    /// The HTML is kept in `\*\htmltag` groups and plain text between them; `\htmlrtf` parts are RTF-only.
    public static func encapsulatedHTML(_ rtf: Data) -> String? {
        let b = [UInt8](rtf)
        guard let head = String(bytes: b.prefix(400), encoding: .isoLatin1), head.contains("\\fromhtml") else { return nil }
        var out: [UInt8] = []
        var i = 0
        var depth = 0
        // Group depths where an htmltag group started, and where \htmlrtf was switched on.
        var tagDepths: [Int] = []
        var skipRTF = false
        var skipDepth = -1
        var ignoreDepth = -1
        var codePage = 1252

        func emitting() -> Bool {
            if ignoreDepth >= 0 && depth >= ignoreDepth { return false }
            return !skipRTF
        }

        while i < b.count {
            let c = b[i]
            switch c {
            case UInt8(ascii: "{"):
                depth += 1
                i += 1
            case UInt8(ascii: "}"):
                if let last = tagDepths.last, last == depth { tagDepths.removeLast() }
                if ignoreDepth >= 0 && depth <= ignoreDepth { ignoreDepth = -1 }
                if skipRTF && depth <= skipDepth { skipRTF = false; skipDepth = -1 }
                depth -= 1
                i += 1
            case UInt8(ascii: "\\"):
                guard i + 1 < b.count else { i += 1; break }
                let n = b[i + 1]
                if n == UInt8(ascii: "\\") || n == UInt8(ascii: "{") || n == UInt8(ascii: "}") {
                    if emitting() { out.append(n) }
                    i += 2
                } else if n == UInt8(ascii: "'") {
                    if i + 3 < b.count, let v = UInt8(String(bytes: b[(i + 2)...(i + 3)], encoding: .ascii) ?? "", radix: 16) {
                        if emitting() { out.append(v) }
                    }
                    i += 4
                } else if n == UInt8(ascii: "*") {
                    i += 2
                    // A destination: keep only htmltag ones.
                    var j = i
                    while j < b.count, b[j] == UInt8(ascii: " ") || b[j] == 13 || b[j] == 10 { j += 1 }
                    if j + 8 <= b.count, String(bytes: b[j..<min(b.count, j + 8)], encoding: .ascii) == "\\htmltag" {
                        tagDepths.append(depth)
                    } else if ignoreDepth < 0 {
                        ignoreDepth = depth
                    }
                } else if (n >= UInt8(ascii: "a") && n <= UInt8(ascii: "z")) || (n >= UInt8(ascii: "A") && n <= UInt8(ascii: "Z")) {
                    var j = i + 1
                    while j < b.count, (b[j] >= UInt8(ascii: "a") && b[j] <= UInt8(ascii: "z")) || (b[j] >= UInt8(ascii: "A") && b[j] <= UInt8(ascii: "Z")) { j += 1 }
                    let word = String(bytes: b[(i + 1)..<j], encoding: .ascii) ?? ""
                    var k = j
                    if k < b.count, b[k] == UInt8(ascii: "-") { k += 1 }
                    while k < b.count, b[k] >= UInt8(ascii: "0"), b[k] <= UInt8(ascii: "9") { k += 1 }
                    let param = Int(String(bytes: b[j..<k], encoding: .ascii) ?? "")
                    if k < b.count, b[k] == UInt8(ascii: " ") { k += 1 }
                    i = k
                    switch word {
                    case "htmlrtf":
                        if param == 0 { skipRTF = false; skipDepth = -1 } else { skipRTF = true; skipDepth = depth }
                    case "par", "line": if emitting() && tagDepths.isEmpty { out += [13, 10] }
                    case "tab": if emitting() { out.append(9) }
                    case "ansicpg": codePage = param ?? 1252
                    case "u":
                        if let v = param, emitting() {
                            let scalar = Unicode.Scalar(UInt32(v < 0 ? v + 65536 : v)) ?? "?"
                            out += Array(String(Character(scalar)).utf8)
                            // Skip the fallback character that follows.
                            if i < b.count, b[i] == UInt8(ascii: "\\"), i + 1 < b.count, b[i + 1] == UInt8(ascii: "'") { i += 4 } else if i < b.count, b[i] != UInt8(ascii: "\\"), b[i] != UInt8(ascii: "{"), b[i] != UInt8(ascii: "}") { i += 1 }
                        }
                    case "htmltag", "fromhtml", "mhtmltag", "htmlbase": break
                    default:
                        // Fonts, colour tables and other header groups never reach the HTML.
                        if ["fonttbl", "colortbl", "stylesheet", "info", "pict"].contains(word), ignoreDepth < 0 { ignoreDepth = depth }
                    }
                } else {
                    i += 2
                }
            case 13, 10:
                i += 1
            default:
                if emitting() { out.append(c) }
                i += 1
            }
        }
        let charset = MailBytes.charsetName(forCodePage: codePage) ?? "windows-1252"
        // \u escapes were written as UTF-8 above; the rest is in the code page. Decode the mix leniently.
        let data = Data(out)
        if let s = MailBytes.strictUTF8(data) { return s }
        return MailBytes.decode(data, charset: charset)
    }
}
