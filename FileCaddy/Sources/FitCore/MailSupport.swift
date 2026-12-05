import Foundation

/// An email as Email to PDF shows it, whether it came from an .eml file (`MIMEMessage`) or an
/// Outlook .msg file (`OutlookMessage`).
public struct EmailMessage: Sendable, Equatable {
    public var subject: String = ""
    public var from: String = ""
    public var to: String = ""
    public var cc: String = ""
    /// The date as written in the message ("Tue, 3 Dec 2026 09:12:00 +0000"), shown as is when it
    /// can't be read.
    public var dateText: String = ""
    public var date: Date?
    /// The HTML body, with inline pictures still pointing at `cid:` addresses.
    public var html: String?
    /// The plain text body.
    public var text: String?
    /// Files attached to the message, in order.
    public var attachments: [EmailAttachment] = []
    /// Pictures shown inside the HTML body (`cid:` references), by content id without brackets.
    public var inlineParts: [EmailAttachment] = []

    public init() {}
}

public struct EmailAttachment: Sendable, Equatable {
    public var name: String
    public var mimeType: String
    public var data: Data
    /// Content-ID without the angle brackets, when the part has one.
    public var contentID: String?

    public init(name: String, mimeType: String, data: Data, contentID: String? = nil) {
        self.name = name
        self.mimeType = mimeType
        self.data = data
        self.contentID = contentID
    }
}

/// Little-endian reading, text encodings and dates shared by the mail readers (MIME, Outlook
/// .msg, winmail.dat).
enum MailBytes {
    static func u16(_ b: [UInt8], _ i: Int) -> Int {
        guard i >= 0, i + 1 < b.count else { return 0 }
        return Int(b[i]) | Int(b[i + 1]) << 8
    }

    static func u32(_ b: [UInt8], _ i: Int) -> Int {
        guard i >= 0, i + 3 < b.count else { return 0 }
        return Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24
    }

    static func u64(_ b: [UInt8], _ i: Int) -> UInt64 {
        guard i >= 0, i + 7 < b.count else { return 0 }
        var v: UInt64 = 0
        for k in (0..<8).reversed() { v = v << 8 | UInt64(b[i + k]) }
        return v
    }

