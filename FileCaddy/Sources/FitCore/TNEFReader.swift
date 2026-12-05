import Foundation

/// Reads winmail.dat files (TNEF, MS-OXTNEF): the attachments Outlook wraps up when it sends
/// "rich text" mail, and the message body (compressed RTF, HTML or text) when there is one.
public struct TNEFReader: Sendable {
    public struct Attachment: Sendable, Equatable {
        public var name: String
        public var data: Data
        /// An attached Outlook message or object whose contents couldn't be saved as a file.
        public var isEmbeddedMessage: Bool
    }

    public enum Failure: Error, Equatable {
        case notTNEF
        case damaged(String)
    }

    public private(set) var attachments: [Attachment] = []
    public private(set) var subject: String = ""
    /// The body as RTF (decompressed), when the message has one.
    public private(set) var rtfBody: Data?
    public private(set) var htmlBody: String?
    public private(set) var textBody: String?
    /// The body RTF couldn't be unpacked.
    public private(set) var rtfDamaged = false

    static let signature = 0x223E_9F78

    // Attribute ids (the type is in the high word).
    static let attSubject = 0x0001_8004
    static let attBody = 0x0002_800C
    static let attMAPIProps = 0x0006_9003
    static let attAttachRenddata = 0x0006_9002
    static let attAttachData = 0x0006_800F
    static let attAttachTitle = 0x0001_8010
    static let attAttachment = 0x0006_9005
    static let attOemCodepage = 0x0006_9007

    public static func isTNEF(_ data: Data) -> Bool {
        data.count >= 6 && MailBytes.u32([UInt8](data.prefix(4)), 0) == signature
    }

    public init(data: Data) throws {
        let b = [UInt8](data)
        guard b.count >= 6, MailBytes.u32(b, 0) == Self.signature else { throw Failure.notTNEF }
        var i = 6
        var codePage: Int?
        var current: Attachment?
        var currentTitle: String?
        var currentLongName: String?

        func finishAttachment() {
            guard var a = current else { return }
            if let long = currentLongName, !long.isEmpty { a.name = long } else if let t = currentTitle, !t.isEmpty { a.name = t }
            attachments.append(a)
            current = nil
            currentTitle = nil
            currentLongName = nil
        }

        while i + 9 <= b.count {
            let level = b[i]
            let id = MailBytes.u32(b, i + 1)
            let length = MailBytes.u32(b, i + 5)
            let start = i + 9
            guard length >= 0, start + length <= b.count else {
                if attachments.isEmpty && current == nil { throw Failure.damaged("an attribute runs past the end of the file") }
                break
            }
            let value = Array(b[start..<(start + length)])
            i = start + length + 2 // checksum

            if level == 1 {
                switch id {
                case Self.attOemCodepage where value.count >= 4: codePage = MailBytes.u32(value, 0)
                case Self.attSubject: subject = MailBytes.text(value, codePage: codePage)
                case Self.attBody: textBody = MailBytes.text(value, codePage: codePage)
                case Self.attMAPIProps:
                    let props = MAPIProperties.parse(value, codePage: codePage)
                    if let compressed = props.binary(0x1009) {
                        if let rtf = try? CompressedRTF.decompress(compressed) { rtfBody = rtf } else { rtfDamaged = true }
                    }
                    if let html = props.binary(0x1013) {
                        htmlBody = MailBytes.decode(html, charset: props.int(0x3FDE).flatMap(MailBytes.charsetName(forCodePage:)) ?? "utf-8")
                    } else if let html = props.string(0x1013) {
                        htmlBody = html
                    }
                    if let text = props.string(0x1000), textBody == nil { textBody = text }
                    if subject.isEmpty, let s = props.string(0x0037) { subject = s }
                default: break
                }
            } else if level == 2 {
                switch id {
                case Self.attAttachRenddata:
                    finishAttachment()
                    current = Attachment(name: "", data: Data(), isEmbeddedMessage: false)
                case Self.attAttachTitle:
                    currentTitle = MailBytes.text(value, codePage: codePage)
                case Self.attAttachData:
                    if current == nil { current = Attachment(name: "", data: Data(), isEmbeddedMessage: false) }
                    current?.data = Data(value)
                case Self.attAttachment:
                    if current == nil { current = Attachment(name: "", data: Data(), isEmbeddedMessage: false) }
                    let props = MAPIProperties.parse(value, codePage: codePage)
                    if let long = props.string(0x3707) { currentLongName = long } else if let short = props.string(0x3704), currentTitle == nil { currentTitle = short }
                    if current?.data.isEmpty ?? true {
                        if let data = props.binary(0x3701) {
                            current?.data = data
                        } else if props.has(0x3701) {
                            current?.isEmbeddedMessage = true
                        }
                    }
                    if props.int(0x3705) == 5 { current?.isEmbeddedMessage = true }
                default: break
                }
            }
        }
        finishAttachment()
        // Give every attachment a usable, unique name.
        let named = attachments.enumerated().map { k, a in
            MailBytes.safeFileName(a.name, fallback: "attachment \(k + 1)\(a.isEmbeddedMessage ? ".msg" : ".dat")")
        }
        let unique = MailBytes.uniqueNames(named)
        for k in attachments.indices { attachments[k].name = unique[k] }
    }
}

