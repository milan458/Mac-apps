import Foundation

/// Reads an Outlook .msg file (MS-OXMSG): MAPI properties stored as streams in a compound file.
/// Gives the subject, sender, recipients, date, body (HTML, text, or HTML wrapped in RTF) and attachments.
public enum OutlookMessage {
    public enum Failure: Error, Equatable {
        case notMessage
        case damaged(String)
    }

    /// Attachments Outlook stores as whole messages or objects, which can't be saved as plain files.
    public struct Result: Sendable {
        public var message: EmailMessage
        public var embeddedItems: Int
    }

    public static func read(_ data: Data) throws -> Result {
        let file: CompoundFile
        do { file = try CompoundFile(data: data) } catch CompoundFile.Failure.notCompoundFile {
            throw Failure.notMessage
        } catch CompoundFile.Failure.damaged(let why) {
            throw Failure.damaged(why)
        }
        let top = Properties(file: file, storage: file.root, headerSize: 32)
        guard top.hasAny else { throw Failure.notMessage }
        var m = EmailMessage()
        let codePage = top.int(0x3FFD) ?? top.int(0x3FDE)
        top.codePage = codePage

        m.subject = top.string(0x0037) ?? ""
        let senderName = top.string(0x0C1A) ?? top.string(0x0042) ?? ""
        var senderAddress = top.string(0x5D01) ?? top.string(0x0C1F) ?? top.string(0x0065) ?? ""
        if !senderAddress.contains("@") { senderAddress = "" }
        m.from = address(name: senderName, email: senderAddress)

        // Recipients, from their own storages (with addresses), else the display lists.
        var to: [String] = [], cc: [String] = []
        for storage in file.children(of: file.root) where storage.isStorage && storage.name.lowercased().hasPrefix("__recip_version1.0_") {
            let r = Properties(file: file, storage: storage, headerSize: 8)
            r.codePage = codePage
            let name = r.string(0x3001) ?? ""
            var email = r.string(0x39FE) ?? r.string(0x3003) ?? ""
            if !email.contains("@") { email = "" }
            let text = address(name: name, email: email)
            guard !text.isEmpty else { continue }
            switch r.int(0x0C15) ?? 1 {
            case 2: cc.append(text)
            case 3: break // Bcc isn't shown
            default: to.append(text)
            }
        }
        m.to = to.isEmpty ? (top.string(0x0E04) ?? "") : to.joined(separator: ", ")
        m.cc = cc.isEmpty ? (top.string(0x0E03) ?? "") : cc.joined(separator: ", ")

        if let time = top.time(0x0039) ?? top.time(0x0E06) ?? top.time(0x3007) {
            m.date = time
        }
        // The original headers fill gaps (a date or sender that wasn't stored as a property).
        if let headers = top.string(0x007D), !headers.isEmpty {
            let parsed = MIMEMessage.headers(of: headers)
            if m.date == nil, let d = parsed.first(where: { $0.name == "date" })?.value {
                m.dateText = MIMEMessage.decodeWords(d)
                m.date = MIMEMessage.parseDate(d)
            }
            if m.from.isEmpty, let f = parsed.first(where: { $0.name == "from" })?.value { m.from = MIMEMessage.decodeWords(f) }
        }

        // Body: HTML, else HTML wrapped in the RTF body, else text.
        if let html = top.binary(0x1013) {
            m.html = MailBytes.decode(html, charset: top.int(0x3FDE).flatMap(MailBytes.charsetName(forCodePage:)) ?? "utf-8")
        } else if let html = top.string(0x1013) {
            m.html = html
        }
        m.text = top.string(0x1000)
        if m.html == nil, let packed = top.binary(0x1009), let rtf = try? CompressedRTF.decompress(packed),
           let html = CompressedRTF.encapsulatedHTML(rtf) {
            m.html = html
        }

        // Attachments.
        var embedded = 0
        var files: [EmailAttachment] = []
        let attachStorages = file.children(of: file.root).filter { $0.isStorage && $0.name.lowercased().hasPrefix("__attach_version1.0_") }
            .sorted { $0.name < $1.name }
        for storage in attachStorages {
            let a = Properties(file: file, storage: storage, headerSize: 8)
            a.codePage = codePage
            let name = a.string(0x3707) ?? a.string(0x3704) ?? a.string(0x3001) ?? ""
            guard let bytes = a.binary(0x3701) else {
                embedded += 1
                continue
            }
            let mime = a.string(0x370E) ?? MailBytes.mimeType(forFileName: name)
            var contentID = a.string(0x3712)
            if let id = contentID { contentID = id.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }
            let attachment = EmailAttachment(name: name, mimeType: mime, data: bytes, contentID: contentID)
            let hidden = (a.int(0x7FFE) ?? 0) != 0
            if let id = contentID, !id.isEmpty, let html = m.html, html.contains("cid:\(id)") {
                m.inlineParts.append(attachment)
            } else if hidden, contentID != nil {
                m.inlineParts.append(attachment)
            } else {
                files.append(attachment)
            }
        }
        let names = MailBytes.uniqueNames(files.enumerated().map { k, a in
            MailBytes.safeFileName(a.name, fallback: "attachment \(k + 1).\(MailBytes.fileExtension(forMIMEType: a.mimeType))")
        })
        for k in files.indices { files[k].name = names[k] }
        m.attachments = files
        return Result(message: m, embeddedItems: embedded)
    }

