import Foundation
import XCTest
@testable import FitCore

// Email to PDF and Open Winmail.dat: our own readers for .eml (MIME), Outlook .msg (compound
// file + MAPI properties), winmail.dat (TNEF) and compressed RTF, on samples made here.

final class MIMEMessageTests: XCTestCase {
    static let sample: String = {
        let pdf = Data("%PDF-1.4 pretend attachment".utf8).base64EncodedString()
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]).base64EncodedString()
        return """
        Received: from mail.example.com\r
        From: =?ISO-8859-1?Q?Jos=E9_Garc=EDa?= <jose@example.com>\r
        To: Ann <ann@example.com>,\r
         Bob <bob@example.com>\r
        Cc: carol@example.com\r
        Subject: =?UTF-8?B?Q2Fmw6kg?=\r
         =?UTF-8?B?bWVudQ==?= for Friday\r
        Date: Tue, 3 Dec 2026 09:12:30 +0100\r
        MIME-Version: 1.0\r
        Content-Type: multipart/mixed; boundary="outer"\r
        \r
        This is a multi-part message.\r
        --outer\r
        Content-Type: multipart/alternative; boundary=alt\r
        \r
        --alt\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        Caf=C3=A9 menu attached.\r
        --alt\r
        Content-Type: multipart/related; boundary="rel"\r
        \r
        --rel\r
        Content-Type: text/html; charset="utf-8"\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        <html><head><style>p { color: red }</style><script>alert(1)</script></head><body><p>Caf=C3=A9 =\r
        menu</p><img src=3D"cid:logo@x"><img src=3D"https://tracker.example.com/p.gif"></body></html>\r
        --rel\r
        Content-Type: image/png\r
        Content-ID: <logo@x>\r
        Content-Transfer-Encoding: base64\r
        \r
        \(png)\r
        --rel--\r
        --alt--\r
        --outer\r
        Content-Type: application/pdf; name="menu.pdf"\r
        Content-Disposition: attachment; filename*=UTF-8''r%C3%A9sum%C3%A9.pdf\r
        Content-Transfer-Encoding: base64\r
        \r
        \(pdf)\r
        --outer--\r

        """
    }()

    func testReadsHeadersBodyAndParts() throws {
        let m = MIMEMessage.parse(Data(Self.sample.utf8))
        XCTAssertEqual(m.subject, "Café menu for Friday")
        XCTAssertEqual(m.from, "José García <jose@example.com>")
        XCTAssertEqual(m.to, "Ann <ann@example.com>, Bob <bob@example.com>")
        XCTAssertEqual(m.cc, "carol@example.com")
        XCTAssertEqual(m.date, Date(timeIntervalSince1970: 1_796_285_550))
        let html = try XCTUnwrap(m.html)
        XCTAssertTrue(html.contains("<p>Café menu</p>"), html)
        XCTAssertEqual(m.text?.trimmingCharacters(in: .whitespacesAndNewlines), "Café menu attached.")
        XCTAssertEqual(m.attachments.count, 1)
        XCTAssertEqual(m.attachments.first?.name, "résumé.pdf")
        XCTAssertEqual(m.attachments.first?.data, Data("%PDF-1.4 pretend attachment".utf8))
        XCTAssertEqual(m.inlineParts.count, 1)
        XCTAssertEqual(m.inlineParts.first?.contentID, "logo@x")
        XCTAssertEqual(m.inlineParts.first?.data.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
    }

    func testPageEmbedsInlinePicturesAndBlocksRemoteOnes() throws {
        let m = MIMEMessage.parse(Data(Self.sample.utf8))
        let page = EmailPage.html(for: m) { _ in "3 December 2026" }
        XCTAssertEqual(page.remoteImages, 1)
        XCTAssertFalse(page.html.contains("tracker.example.com/p.gif\""), page.html)
        XCTAssertFalse(page.html.contains("cid:logo@x"))
        XCTAssertTrue(page.html.contains("data:image/png;base64,"))
        XCTAssertFalse(page.html.contains("<script"))
        XCTAssertTrue(page.html.contains("p { color: red }"), "the message's own styles are kept")
        XCTAssertTrue(page.html.contains("Café menu for Friday"))
        XCTAssertTrue(page.html.contains("José García &lt;jose@example.com&gt;"))
        XCTAssertTrue(page.html.contains("résumé.pdf"))
        XCTAssertTrue(page.html.contains("3 December 2026"))
    }

    func testPlainLatin1MessageAndOldDates() {
        var bytes = Data("From: a@example.com\nSubject: Hello\nDate: 3 Dec 26 09:12 GMT\nContent-Type: text/plain; charset=iso-8859-1\nContent-Transfer-Encoding: 8bit\n\nNa".utf8)
        bytes.append(0xEF) // ï in Latin 1
        bytes.append(contentsOf: Array("ve caf".utf8))
        bytes.append(0xE9)
        bytes.append(contentsOf: Array(" https://example.com/x\n".utf8))
        let m = MIMEMessage.parse(bytes)
        XCTAssertNil(m.html)
        XCTAssertEqual(m.text, "Naïve café https://example.com/x\n")
        XCTAssertEqual(m.date, Date(timeIntervalSince1970: 1_796_289_120))
        XCTAssertTrue(m.attachments.isEmpty)
        let page = EmailPage.html(for: m) { _ in "" }.html
        XCTAssertTrue(page.contains("<a href=\"https://example.com/x\">"))
    }

    func testEncodedWordsAndParameters() {
        XCTAssertEqual(MIMEMessage.decodeWords("=?utf-8?q?caf=C3=A9_au_lait?= and =?utf-8?b?w6k=?="), "café au lait and é")
        XCTAssertEqual(MIMEMessage.decodeWords("plain text"), "plain text")
        XCTAssertEqual(MIMEMessage.decodeWords("=?broken"), "=?broken")
        let p = MIMEMessage.parameters("attachment; filename*0*=UTF-8''long%20na; filename*1=me.txt; size=12")
        XCTAssertEqual(p.type, "attachment")
        XCTAssertEqual(p.params["filename"], "long name.txt")
        XCTAssertEqual(p.params["size"], "12")
        let q = MIMEMessage.parameters("text/plain; charset=\"UTF-8\"; format=flowed")
        XCTAssertEqual(q.type, "text/plain")
        XCTAssertEqual(q.params["charset"], "UTF-8")
    }

    func testAttachedMessageGetsItsSubjectAsName() {
        let text = "Subject: Outer\nContent-Type: multipart/mixed; boundary=b\n\n--b\nContent-Type: text/plain\n\nSee below.\n--b\nContent-Type: message/rfc822\n\nSubject: Inner note\nFrom: x@example.com\n\nHi\n--b--\n"
        let m = MIMEMessage.parse(Data(text.utf8))
        XCTAssertEqual(m.text, "See below.")
        XCTAssertEqual(m.attachments.map(\.name), ["Inner note.eml"])
    }
}