/// MAPI property lists as TNEF stores them (attMAPIProps, attAttachment).
struct MAPIProperties {
    enum Value {
        case int(Int)
        case string(String)
        case binary(Data)
        case other
    }

    var values: [Int: Value] = [:]

    func has(_ id: Int) -> Bool { values[id] != nil }

    func string(_ id: Int) -> String? {
        if case .string(let s)? = values[id] { return s }
        return nil
    }

    func binary(_ id: Int) -> Data? {
        if case .binary(let d)? = values[id] { return d }
        return nil
    }

    func int(_ id: Int) -> Int? {
        if case .int(let v)? = values[id] { return v }
        return nil
    }

    static func parse(_ b: [UInt8], codePage: Int?) -> MAPIProperties {
        var props = MAPIProperties()
        let count = MailBytes.u32(b, 0)
        var i = 4
        func pad(_ n: Int) -> Int { (n + 3) & ~3 }
        for _ in 0..<min(count, 100_000) {
            guard i + 4 <= b.count else { break }
            let type = MailBytes.u16(b, i)
            let id = MailBytes.u16(b, i + 2)
            i += 4
            if id >= 0x8000 {
                // Named property: GUID, kind, then a number or a name.
                guard i + 20 <= b.count else { break }
                let kind = MailBytes.u32(b, i + 16)
                i += 20
                if kind == 0 {
                    i += 4
                } else {
                    let len = MailBytes.u32(b, i)
                    i += 4 + pad(len)
                }
            }
            let multi = type & 0x1000 != 0
            let base = type & 0x0FFF
            let variable = [0x001E, 0x001F, 0x0102, 0x000D].contains(base)
            var valueCount = 1
            if multi || variable {
                guard i + 4 <= b.count else { break }
                valueCount = MailBytes.u32(b, i)
                i += 4
            }
            guard valueCount >= 0, valueCount < 1_000_000 else { break }
            var first: Value = .other
            for v in 0..<valueCount {
                var value: Value = .other
                switch base {
                case 0x0002, 0x0003, 0x000A, 0x000B, 0x0004:
                    guard i + 4 <= b.count else { return props }
                    value = .int(base == 0x0002 ? MailBytes.u16(b, i) : MailBytes.u32(b, i))
                    i += 4
                case 0x0005, 0x0006, 0x0007, 0x0014, 0x0040:
                    guard i + 8 <= b.count else { return props }
                    value = .int(Int(truncatingIfNeeded: MailBytes.u64(b, i)))
                    i += 8
                case 0x0048:
                    i += 16
                case 0x001E, 0x001F, 0x0102, 0x000D:
                    guard i + 4 <= b.count else { return props }
                    let len = MailBytes.u32(b, i)
                    i += 4
                    guard len >= 0, i + len <= b.count else { return props }
                    let bytes = Array(b[i..<(i + len)])
                    i += pad(len)
                    switch base {
                    case 0x001E: value = .string(MailBytes.text(bytes, codePage: codePage))
                    case 0x001F: value = .string(MailBytes.utf16(bytes))
                    case 0x0102: value = .binary(Data(bytes))
                    default: value = .other // an embedded object (attached message)
                    }
                default:
                    // An unknown type: the rest can't be read safely.
                    return props
                }
                if v == 0 { first = value }
            }
            props.values[id] = first
        }
        return props
    }
}
