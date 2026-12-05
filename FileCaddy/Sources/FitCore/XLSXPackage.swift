import Foundation
#if canImport(Compression)
import Compression
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

// Excel workbooks (.xlsx) for Convert Spreadsheets: a small ZIP reader and writer, a DEFLATE
// decoder, and SpreadsheetML in and out. Self-contained and prefixed "XLSX" so it never clashes
// with other ZIP code. On macOS the Compression framework inflates and deflates; elsewhere (and
// as a fallback) the pure Swift inflater below reads, and entries are written uncompressed.

// MARK: - ZIP

public enum XLSXZip {
    public struct Entry: Sendable, Equatable {
        public let name: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let compressedSize: Int
        public let size: Int
        let localHeaderOffset: Int
    }

    /// Reads the entries of a ZIP archive held in memory.
    public struct Reader {
        public let entries: [Entry]
        private let bytes: [UInt8]

        public init(_ data: Data) throws {
            let b = [UInt8](data)
            bytes = b
            let bad = ToolFailure("This isn't a readable Excel workbook (.xlsx).",
                                  suggestion: "Open it in Numbers or Excel and save it again as .xlsx, or export it as CSV.")
            guard b.count >= 22 else { throw bad }
            var eocd = -1
            var i = b.count - 22
            let lowest = max(0, b.count - 22 - 65_535)
            while i >= lowest {
                if XLSXZip.u32(b, i) == 0x0605_4B50 { eocd = i; break }
                i -= 1
            }
            guard eocd >= 0 else { throw bad }
            let count = Int(XLSXZip.u16(b, eocd + 10))
            let cdOffset = Int(XLSXZip.u32(b, eocd + 16))
            if count == 0xFFFF || cdOffset == 0xFFFF_FFFF {
                throw ToolFailure("This workbook is too large to read here (ZIP64).",
                                  suggestion: "Save it from Excel or Numbers as CSV, then convert that.")
            }
            var list: [Entry] = []
            var p = cdOffset
            for _ in 0..<count {
                guard p + 46 <= b.count, XLSXZip.u32(b, p) == 0x0201_4B50 else { throw bad }
                let flags = XLSXZip.u16(b, p + 8)
                let method = XLSXZip.u16(b, p + 10)
                let crc = XLSXZip.u32(b, p + 16)
                let csize = Int(XLSXZip.u32(b, p + 20))
                let size = Int(XLSXZip.u32(b, p + 24))
                let nameLen = Int(XLSXZip.u16(b, p + 28))
                let extraLen = Int(XLSXZip.u16(b, p + 30))
                let commentLen = Int(XLSXZip.u16(b, p + 32))
                let offset = Int(XLSXZip.u32(b, p + 42))
                guard p + 46 + nameLen <= b.count else { throw bad }
                let name = String(decoding: b[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
                list.append(Entry(name: name, method: method, flags: flags, crc: crc, compressedSize: csize, size: size, localHeaderOffset: offset))
                p += 46 + nameLen + extraLen + commentLen
            }
            entries = list
        }

        public func entry(named name: String) -> Entry? {
            let key = name.hasPrefix("/") ? String(name.dropFirst()) : name
            return entries.first { $0.name == key } ?? entries.first { $0.name.lowercased() == key.lowercased() }
        }

        public func contains(_ name: String) -> Bool { entry(named: name) != nil }

        /// The uncompressed bytes of an entry, checked against its CRC.
        public func read(_ name: String) throws -> Data {
            guard let e = entry(named: name) else {
                throw ToolFailure("This workbook is missing “\(name)”.", suggestion: "Open it in Excel or Numbers and save it again.")
            }
            return try read(e)
        }

        public func read(_ e: Entry) throws -> Data {
            let damaged = ToolFailure("Part of this workbook is damaged (“\(e.name)”).",
                                      suggestion: "Open it in Excel or Numbers and save it again.")
            if e.flags & 1 != 0 {
                throw ToolFailure("This workbook is password protected.", suggestion: "Remove the password in Excel, then try again.")
            }
            let h = e.localHeaderOffset
            guard h + 30 <= bytes.count, XLSXZip.u32(bytes, h) == 0x0403_4B50 else { throw damaged }
            let start = h + 30 + Int(XLSXZip.u16(bytes, h + 26)) + Int(XLSXZip.u16(bytes, h + 28))
            guard start + e.compressedSize <= bytes.count else { throw damaged }
            let raw = Array(bytes[start..<(start + e.compressedSize)])
            let out: [UInt8]
            switch e.method {
            case 0: out = raw
            case 8:
                guard let inflated = try? XLSXInflate.inflate(raw, expectedSize: e.size) else { throw damaged }
                out = inflated
            default:
                throw ToolFailure("This workbook uses a compression FileCaddy can't read.",
                                  suggestion: "Open it in Excel or Numbers and save it again as .xlsx.")
            }
            guard out.count == e.size, XLSXZip.crc32(out) == e.crc else { throw damaged }
            return Data(out)
        }
    }

    /// Builds a ZIP archive in memory. Entries are deflated where the platform can (macOS), else stored.
    public struct Writer {
        private var body: [UInt8] = []
        private var central: [UInt8] = []
        private var count = 0
        private let time: UInt16
        private let date: UInt16
        public var compress = true

        public init(date now: Date = Date()) {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone.current
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
            let year = max(1980, min(2107, c.year ?? 1980))
            let hour: Int = c.hour ?? 0
            let minute: Int = c.minute ?? 0
            let second: Int = c.second ?? 0
            let month: Int = c.month ?? 1
            let day: Int = c.day ?? 1
            let packedTime: Int = (hour << 11) | (minute << 5) | (second / 2)
            let packedDate: Int = ((year - 1980) << 9) | (month << 5) | day
            time = UInt16(packedTime)
            date = UInt16(packedDate)
        }

        public mutating func add(_ name: String, _ content: Data) {
            add(name, [UInt8](content))
        }

        public mutating func add(_ name: String, _ raw: [UInt8]) {
            let crc = XLSXZip.crc32(raw)
            var method: UInt16 = 0
            var payload = raw
            if compress, let packed = XLSXZip.deflate(raw), packed.count < raw.count {
                method = 8
                payload = packed
            }
            let nameBytes = Array(name.utf8)
            let offset = body.count
            // Local file header.
            XLSXZip.put32(&body, 0x0403_4B50)
            XLSXZip.put16(&body, 20)
            XLSXZip.put16(&body, 0x0800) // names are UTF-8
            XLSXZip.put16(&body, method)
            XLSXZip.put16(&body, time)
            XLSXZip.put16(&body, date)
            XLSXZip.put32(&body, crc)
            XLSXZip.put32(&body, UInt32(payload.count))
            XLSXZip.put32(&body, UInt32(raw.count))
            XLSXZip.put16(&body, UInt16(nameBytes.count))
            XLSXZip.put16(&body, 0)
            body += nameBytes
            body += payload
            // Central directory record.
            XLSXZip.put32(&central, 0x0201_4B50)
            XLSXZip.put16(&central, 20)
            XLSXZip.put16(&central, 20)
            XLSXZip.put16(&central, 0x0800)
            XLSXZip.put16(&central, method)
            XLSXZip.put16(&central, time)
            XLSXZip.put16(&central, date)
            XLSXZip.put32(&central, crc)
            XLSXZip.put32(&central, UInt32(payload.count))
            XLSXZip.put32(&central, UInt32(raw.count))
            XLSXZip.put16(&central, UInt16(nameBytes.count))
            XLSXZip.put16(&central, 0) // extra
            XLSXZip.put16(&central, 0) // comment
            XLSXZip.put16(&central, 0) // disk
            XLSXZip.put16(&central, 0) // internal attributes
            XLSXZip.put32(&central, 0) // external attributes
            XLSXZip.put32(&central, UInt32(offset))
            central += nameBytes
            count += 1
        }

        public func finish() -> Data {
            var out = body
            let cdOffset = out.count
            out += central
            XLSXZip.put32(&out, 0x0605_4B50)
            XLSXZip.put16(&out, 0)
            XLSXZip.put16(&out, 0)
            XLSXZip.put16(&out, UInt16(count))
            XLSXZip.put16(&out, UInt16(count))
            XLSXZip.put32(&out, UInt32(central.count))
            XLSXZip.put32(&out, UInt32(cdOffset))
            XLSXZip.put16(&out, 0)
            return Data(out)
        }
    }

    // MARK: Helpers

    static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        guard i + 1 < b.count else { return 0 }
        return UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        guard i + 3 < b.count else { return 0 }
        return UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    static func put16(_ b: inout [UInt8], _ v: UInt16) {
        b.append(UInt8(v & 0xFF))
        b.append(UInt8(v >> 8))
    }

    static func put32(_ b: inout [UInt8], _ v: UInt32) {
        b.append(UInt8(v & 0xFF))
        b.append(UInt8((v >> 8) & 0xFF))
        b.append(UInt8((v >> 16) & 0xFF))
        b.append(UInt8(v >> 24))
    }

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    public static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    /// Raw DEFLATE (no zlib header), or nil where the platform has no encoder or it didn't help.
    static func deflate(_ raw: [UInt8]) -> [UInt8]? {
        #if canImport(Compression)
        guard raw.count > 64 else { return nil }
        let capacity = raw.count
        var out = [UInt8](repeating: 0, count: capacity)
        let n = raw.withUnsafeBufferPointer { src -> Int in
            out.withUnsafeMutableBufferPointer { dst -> Int in
                compression_encode_buffer(dst.baseAddress!, capacity, src.baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n > 0 else { return nil }
        return Array(out[0..<n])
        #else
        return nil
        #endif
    }
}

// MARK: - DEFLATE decoding

/// Decodes raw DEFLATE (RFC 1951). Uses the Compression framework when it's there and the size
/// is known, else a small pure Swift decoder (after zlib's "puff").
public enum XLSXInflate {
    struct Failure: Error {}

    public static func inflate(_ input: [UInt8], expectedSize: Int? = nil) throws -> [UInt8] {
        #if canImport(Compression)
        if let size = expectedSize, size > 0, !input.isEmpty {
            var out = [UInt8](repeating: 0, count: size)
            let n = input.withUnsafeBufferPointer { src -> Int in
                out.withUnsafeMutableBufferPointer { dst -> Int in
                    compression_decode_buffer(dst.baseAddress!, size, src.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
                }
            }
            if n == size { return out }
        }
        #endif
        return try inflateSwift(input, expectedSize: expectedSize)
    }

    private struct Bits {
        let input: [UInt8]
        var pos = 0
        var buffer: UInt32 = 0
        var count = 0

        mutating func take(_ need: Int) throws -> Int {
            while count < need {
                guard pos < input.count else { throw Failure() }
                buffer |= UInt32(input[pos]) << UInt32(count)
                pos += 1
                count += 8
            }
            let mask: UInt32 = need == 0 ? 0 : (UInt32(1) << UInt32(need)) &- 1
            let value = Int(buffer & mask)
            buffer = need == 32 ? 0 : buffer >> UInt32(need)
            count -= need
            return value
        }

        mutating func alignToByte() {
            buffer = 0
            count = 0
        }
    }

    private struct Huffman {
        var counts = [Int](repeating: 0, count: 16)
        var symbols: [Int]

        init(lengths: [Int]) throws {
            for l in lengths { counts[l] += 1 }
            var left = 1
            for len in 1...15 {
                left <<= 1
                left -= counts[len]
                if left < 0 { throw Failure() }
            }
            var offsets = [Int](repeating: 0, count: 16)
            for len in 1..<15 { offsets[len + 1] = offsets[len] + counts[len] }
            symbols = [Int](repeating: 0, count: lengths.count)
            for (symbol, len) in lengths.enumerated() where len != 0 {
                symbols[offsets[len]] = symbol
                offsets[len] += 1
            }
        }

        func decode(_ bits: inout Bits) throws -> Int {
            var code = 0, first = 0, index = 0
            for len in 1...15 {
                code |= try bits.take(1)
                let count = counts[len]
                if code - count < first { return symbols[index + (code - first)] }
                index += count
                first += count
                first <<= 1
                code <<= 1
            }
            throw Failure()
        }
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
                                   2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let codeLengthOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    static func inflateSwift(_ input: [UInt8], expectedSize: Int? = nil) throws -> [UInt8] {
        var bits = Bits(input: input)
        var out: [UInt8] = []
        out.reserveCapacity(expectedSize ?? input.count * 4)
        var last = 0
        repeat {
            last = try bits.take(1)
            let type = try bits.take(2)
            switch type {
            case 0:
                bits.alignToByte()
                guard bits.pos + 4 <= input.count else { throw Failure() }
                let len = Int(input[bits.pos]) | (Int(input[bits.pos + 1]) << 8)
                let nlen = Int(input[bits.pos + 2]) | (Int(input[bits.pos + 3]) << 8)
                guard len == (~nlen & 0xFFFF) else { throw Failure() }
                bits.pos += 4
                guard bits.pos + len <= input.count else { throw Failure() }
                out += input[bits.pos..<(bits.pos + len)]
                bits.pos += len
            case 1:
                try codes(&bits, &out, fixedLengths, fixedDistances)
            case 2:
                let nlen = try bits.take(5) + 257
                let ndist = try bits.take(5) + 1
                let ncode = try bits.take(4) + 4
                guard nlen <= 286, ndist <= 30 else { throw Failure() }
                var lengths = [Int](repeating: 0, count: 19)
                for i in 0..<ncode { lengths[codeLengthOrder[i]] = try bits.take(3) }
                let lencode = try Huffman(lengths: lengths)
                var all = [Int]()
                all.reserveCapacity(nlen + ndist)
                while all.count < nlen + ndist {
                    let symbol = try lencode.decode(&bits)
                    if symbol < 16 {
                        all.append(symbol)
                    } else {
                        var value = 0
                        var repeatCount: Int
                        if symbol == 16 {
                            guard let previous = all.last else { throw Failure() }
                            value = previous
                            repeatCount = 3 + (try bits.take(2))
                        } else if symbol == 17 {
                            repeatCount = 3 + (try bits.take(3))
                        } else {
                            repeatCount = 11 + (try bits.take(7))
                        }
                        guard all.count + repeatCount <= nlen + ndist else { throw Failure() }
                        all += [Int](repeating: value, count: repeatCount)
                    }
                }
                guard all[256] != 0 else { throw Failure() }
                let litlen = try Huffman(lengths: Array(all[0..<nlen]))
                let dist = try Huffman(lengths: Array(all[nlen...]))
                try codes(&bits, &out, litlen, dist)
            default:
                throw Failure()
            }
        } while last == 0
        return out
    }

    private static let fixedLengths: Huffman = {
        var l = [Int](repeating: 8, count: 288)
        for i in 144..<256 { l[i] = 9 }
        for i in 256..<280 { l[i] = 7 }
        return try! Huffman(lengths: l)
    }()

    private static let fixedDistances: Huffman = try! Huffman(lengths: [Int](repeating: 5, count: 30))

    private static func codes(_ bits: inout Bits, _ out: inout [UInt8], _ lencode: Huffman, _ distcode: Huffman) throws {
        while true {
            var symbol = try lencode.decode(&bits)
            if symbol < 256 {
                out.append(UInt8(symbol))
            } else if symbol == 256 {
                return
            } else {
                symbol -= 257
                guard symbol < 29 else { throw Failure() }
                let length = lengthBase[symbol] + (try bits.take(lengthExtra[symbol]))
                let dsym = try distcode.decode(&bits)
                guard dsym < 30 else { throw Failure() }
                let distance = distBase[dsym] + (try bits.take(distExtra[dsym]))
                guard distance <= out.count else { throw Failure() }
                let from = out.count - distance
                for k in 0..<length { out.append(out[from + k]) }
            }
        }
    }
}

// MARK: - SpreadsheetML

/// Reads and writes Excel workbooks as tables of text. Reading keeps what a cell shows as plain
/// text: shared and inline strings, numbers (tidied to 15 significant digits), TRUE/FALSE,
/// error codes, and dates as YYYY-MM-DD (from the cell's number format, 1900 or 1904 based).
/// Formulas give their last calculated value.
public enum XLSXWorkbook {
    public struct Sheet: Sendable, Equatable {
        public var name: String
        public var rows: [[String]]
        public init(name: String, rows: [[String]]) {
            self.name = name
            self.rows = rows
        }
    }

    /// Excel's limits on one sheet.
    public static let maxRows = 1_048_576
    public static let maxColumns = 16_384

    public static func isWorkbook(_ data: Data) -> Bool {
        data.count > 4 && data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04])
    }

    // MARK: Reading

    public static func read(_ data: Data) throws -> [Sheet] {
        guard isWorkbook(data) else {
            if data.prefix(8) == Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) {
                throw ToolFailure("This is an older Excel file (.xls), which FileCaddy can't read.",
                                  suggestion: "Open it in Excel or Numbers and save it as .xlsx or CSV first.")
            }
            throw ToolFailure("This isn't an Excel workbook (.xlsx).", suggestion: "Check the file opens in Numbers or Excel.")
        }
        let zip = try XLSXZip.Reader(data)
        var workbookPath = "xl/workbook.xml"
        if let rels = try? zip.read("_rels/.rels") {
            for r in relationships(rels) where r.type.hasSuffix("/officeDocument") {
                workbookPath = resolve(r.target, base: "")
            }
        }
        guard zip.contains(workbookPath) else {
            throw ToolFailure("This file has no spreadsheet in it.", suggestion: "Check it's an Excel workbook and not a Word or PowerPoint file.")
        }
        let workbook = parseWorkbook(try zip.read(workbookPath))
        let folder = NSString(string: workbookPath).deletingLastPathComponent
        let relsPath = (folder.isEmpty ? "" : folder + "/") + "_rels/" + NSString(string: workbookPath).lastPathComponent + ".rels"
        let rels = (try? zip.read(relsPath)).map(relationships) ?? []
        var targets: [String: String] = [:]
        var sharedPath = folder + "/sharedStrings.xml"
        var stylesPath = folder + "/styles.xml"
        for r in rels {
            let path = resolve(r.target, base: folder)
            targets[r.id] = path
            if r.type.hasSuffix("/sharedStrings") { sharedPath = path }
            if r.type.hasSuffix("/styles") { stylesPath = path }
        }
        let shared = (try? zip.read(sharedPath)).map(parseSharedStrings) ?? []
        let dateStyles = (try? zip.read(stylesPath)).map(parseDateStyles) ?? []

        var sheets: [Sheet] = []
        for (index, s) in workbook.sheets.enumerated() {
            var path = s.relationID.flatMap { targets[$0] } ?? "\(folder)/worksheets/sheet\(index + 1).xml"
            if !zip.contains(path) { path = "\(folder)/worksheets/sheet\(index + 1).xml" }
            guard zip.contains(path) else { continue } // a chart sheet
            let rows = parseSheet(try zip.read(path), shared: shared, dateStyles: dateStyles, date1904: workbook.date1904)
            sheets.append(Sheet(name: s.name, rows: rows))
        }
        return sheets
    }

    struct Relationship {
        let id: String, type: String, target: String
    }

    static func relationships(_ data: Data) -> [Relationship] {
        var out: [Relationship] = []
        XMLEventReader.run(data, start: { name, attrs in
            if name == "Relationship" {
                out.append(Relationship(id: attrs["Id"] ?? "", type: attrs["Type"] ?? "", target: attrs["Target"] ?? ""))
            }
        })
        return out
    }

    /// "worksheets/sheet1.xml" relative to "xl", or "/xl/worksheets/sheet1.xml".
    static func resolve(_ target: String, base: String) -> String {
        if target.hasPrefix("/") { return String(target.dropFirst()) }
        var parts = base.isEmpty ? [] : base.split(separator: "/").map(String.init)
        for piece in target.split(separator: "/") {
            if piece == ".." { if !parts.isEmpty { parts.removeLast() } } else if piece != "." { parts.append(String(piece)) }
        }
        return parts.joined(separator: "/")
    }

    struct WorkbookInfo {
        var sheets: [(name: String, relationID: String?)] = []
        var date1904 = false
    }

    static func parseWorkbook(_ data: Data) -> WorkbookInfo {
        var info = WorkbookInfo()
        XMLEventReader.run(data, start: { name, attrs in
            if name == "sheet" {
                let rid = attrs.first(where: { $0.key == "id" || $0.key.hasSuffix(":id") })?.value
                info.sheets.append((name: attrs["name"] ?? "Sheet\(info.sheets.count + 1)", relationID: rid))
            } else if name == "workbookPr" {
                let v = (attrs["date1904"] ?? "").lowercased()
                info.date1904 = v == "1" || v == "true"
            }
        })
        return info
    }

    static func parseSharedStrings(_ data: Data) -> [String] {
        var out: [String] = []
        var current = ""
        var inItem = false, inText = false, inPhonetic = false
        XMLEventReader.run(data, start: { name, _ in
            switch name {
            case "si": inItem = true; current = ""
            case "t": inText = true
            case "rPh": inPhonetic = true
            default: break
            }
        }, end: { name in
            switch name {
            case "si": inItem = false; out.append(current)
            case "t": inText = false
            case "rPh": inPhonetic = false
            default: break
            }
        }, text: { s in
            if inItem && inText && !inPhonetic { current += s }
        })
        return out
    }

    /// For each cell style (index into cellXfs), whether its number format shows a date or time.
    static func parseDateStyles(_ data: Data) -> [Bool] {
        var custom: [Int: String] = [:]
        var formats: [Int] = []
        var inCellXfs = false
        XMLEventReader.run(data, start: { name, attrs in
            if name == "numFmt", let id = attrs["numFmtId"].flatMap(Int.init) {
                custom[id] = attrs["formatCode"] ?? ""
            } else if name == "cellXfs" {
                inCellXfs = true
            } else if name == "xf" && inCellXfs {
                formats.append(attrs["numFmtId"].flatMap(Int.init) ?? 0)
            }
        }, end: { name in
            if name == "cellXfs" { inCellXfs = false }
        })
        return formats.map { id in
            if let code = custom[id] { return isDateFormat(code) }
            return (14...22).contains(id) || (27...36).contains(id) || (45...47).contains(id) || (50...58).contains(id)
        }
    }

    /// Whether a number format code shows a date or time ("yyyy-mm-dd", "h:mm AM/PM"), ignoring
    /// quoted text, [colours] and escaped characters.
    static func isDateFormat(_ code: String) -> Bool {
        var plain = ""
        var inQuote = false, inBracket = false, escape = false
        for ch in code {
            if escape { escape = false; continue }
            if inQuote { if ch == "\"" { inQuote = false }; continue }
            if inBracket { if ch == "]" { inBracket = false }; continue }
            switch ch {
            case "\"": inQuote = true
            case "[": inBracket = true
            case "\\", "_", "*": escape = true
            default: plain.append(ch)
            }
        }
        let lower = plain.lowercased()
        if lower == "general" || lower.isEmpty { return false }
        return lower.contains(where: { "ydhs".contains($0) }) || (lower.contains("m") && !lower.contains("e"))
            && lower.rangeOfCharacter(from: CharacterSet(charactersIn: "0#?")) == nil
    }

    static func parseSheet(_ data: Data, shared: [String], dateStyles: [Bool], date1904: Bool) -> [[String]] {
        var rows: [[String]] = []
        var rowIndex = -1
        var colIndex = -1
        var cellType = ""
        var cellStyle = 0
        var value = ""
        var collecting = false
        var inInline = false
        var hasValue = false

        func store(_ text: String) {
            guard rowIndex >= 0, colIndex >= 0, colIndex < maxColumns else { return }
            while rows.count <= rowIndex { rows.append([]) }
            if rows[rowIndex].count <= colIndex {
                rows[rowIndex] += [String](repeating: "", count: colIndex + 1 - rows[rowIndex].count)
            }
            rows[rowIndex][colIndex] = text
        }

        XMLEventReader.run(data, start: { name, attrs in
            switch name {
            case "row":
                if let r = attrs["r"].flatMap(Int.init), r >= 1 { rowIndex = r - 1 } else { rowIndex += 1 }
                colIndex = -1
            case "c":
                if let ref = attrs["r"], let col = columnIndex(ref) { colIndex = col } else { colIndex += 1 }
                cellType = attrs["t"] ?? "n"
                cellStyle = attrs["s"].flatMap(Int.init) ?? 0
                value = ""
                hasValue = false
            case "v":
                collecting = true
                hasValue = true
            case "is":
                inInline = true
                hasValue = true
            case "t":
                if inInline { collecting = true }
            default: break
            }
        }, end: { name in
            switch name {
            case "v": collecting = false
            case "t": if inInline { collecting = false }
            case "is": inInline = false
            case "c":
                guard hasValue else { return }
                let text: String
                switch cellType {
                case "s": text = Int(value.trimmingCharacters(in: .whitespaces)).flatMap { $0 < shared.count ? shared[$0] : nil } ?? ""
                case "b": text = value == "1" ? "TRUE" : "FALSE"
                case "str", "inlineStr", "e", "d": text = value
                default:
                    if cellStyle < dateStyles.count, dateStyles[cellStyle], let serial = Double(value) {
                        text = dateText(serial: serial, date1904: date1904)
                    } else {
                        text = tidyNumber(value)
                    }
                }
                store(text)
            default: break
            }
        }, text: { s in
            if collecting { value += s }
        })
        while let last = rows.last, last.allSatisfy({ $0.isEmpty }) { rows.removeLast() }
        return rows
    }

    /// "B12" → 1 (zero-based column).
    public static func columnIndex(_ ref: String) -> Int? {
        var n = 0
        var any = false
        for u in ref.unicodeScalars {
            let v = u.value
            if v >= 65 && v <= 90 { n = n * 26 + Int(v - 64); any = true } else if v >= 97 && v <= 122 { n = n * 26 + Int(v - 96); any = true } else { break }
        }
        return any ? n - 1 : nil
    }

    /// 0 → "A", 27 → "AB".
    public static func columnName(_ index: Int) -> String {
        var n = index + 1
        var s = ""
        while n > 0 {
            let r = (n - 1) % 26
            s = String(UnicodeScalar(UInt8(65 + r))) + s
            n = (n - 1) / 26
        }
        return s
    }

    /// Excel stores 0.1 as 0.10000000000000001; show what Excel shows.
    static func tidyNumber(_ s: String) -> String {
        guard s.count > 15 || s.contains("E") || s.contains("e"), let d = Double(s) else { return s }
        var t = String(format: "%.15g", d)
        if t.contains("e") { return t }
        if t.contains(".") {
            while t.hasSuffix("0") { t.removeLast() }
            if t.hasSuffix(".") { t.removeLast() }
        }
        return t
    }

    /// An Excel date serial as "2024-05-12", "2024-05-12 14:30:00" or "14:30:00".
    public static func dateText(serial: Double, date1904: Bool) -> String {
        var days = serial
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let base: Date
        if date1904 {
            base = cal.date(from: DateComponents(year: 1904, month: 1, day: 1))!
        } else {
            base = cal.date(from: DateComponents(year: 1899, month: 12, day: 30))!
            if serial < 60 { days += 1 } // Excel's imaginary 29 Feb 1900
        }
        let seconds = (days * 86_400).rounded()
        let date = base.addingTimeInterval(seconds)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let hasTime = serial.truncatingRemainder(dividingBy: 1) != 0
        let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        let time = String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        if serial < 1 && serial >= 0 { return time }
        return hasTime ? "\(day) \(time)" : day
    }

    // MARK: Writing

    public struct WriteOptions: Sendable {
        /// Write values that look like plain numbers as numbers (not "007", not 16+ digit IDs).
        public var numbersAsNumbers = true
        /// Bold first row, frozen while scrolling.
        public var headerRow = true
        public init() {}
    }

    /// A workbook with one sheet per table. Throws when a table is bigger than Excel allows.
    public static func write(_ sheets: [Sheet], options: WriteOptions = WriteOptions()) throws -> Data {
        var shared: [String] = []
        var sharedIndex: [String: Int] = [:]
        var sheetXML: [[UInt8]] = []
        let names = uniqueSheetNames(sheets.map(\.name))
        for sheet in sheets {
            if sheet.rows.count > maxRows {
                throw ToolFailure("“\(sheet.name)” has \(sheet.rows.count) rows, more than Excel's limit of 1,048,576.",
                                  suggestion: "Split it into smaller files with Split CSV first, or keep it as CSV.")
            }
            let width = sheet.rows.map(\.count).max() ?? 0
            if width > maxColumns {
                throw ToolFailure("“\(sheet.name)” has \(width) columns, more than Excel's limit of 16,384.",
                                  suggestion: "Keep it as CSV, or remove some columns first.")
            }
            sheetXML.append(worksheet(sheet.rows, width: width, options: options) { text in
                if let i = sharedIndex[text] { return i }
                let i = shared.count
                shared.append(text)
                sharedIndex[text] = i
                return i
            })
        }

        var zip = XLSXZip.Writer()
        var types = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        types += "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        types += "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
        types += "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        types += "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>"
        for i in sheets.indices {
            types += "<Override PartName=\"/xl/worksheets/sheet\(i + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }
        types += "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>"
        types += "<Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml\"/>"
        types += "<Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/>"
        types += "</Types>"
        zip.add("[Content_Types].xml", Data(types.utf8))

        zip.add("_rels/.rels", Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>"
            + "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties\" Target=\"docProps/app.xml\"/>"
            + "</Relationships>").utf8))
        zip.add("docProps/app.xml", Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\"><Application>FileCaddy</Application></Properties>").utf8))

        var wb = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        wb += "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">"
        wb += "<bookViews><workbookView/></bookViews><sheets>"
        for (i, name) in names.enumerated() {
            wb += "<sheet name=\"\(xmlEscape(name))\" sheetId=\"\(i + 1)\" r:id=\"rId\(i + 1)\"/>"
        }
        wb += "</sheets></workbook>"
        zip.add("xl/workbook.xml", Data(wb.utf8))

        var rels = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        rels += "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        for i in sheets.indices {
            rels += "<Relationship Id=\"rId\(i + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(i + 1).xml\"/>"
        }
        rels += "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        rels += "<Relationship Id=\"rId\(sheets.count + 2)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>"
        rels += "</Relationships>"
        zip.add("xl/_rels/workbook.xml.rels", Data(rels.utf8))