// MARK: - Compressed RTF and TNEF

/// Compressed RTF made of literal bytes only, ending with the end marker (the reader must also
/// handle dictionary references; the published example below covers those).
func makeCompressedRTF(_ text: String) -> Data {
    let raw = Array(text.utf8)
    var body: [UInt8] = []
    var items: [[UInt8]] = raw.map { [$0] }
    let endPosition = (CompressedRTF.prebuffer.count + raw.count) & 0xFFF
    items.append([UInt8(endPosition >> 4), UInt8((endPosition & 0xF) << 4)])
    var k = 0
    while k < items.count {
        let group = items[k..<min(items.count, k + 8)]
        var control: UInt8 = 0
        for (bit, item) in group.enumerated() where item.count == 2 { control |= 1 << UInt8(bit) }
        body.append(control)
        for item in group { body += item }
        k += 8
    }
    var out = Data()
    func put32(_ v: Int) { for s in [0, 8, 16, 24] { out.append(UInt8((v >> s) & 0xFF)) } }
    put32(body.count + 12)
    put32(raw.count)
    put32(0x7546_5A4C)
    put32(0)
    out.append(contentsOf: body)
    return out
}

final class CompressedRTFTests: XCTestCase {
    func testPublishedExample() throws {
        // MS-OXRTFCP section 4.1.
        let hex = "2d0000002b0000004c5a4675f1c5c7a703000a0072637067313235423220a0f320686570c0900206277205b06c647d0a800fa0"
        _ = hex
        let bytes: [UInt8] = [0x2d, 0x00, 0x00, 0x00, 0x2b, 0x00, 0x00, 0x00, 0x4c, 0x5a, 0x46, 0x75, 0xf1, 0xc5, 0xc7, 0xa7,
                              0x03, 0x00, 0x0a, 0x00, 0x72, 0x63, 0x70, 0x67, 0x31, 0x32, 0x35, 0x42, 0x32, 0x0a, 0xf3, 0x20,
                              0x68, 0x65, 0x6c, 0x09, 0x00, 0x20, 0x62, 0x77, 0x05, 0xb0, 0x6c, 0x64, 0x7d, 0x0a, 0x80, 0x0f, 0xa0]
        let rtf = try CompressedRTF.decompress(Data(bytes))
        XCTAssertEqual(String(decoding: rtf, as: UTF8.self), "{\\rtf1\\ansi\\ansicpg1252\\pard hello world}\r\n")
    }