    /// A Windows FILETIME (100 ns ticks since 1601) as a date.
    static func date(fileTime: UInt64) -> Date? {
        guard fileTime > 0 else { return nil }
        let seconds = Double(fileTime) / 10_000_000 - 11_644_473_600
        guard seconds > -2_000_000_000, seconds < 10_000_000_000 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// UTF-16LE text without the trailing nulls.
    static func utf16(_ bytes: [UInt8]) -> String {
        var units: [UInt16] = []
        units.reserveCapacity(bytes.count / 2)
        var i = 0
        while i + 1 < bytes.count {
            units.append(UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)
            i += 2
        }
        while units.last == 0 { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }

    /// 8-bit text in a Windows code page (1252 when unknown), without trailing nulls.
    static func text(_ bytes: [UInt8], codePage: Int?) -> String {
        var b = bytes
        while b.last == 0 { b.removeLast() }
        let name = codePage.flatMap(charsetName(forCodePage:)) ?? "windows-1252"
        return decode(Data(b), charset: name)
    }

    static func charsetName(forCodePage cp: Int) -> String? {
        switch cp {
        case 65001: return "utf-8"
        case 20127: return "us-ascii"
        case 28591: return "iso-8859-1"
        case 28592: return "iso-8859-2"
        case 1250...1258: return "windows-\(cp)"
        case 932: return "shift_jis"
        case 50220, 50221, 50222: return "iso-2022-jp"
        case 51932: return "euc-jp"
        case 936: return "gbk"
        case 950: return "big5"
        case 949: return "euc-kr"
        case 20866: return "koi8-r"
        case 1200: return "utf-16le"
        default: return nil
        }
    }

    /// Text in a named character set, falling back to UTF-8 and then Windows Latin 1 so nothing is lost.
    static func decode(_ data: Data, charset: String?) -> String {
        let name = (charset ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
        if let encoding = encoding(named: name) {
            if encoding == .utf8 {
                if let s = strictUTF8(data) { return s }
            } else if encoding == .isoLatin1 {
                return latin1(data)
            } else if encoding == .windowsCP1252 {
                return windows1252(data)
            } else if let s = String(data: data, encoding: encoding) {
                return s
            }
        }
        if let s = strictUTF8(data) { return s }
        return windows1252(data)
    }

    /// ISO 8859-1: every byte is the Unicode character with the same number. Done here because
    /// Foundation on Linux doesn't always honour the encoding.
    static func latin1(_ data: Data) -> String {
        String(String.UnicodeScalarView(data.map { Unicode.Scalar($0) }))
    }

    /// Windows-1252 (Latin 1 with curly quotes, dashes and the euro sign in 0x80–0x9F).
    static func windows1252(_ data: Data) -> String {
        let high: [UInt32] = [0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
                              0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178]
        var scalars = String.UnicodeScalarView()
        for b in data {
            let v = b >= 0x80 && b <= 0x9F ? high[Int(b) - 0x80] : UInt32(b)
            scalars.append(Unicode.Scalar(v) ?? "?")
        }
        return String(scalars)
    }

    /// UTF-8 text, or nil when the bytes aren't valid UTF-8 (Linux's Foundation would repair them instead).
    static func strictUTF8(_ data: Data) -> String? {
        let s = String(decoding: data, as: UTF8.self)
        return s.utf8.count == data.count && s.utf8.elementsEqual(data) ? s : nil
    }

    static func encoding(named name: String) -> String.Encoding? {
        switch name {
        case "", "utf-8", "utf8", "unicode-1-1-utf-8": return name.isEmpty ? nil : .utf8
        case "us-ascii", "ascii", "ansi_x3.4-1968": return .utf8 // ASCII is a subset; 8-bit bytes fall through to Latin 1
        case "iso-8859-1", "latin1", "iso8859-1", "l1": return .isoLatin1
        case "iso-8859-2", "latin2": return .isoLatin2
        case "windows-1252", "cp1252", "x-cp1252": return .windowsCP1252
        case "windows-1250", "cp1250": return .windowsCP1250
        case "windows-1251", "cp1251": return .windowsCP1251
        case "windows-1253", "cp1253": return .windowsCP1253
        case "windows-1254", "cp1254": return .windowsCP1254
        case "utf-16", "utf16": return .utf16
        case "utf-16le": return .utf16LittleEndian
        case "utf-16be": return .utf16BigEndian
        case "shift_jis", "shift-jis", "sjis", "x-sjis", "cp932", "windows-31j": return .shiftJIS
        case "iso-2022-jp": return .iso2022JP
        case "euc-jp": return .japaneseEUC
        default: break
        }
        #if canImport(Darwin)
        let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        if cf != kCFStringEncodingInvalidId {
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        }
        #endif
        if name.hasPrefix("iso-8859-") { return .isoLatin1 }
        return nil
    }

    /// A file name safe to save: no folders, no control characters, not empty.
    static func safeFileName(_ name: String, fallback: String) -> String {
        var s = name.replacingOccurrences(of: "\\", with: "/")
        if let last = s.split(separator: "/").last { s = String(last) }
        s = String(s.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }.map(Character.init))
        s = s.replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        if s.count > 200 {
            let ext = (s as NSString).pathExtension
            s = String(s.prefix(180)) + (ext.isEmpty ? "" : ".\(ext)")
        }
        return s.isEmpty ? fallback : s
    }

    /// Names made unique within one folder: "a.pdf", "a 2.pdf".
    static func uniqueNames(_ names: [String]) -> [String] {
        var used = Set<String>()
        return names.map { name in
            var candidate = name
            var n = 2
            while used.contains(candidate.lowercased()) {
                let ns = name as NSString
                let ext = ns.pathExtension
                candidate = ext.isEmpty ? "\(name) \(n)" : "\(ns.deletingPathExtension) \(n).\(ext)"
                n += 1
            }
            used.insert(candidate.lowercased())
            return candidate
        }
    }

    /// The usual file extension for a MIME type, for parts that have no name.
    static func fileExtension(forMIMEType type: String) -> String {
        switch type.lowercased() {
        case "image/jpeg", "image/jpg", "image/pjpeg": return "jpg"
        case "image/png": return "png"
        case "image/gif": return "gif"
        case "image/heic": return "heic"
        case "image/webp": return "webp"
        case "image/tiff": return "tiff"
        case "image/bmp": return "bmp"
        case "application/pdf": return "pdf"
        case "text/plain": return "txt"
        case "text/html": return "html"
        case "text/calendar": return "ics"
        case "text/vcard", "text/x-vcard": return "vcf"
        case "text/csv": return "csv"
        case "message/rfc822": return "eml"
        case "application/zip": return "zip"
        case "application/msword": return "doc"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": return "docx"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": return "xlsx"
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation": return "pptx"
        case "application/vnd.ms-excel": return "xls"
        case "application/rtf", "text/rtf": return "rtf"
        default: return "bin"
        }
    }

    /// A MIME type for a file name, for attachments that don't say.
    static func mimeType(forFileName name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "pdf": return "application/pdf"
        case "txt": return "text/plain"
        case "html", "htm": return "text/html"
        case "rtf": return "application/rtf"
        default: return "application/octet-stream"
        }
    }
}

/// File naming for saved attachments, for the mail tools.
public enum MailFiles {
    /// Names made unique within one folder: "a.pdf", "a 2.pdf".
    public static func uniqueNames(_ names: [String]) -> [String] { MailBytes.uniqueNames(names) }

    /// A file name safe to save: no folders, no control characters, not empty.
    public static func safeFileName(_ name: String, fallback: String) -> String { MailBytes.safeFileName(name, fallback: fallback) }

    /// A folder or file name from a message subject ("Re: Plans" → "Re- Plans"); `fallback` when empty.
    public static func name(forSubject subject: String, fallback: String) -> String {
        var s = subject.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        s = String(s.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }.map(Character.init))
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        if s.count > 80 { s = String(s.prefix(80)).trimmingCharacters(in: .whitespaces) }
        return s.isEmpty ? fallback : s
    }
}