        zip.add("xl/styles.xml", Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
            + "<fonts count=\"2\"><font><sz val=\"12\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"12\"/><name val=\"Calibri\"/></font></fonts>"
            + "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
            + "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"
            + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
            + "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>"
            + "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs>"
            + "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>"
            + "</styleSheet>").utf8))

        var ss: [UInt8] = Array(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<sst xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" count=\"\(shared.count)\" uniqueCount=\"\(shared.count)\">").utf8)
        for s in shared {
            ss += Array("<si>\(textElement(s))</si>".utf8)
        }
        ss += Array("</sst>".utf8)
        zip.add("xl/sharedStrings.xml", ss)

        for (i, xml) in sheetXML.enumerated() {
            zip.add("xl/worksheets/sheet\(i + 1).xml", xml)
        }
        return zip.finish()
    }

    static func worksheet(_ rows: [[String]], width: Int, options: WriteOptions, intern: (String) -> Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(rows.count * max(width, 1) * 16 + 512)
        out += Array(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">").utf8)
        if width > 0 && !rows.isEmpty {
            out += Array("<dimension ref=\"A1:\(columnName(width - 1))\(rows.count)\"/>".utf8)
        }
        if options.headerRow && rows.count > 1 {
            out += Array("<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>".utf8)
        }
        if width > 0 {
            var widths = [Int](repeating: 6, count: width)
            for row in rows.prefix(500) {
                for (c, v) in row.enumerated() where c < width { widths[c] = max(widths[c], min(60, v.count + 2)) }
            }
            out += Array("<cols>".utf8)
            for (c, w) in widths.enumerated() {
                out += Array("<col min=\"\(c + 1)\" max=\"\(c + 1)\" width=\"\(w)\" customWidth=\"1\"/>".utf8)
            }
            out += Array("</cols>".utf8)
        }
        out += Array("<sheetData>".utf8)
        let letters = (0..<width).map(columnName)
        for (r, row) in rows.enumerated() {
            out += Array("<row r=\"\(r + 1)\">".utf8)
            let bold = options.headerRow && r == 0 && rows.count > 1
            for (c, value) in row.enumerated() where !value.isEmpty {
                let ref = "\(letters[c])\(r + 1)"
                let style = bold ? " s=\"1\"" : ""
                if options.numbersAsNumbers && !bold && looksLikeNumber(value) {
                    out += Array("<c r=\"\(ref)\"\(style)><v>\(value)</v></c>".utf8)
                } else {
                    out += Array("<c r=\"\(ref)\"\(style) t=\"s\"><v>\(intern(value))</v></c>".utf8)
                }
            }
            out += Array("</row>".utf8)
        }
        out += Array("</sheetData></worksheet>".utf8)
        return out
    }

    /// Plain numbers only: "-12", "3.25", "1200". Not "007", "1,200", "+44…", "1e5" or IDs over 15 digits.
    public static func looksLikeNumber(_ s: String) -> Bool {
        let u = Array(s.utf8)
        guard !u.isEmpty, u.count <= 17 else { return false }
        var i = 0
        if u[0] == UInt8(ascii: "-") { i = 1 }
        guard i < u.count else { return false }
        let digit: (UInt8) -> Bool = { $0 >= 48 && $0 <= 57 }
        let intStart = i
        while i < u.count && digit(u[i]) { i += 1 }
        let intLen = i - intStart
        guard intLen > 0 else { return false }
        if intLen > 1 && u[intStart] == UInt8(ascii: "0") { return false }
        var digits = intLen
        if i < u.count {
            guard u[i] == UInt8(ascii: "."), i + 1 < u.count else { return false }
            i += 1
            let fracStart = i
            while i < u.count && digit(u[i]) { i += 1 }
            guard i == u.count, i > fracStart else { return false }
            digits += i - fracStart
        }
        return digits <= 15
    }

    static func uniqueSheetNames(_ names: [String]) -> [String] {
        var out: [String] = []
        var taken = Set<String>()
        for (i, raw) in names.enumerated() {
            var name = String(raw.map { "[]:*?/\\".contains($0) ? "-" : $0 }).trimmingCharacters(in: .whitespaces)
            while name.hasPrefix("'") { name.removeFirst() }
            while name.hasSuffix("'") { name.removeLast() }
            if name.isEmpty { name = "Sheet\(i + 1)" }
            name = String(name.prefix(31))
            var candidate = name
            var n = 2
            while taken.contains(candidate.lowercased()) {
                let suffix = " \(n)"
                candidate = String(name.prefix(31 - suffix.count)) + suffix
                n += 1
            }
            taken.insert(candidate.lowercased())
            out.append(candidate)
        }
        return out
    }

    static func textElement(_ s: String) -> String {
        let clean = xmlEscape(s)
        let preserve = s.first?.isWhitespace == true || s.last?.isWhitespace == true || s.contains("\n")
        return preserve ? "<t xml:space=\"preserve\">\(clean)</t>" : "<t>\(clean)</t>"
    }

    /// Escapes text for XML and drops characters XML can't hold (most control characters).
    public static func xmlEscape(_ s: String) -> String {
        var out = ""
        out.unicodeScalars.reserveCapacity(s.unicodeScalars.count)
        for u in s.unicodeScalars {
            switch u {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default:
                let v = u.value
                if v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D { continue }
                if v == 0xFFFE || v == 0xFFFF { continue }
                out.unicodeScalars.append(u)
            }
        }
        return out
    }
}