    static func address(name: String, email: String) -> String {
        let n = name.trimmingCharacters(in: .whitespaces), e = email.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return e }
        if e.isEmpty || n.caseInsensitiveCompare(e) == .orderedSame { return n }
        return "\(n) <\(e)>"
    }

    /// One storage's properties: variable-length ones in "__substg1.0_IIIITTTT" streams, fixed ones in
    /// the "__properties_version1.0" stream.
    final class Properties {
        let file: CompoundFile
        var streams: [String: CompoundFile.Entry] = [:]
        var fixed: [Int: (type: Int, value: UInt64)] = [:]
        var codePage: Int?

        init(file: CompoundFile, storage: CompoundFile.Entry, headerSize: Int) {
            self.file = file
            for child in file.children(of: storage) {
                let name = child.name.uppercased()
                if child.isStream, name.hasPrefix("__SUBSTG1.0_") {
                    streams[String(name.dropFirst(12))] = child
                } else if child.isStream, name == "__PROPERTIES_VERSION1.0", let data = try? file.data(child) {
                    let b = [UInt8](data)
                    var i = headerSize
                    while i + 16 <= b.count {
                        let type = MailBytes.u16(b, i)
                        let id = MailBytes.u16(b, i + 2)
                        fixed[id] = (type, MailBytes.u64(b, i + 8))
                        i += 16
                    }
                }
            }
        }

        static func hex4(_ v: Int) -> String {
            let s = String(v & 0xFFFF, radix: 16, uppercase: true)
            return String(repeating: "0", count: max(0, 4 - s.count)) + s
        }

        var hasAny: Bool { !streams.isEmpty || !fixed.isEmpty }

        private func stream(_ id: Int, _ type: Int) -> Data? {
            let key = Self.hex4(id) + Self.hex4(type)
            guard let entry = streams[key] else { return nil }
            return try? file.data(entry)
        }

        func string(_ id: Int) -> String? {
            if let d = stream(id, 0x001F) { return MailBytes.utf16([UInt8](d)) }
            if let d = stream(id, 0x001E) { return MailBytes.text([UInt8](d), codePage: codePage) }
            return nil
        }

        func binary(_ id: Int) -> Data? { stream(id, 0x0102) }

        func int(_ id: Int) -> Int? {
            guard let p = fixed[id], [0x0002, 0x0003, 0x000B].contains(p.type) else { return nil }
            return Int(UInt32(truncatingIfNeeded: p.value))
        }

        func time(_ id: Int) -> Date? {
            guard let p = fixed[id], p.type == 0x0040 else { return nil }
            return MailBytes.date(fileTime: p.value)
        }
    }
}