    func testLiteralsAndUncompressedForm() throws {
        let text = "{\\rtf1\\ansi Hello from Outlook, a longer line of text.\\par}"
        XCTAssertEqual(String(decoding: try CompressedRTF.decompress(makeCompressedRTF(text)), as: UTF8.self), text)
        var plain = Data()
        let raw = Array("{\\rtf1 x}".utf8)
        for v in [raw.count + 12, raw.count, 0x414C_454D, 0] { for s in [0, 8, 16, 24] { plain.append(UInt8((v >> s) & 0xFF)) } }
        plain.append(contentsOf: raw)
        XCTAssertEqual(try CompressedRTF.decompress(plain), Data(raw))
        XCTAssertThrowsError(try CompressedRTF.decompress(Data([1, 2, 3])))
    }

    func testHTMLWrappedInRTF() {
        let rtf = "{\\rtf1\\ansi\\ansicpg1252\\fromhtml1 \\deff0{\\fonttbl{\\f0\\fswiss Arial;}}{\\*\\htmltag19 <html>}{\\*\\htmltag34 <body>}\\htmlrtf {\\htmlrtf0 Caf\\'e9 \\{ok\\}{\\*\\htmltag64 <br>}\\htmlrtf }\\htmlrtf0 {\\*\\htmltag42 </body>}{\\*\\htmltag27 </html>}}"
        let html = CompressedRTF.encapsulatedHTML(Data(rtf.utf8))
        XCTAssertEqual(html?.replacingOccurrences(of: "\r\n", with: ""), "<html><body>Café {ok}<br></body></html>")
        XCTAssertNil(CompressedRTF.encapsulatedHTML(Data("{\\rtf1 plain}".utf8)))
    }
}

/// A winmail.dat with a compressed RTF body and two attachments.
func makeTNEF(attachments: [(title: String, longName: String?, data: Data)], rtf: String?) -> Data {
    var out = Data()
    func put16(_ v: Int, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF)) }
    func put32(_ v: Int, _ d: inout Data) { for s in [0, 8, 16, 24] { d.append(UInt8((v >> s) & 0xFF)) } }
    func attribute(_ level: UInt8, _ id: Int, _ value: Data) {
        out.append(level)
        put32(id, &out)
        put32(value.count, &out)
        out.append(value)
        put16(value.reduce(0) { ($0 + Int($1)) & 0xFFFF }, &out)
    }
    func props(_ list: [(type: Int, id: Int, value: Data)]) -> Data {
        var d = Data()
        put32(list.count, &d)
        for p in list {
            put16(p.type, &d)
            put16(p.id, &d)
            put32(1, &d)
            put32(p.value.count, &d)
            d.append(p.value)
            while d.count % 4 != 0 { d.append(0) }
        }
        return d
    }
    func utf16(_ s: String) -> Data { var d = Data(); for u in s.utf16 { put16(Int(u), &d) }; put16(0, &d); return d }
    put32(0x223E_9F78, &out)
    put16(0x1234, &out)
    attribute(1, 0x0008_9006, Data([1, 0, 1, 0])) // TNEF version
    attribute(1, 0x0001_8004, Data("Quarterly figures\0".utf8))
    if let rtf {
        attribute(1, 0x0006_9003, props([(0x0102, 0x1009, makeCompressedRTF(rtf))]))
    }
    for a in attachments {
        attribute(2, 0x0006_9002, Data(repeating: 0, count: 14))
        attribute(2, 0x0001_8010, Data((a.title + "\0").utf8))
        attribute(2, 0x0006_800F, a.data)
        if let long = a.longName {
            attribute(2, 0x0006_9005, props([(0x001F, 0x3707, utf16(long))]))
        }
    }
    return out
}