// MARK: - XML events

/// Foundation's streaming XML parser with closures. Element names lose their namespace prefix
/// ("x:row" → "row"), as some workbook writers use one.
final class XMLEventReader: NSObject, XMLParserDelegate {
    private let onStart: (String, [String: String]) -> Void
    private let onEnd: (String) -> Void
    private let onText: (String) -> Void
    private(set) var error: Error?
    private(set) var errorLine = 0
    private(set) var errorColumn = 0

    init(start: @escaping (String, [String: String]) -> Void, end: @escaping (String) -> Void, text: @escaping (String) -> Void) {
        onStart = start
        onEnd = end
        onText = text
    }

    /// Parses `data`; returns false (with `error`) when the XML is broken.
    @discardableResult
    static func run(_ data: Data, start: @escaping (String, [String: String]) -> Void = { _, _ in },
                    end: @escaping (String) -> Void = { _ in }, text: @escaping (String) -> Void = { _ in }) -> Bool {
        let events = XMLEventReader(start: start, end: end, text: text)
        return events.parse(data)
    }

    @discardableResult
    func parse(_ data: Data) -> Bool {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        if !ok {
            error = parser.parserError
            errorLine = parser.lineNumber
            errorColumn = parser.columnNumber
        }
        return ok
    }

    static func local(_ name: String) -> String {
        if let i = name.lastIndex(of: ":") { return String(name[name.index(after: i)...]) }
        return name
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        onStart(Self.local(elementName), attributeDict)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        onEnd(Self.local(elementName))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        onText(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        onText(String(decoding: CDATABlock, as: UTF8.self))
    }
}