final class TNEFReaderTests: XCTestCase {
    func testReadsAttachmentsAndBody() throws {
        let big = Data((0..<5000).map { UInt8($0 % 251) })
        let tnef = makeTNEF(attachments: [("REPORT~1.XLS", "Report for Q3.xlsx", big), ("notes.txt", nil, Data("hello".utf8)),
                                          ("notes.txt", nil, Data("again".utf8))],
                            rtf: "{\\rtf1\\ansi Body text\\par}")
        XCTAssertTrue(TNEFReader.isTNEF(tnef))
        let r = try TNEFReader(data: tnef)
        XCTAssertEqual(r.subject, "Quarterly figures")
        XCTAssertEqual(r.attachments.map(\.name), ["Report for Q3.xlsx", "notes.txt", "notes 2.txt"])
        XCTAssertEqual(r.attachments[0].data, big)
        XCTAssertEqual(r.attachments[1].data, Data("hello".utf8))
        XCTAssertEqual(r.rtfBody.map { String(decoding: $0, as: UTF8.self) }, "{\\rtf1\\ansi Body text\\par}")
        XCTAssertFalse(r.rtfDamaged)
    }

    func testRefusesOtherFiles() {
        XCTAssertFalse(TNEFReader.isTNEF(Data("not a winmail file".utf8)))
        XCTAssertThrowsError(try TNEFReader(data: Data("not a winmail file".utf8))) {
            XCTAssertEqual($0 as? TNEFReader.Failure, .notTNEF)
        }
    }

    func testUnsafeNamesAreCleaned() throws {
        let r = try TNEFReader(data: makeTNEF(attachments: [("../../etc/passwd", nil, Data("x".utf8)), ("", nil, Data("y".utf8))], rtf: nil))
        XCTAssertEqual(r.attachments.map(\.name), ["passwd", "attachment 2.dat"])
        XCTAssertNil(r.rtfBody)
    }
}

// MARK: - Compound files and Outlook messages

/// A minimal compound file writer (version 3, 512-byte sectors) for tests: small streams go in the
/// mini stream, big ones in their own sectors.
indirect enum CFBNode {
    case storage(String, [CFBNode])
    case stream(String, Data)
}

func makeCompoundFile(_ children: [CFBNode]) -> Data {
    struct DirEntry { var name: String; var type: UInt8; var left = -1; var right = -1; var child = -1; var start = -2; var size = 0; var data = Data() }
    var dir: [DirEntry] = [DirEntry(name: "Root Entry", type: 5)]
    func add(_ nodes: [CFBNode], parent: Int) {
        var previous = -1
        for node in nodes {
            let index = dir.count
            switch node {
            case .storage(let name, let kids):
                dir.append(DirEntry(name: name, type: 1))
                if previous < 0 { dir[parent].child = index } else { dir[previous].right = index }
                previous = index
                add(kids, parent: index)
            case .stream(let name, let data):
                dir.append(DirEntry(name: name, type: 2, size: data.count, data: data))
                if previous < 0 { dir[parent].child = index } else { dir[previous].right = index }
                previous = index
            }
        }
    }
    add(children, parent: 0)
    while dir.count % 4 != 0 { dir.append(DirEntry(name: "", type: 0)) }

    // Mini stream.
    var mini = Data()
    var miniFAT: [Int] = []
    for i in dir.indices where dir[i].type == 2 && dir[i].size < 4096 && dir[i].size > 0 {
        let first = mini.count / 64
        var chunk = dir[i].data
        while chunk.count % 64 != 0 { chunk.append(0) }
        let n = chunk.count / 64
        for k in 0..<n { miniFAT.append(k == n - 1 ? -2 : first + k + 1) }
        mini.append(chunk)
        dir[i].start = first
    }
    // Regular sectors: directory, mini FAT, mini stream, big streams.
    var sectors: [Data] = []
    var fat: [Int] = []
    func place(_ data: Data) -> Int {
        guard !data.isEmpty else { return -2 }
        var d = data
        while d.count % 512 != 0 { d.append(0) }
        let first = sectors.count
        let n = d.count / 512
        for k in 0..<n {
            sectors.append(d.subdata(in: (k * 512)..<((k + 1) * 512)))
            fat.append(k == n - 1 ? -2 : first + k + 1)
        }
        return first
    }
    func le32(_ v: Int) -> [UInt8] { let u = UInt32(truncatingIfNeeded: v); return [UInt8(u & 0xFF), UInt8((u >> 8) & 0xFF), UInt8((u >> 16) & 0xFF), UInt8(u >> 24)] }
    func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }

    // Directory goes first, but its contents depend on stream positions: reserve, then fill.
    let dirSectors = dir.count / 4
    for k in 0..<dirSectors { sectors.append(Data(count: 512)); fat.append(k == dirSectors - 1 ? -2 : k + 1) }
    var miniFATData = Data()
    for v in miniFAT { miniFATData.append(contentsOf: le32(v)) }
    let miniFATStart = place(miniFATData)
    dir[0].start = place(mini)
    dir[0].size = mini.count
    for i in dir.indices where dir[i].type == 2 && dir[i].size >= 4096 {
        dir[i].start = place(dir[i].data)
    }
    // FAT sectors at the end.
    var fatSectorCount = 1
    while (sectors.count + fatSectorCount) * 4 > fatSectorCount * 512 { fatSectorCount += 1 }
    let fatStart = sectors.count
    for _ in 0..<fatSectorCount { fat.append(-3) }
    while fat.count < fatSectorCount * 128 { fat.append(-1) }
    var fatData = Data()
    for v in fat { fatData.append(contentsOf: le32(v)) }
    for k in 0..<fatSectorCount { sectors.append(fatData.subdata(in: (k * 512)..<((k + 1) * 512))) }

    var dirData = Data()
    for e in dir {
        var rec = Data(count: 128)
        let units = Array(e.name.utf16)
        for (k, u) in units.enumerated() { rec[2 * k] = UInt8(u & 0xFF); rec[2 * k + 1] = UInt8(u >> 8) }
        let nameLength = e.name.isEmpty ? 0 : (units.count + 1) * 2
        rec.replaceSubrange(64..<66, with: le16(nameLength))
        rec[66] = e.type
        rec[67] = 1
        rec.replaceSubrange(68..<72, with: le32(e.left))
        rec.replaceSubrange(72..<76, with: le32(e.right))
        rec.replaceSubrange(76..<80, with: le32(e.child))
        rec.replaceSubrange(116..<120, with: le32(e.type == 0 ? 0 : e.start))
        rec.replaceSubrange(120..<124, with: le32(e.size))
        dirData.append(rec)
    }
    for k in 0..<dirSectors { sectors[k] = dirData.subdata(in: (k * 512)..<((k + 1) * 512)) }

    var header = Data(count: 512)
    header.replaceSubrange(0..<8, with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
    header.replaceSubrange(0x18..<0x1A, with: le16(0x3E))
    header.replaceSubrange(0x1A..<0x1C, with: le16(3))
    header.replaceSubrange(0x1C..<0x1E, with: le16(0xFFFE))
    header.replaceSubrange(0x1E..<0x20, with: le16(9))
    header.replaceSubrange(0x20..<0x22, with: le16(6))
    header.replaceSubrange(0x2C..<0x30, with: le32(fatSectorCount))
    header.replaceSubrange(0x30..<0x34, with: le32(0))
    header.replaceSubrange(0x38..<0x3C, with: le32(4096))
    header.replaceSubrange(0x3C..<0x40, with: le32(miniFAT.isEmpty ? -2 : miniFATStart))
    header.replaceSubrange(0x40..<0x44, with: le32(miniFATData.isEmpty ? 0 : (miniFATData.count + 511) / 512))
    header.replaceSubrange(0x44..<0x48, with: le32(-2))
    for k in 0..<109 {
        header.replaceSubrange((0x4C + 4 * k)..<(0x50 + 4 * k), with: le32(k < fatSectorCount ? fatStart + k : -1))
    }
    var out = header
    for s in sectors { out.append(s) }
    return out
}

/// An Outlook .msg built from properties: strings as UTF-16, binaries, and fixed values.
func makeMSG(strings: [Int: String], binaries: [Int: Data] = [:], fixed: [(type: Int, id: Int, value: UInt64)] = [],
             recipients: [(name: String, email: String, type: Int)] = [], attachments: [(name: String, data: Data, mime: String, cid: String?)] = []) -> Data {
    func hex(_ v: Int) -> String { let s = String(v, radix: 16, uppercase: true); return String(repeating: "0", count: 4 - s.count) + s }
    func utf16(_ s: String) -> Data { var d = Data(); for u in s.utf16 { d.append(UInt8(u & 0xFF)); d.append(UInt8(u >> 8)) }; return d }
    func propsStream(_ header: Int, _ list: [(type: Int, id: Int, value: UInt64)]) -> CFBNode {
        var d = Data(count: header)
        for p in list {
            d.append(contentsOf: [UInt8(p.type & 0xFF), UInt8(p.type >> 8), UInt8(p.id & 0xFF), UInt8(p.id >> 8), 6, 0, 0, 0])
            for s in stride(from: 0, to: 64, by: 8) { d.append(UInt8((p.value >> UInt64(s)) & 0xFF)) }
        }
        return .stream("__properties_version1.0", d)
    }
    var nodes: [CFBNode] = []
    for (id, s) in strings { nodes.append(.stream("__substg1.0_\(hex(id))001F", utf16(s))) }
    for (id, d) in binaries { nodes.append(.stream("__substg1.0_\(hex(id))0102", d)) }
    nodes.append(propsStream(32, fixed))
    for (k, r) in recipients.enumerated() {
        nodes.append(.storage("__recip_version1.0_#0000000\(k)", [
            .stream("__substg1.0_3001001F", utf16(r.name)),
            .stream("__substg1.0_39FE001F", utf16(r.email)),
            propsStream(8, [(0x0003, 0x0C15, UInt64(r.type))]),
        ]))
    }
    for (k, a) in attachments.enumerated() {
        var kids: [CFBNode] = [
            .stream("__substg1.0_3707001F", utf16(a.name)),
            .stream("__substg1.0_37010102", a.data),
            .stream("__substg1.0_370E001F", utf16(a.mime)),
            propsStream(8, [(0x0003, 0x3705, 1)]),
        ]
        if let cid = a.cid { kids.append(.stream("__substg1.0_3712001F", utf16(cid))) }
        nodes.append(.storage("__attach_version1.0_#0000000\(k)", kids))
    }
    return makeCompoundFile(nodes)
}

final class CompoundFileTests: XCTestCase {
    func testReadsSmallAndLargeStreams() throws {
        let small = Data("tiny stream".utf8)
        let large = Data((0..<9000).map { UInt8($0 % 253) })
        let data = makeCompoundFile([.stream("Small", small), .storage("Folder", [.stream("Big", large), .stream("Empty", Data())])])
        XCTAssertTrue(CompoundFile.isCompoundFile(data))
        let file = try CompoundFile(data: data)
        let top = file.children(of: file.root)
        XCTAssertEqual(Set(top.map(\.name)), ["Small", "Folder"])
        XCTAssertEqual(try file.data(XCTUnwrap(file.child("small", of: file.root))), small)
        let folder = try XCTUnwrap(file.child("Folder", of: file.root))
        XCTAssertTrue(folder.isStorage)
        XCTAssertEqual(try file.data(XCTUnwrap(file.child("Big", of: folder))), large)
        XCTAssertEqual(try file.data(XCTUnwrap(file.child("Empty", of: folder))), Data())
    }

    func testRefusesOtherFiles() {
        XCTAssertThrowsError(try CompoundFile(data: Data(count: 600))) { XCTAssertEqual($0 as? CompoundFile.Failure, .notCompoundFile) }
        var cut = makeCompoundFile([.stream("A", Data(count: 5000))])
        cut = cut.prefix(1100)
        XCTAssertThrowsError(try CompoundFile(data: cut))
    }
}

final class OutlookMessageTests: XCTestCase {
    func testReadsAnOutlookMessage() throws {
        // 2026-12-03 08:12:30 UTC as a FILETIME.
        let fileTime = UInt64((1_796_285_550 + 11_644_473_600) * 10_000_000)
        let pdf = Data((0..<6000).map { UInt8($0 % 200) })
        let msg = makeMSG(strings: [0x0037: "Contract — final", 0x0C1A: "Dana Lee", 0x5D01: "dana@example.com",
                                    0x1000: "Please sign.", 0x0E04: "ignored when recipients are listed"],
                          binaries: [0x1013: Data("<html><body><p>Please <b>sign</b>.</p><img src=\"cid:sig1\"></body></html>".utf8)],
                          fixed: [(0x0040, 0x0039, fileTime)],
                          recipients: [("Ann", "ann@example.com", 1), ("Ben", "ben@example.com", 2), ("Secret", "s@example.com", 3)],
                          attachments: [("contract.pdf", pdf, "application/pdf", nil), ("sig.png", Data([0x89, 0x50, 0x4E, 0x47]), "image/png", "sig1")])
        let result = try OutlookMessage.read(msg)
        let m = result.message
        XCTAssertEqual(m.subject, "Contract — final")
        XCTAssertEqual(m.from, "Dana Lee <dana@example.com>")
        XCTAssertEqual(m.to, "Ann <ann@example.com>")
        XCTAssertEqual(m.cc, "Ben <ben@example.com>")
        XCTAssertEqual(m.date, Date(timeIntervalSince1970: 1_796_285_550))
        XCTAssertEqual(m.text, "Please sign.")
        XCTAssertTrue(m.html?.contains("<b>sign</b>") == true)
        XCTAssertEqual(m.attachments.map(\.name), ["contract.pdf"])
        XCTAssertEqual(m.attachments.first?.data, pdf)
        XCTAssertEqual(m.inlineParts.map(\.contentID), ["sig1"])
        XCTAssertEqual(result.embeddedItems, 0)
        let page = EmailPage.html(for: m) { _ in "" }.html
        XCTAssertTrue(page.contains("data:image/png;base64,"))
    }

    func testHTMLFromTheRTFBodyWhenThatsAllThereIs() throws {
        let rtf = "{\\rtf1\\ansi\\fromhtml1 {\\*\\htmltag19 <html>}{\\*\\htmltag34 <body>}Hello{\\*\\htmltag42 </body>}{\\*\\htmltag27 </html>}}"
        let msg = makeMSG(strings: [0x0037: "Old style"], binaries: [0x1009: makeCompressedRTF(rtf)])
        let m = try OutlookMessage.read(msg).message
        XCTAssertEqual(m.html, "<html><body>Hello</body></html>")
    }

    func testRefusesOtherFiles() {
        XCTAssertThrowsError(try OutlookMessage.read(Data("hello".utf8))) { XCTAssertEqual($0 as? OutlookMessage.Failure, .notMessage) }
        XCTAssertThrowsError(try OutlookMessage.read(makeCompoundFile([.stream("WordDocument", Data(count: 10))]))) {
            XCTAssertEqual($0 as? OutlookMessage.Failure, .notMessage)
        }
    }
}
