import Foundation

/// One-dimensional barcodes for Barcode Maker: Code 128, EAN-13, UPC-A, EAN-8 and Code 39, written
/// by us from the published symbol tables (no third-party code), with check digits worked out or
/// checked. Each becomes a row of modules (true = bar) that the tool draws as PNG, SVG or PDF.
/// PDF417 and Aztec come from Core Image in FitTools and use `BarcodeMatrix` for SVG.
public enum Barcode {
    public enum Symbology: String, Sendable, CaseIterable {
        case code128, ean13, upca, ean8, code39, pdf417, aztec

        public var name: String {
            switch self {
            case .code128: return "Code 128"
            case .ean13: return "EAN-13"
            case .upca: return "UPC-A"
            case .ean8: return "EAN-8"
            case .code39: return "Code 39"
            case .pdf417: return "PDF417"
            case .aztec: return "Aztec"
            }
        }

        /// Two-dimensional codes are drawn from Core Image's generators, not from `encode`.
        public var isTwoDimensional: Bool { self == .pdf417 || self == .aztec }

        /// Quiet zone each side, in modules, as the specifications ask.
        public var quietZone: Int {
            switch self {
            case .ean13, .upca: return 11
            case .ean8: return 7
            case .code128, .code39: return 10
            case .pdf417, .aztec: return 2
            }
        }

        public init?(name: String) {
            let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
            switch key {
            case "code128", "128": self = .code128
            case "ean13", "ean", "gtin13", "jan": self = .ean13
            case "upca", "upc", "gtin12": self = .upca
            case "ean8", "gtin8": self = .ean8
            case "code39", "39", "code3of9": self = .code39
            case "pdf417", "pdf": self = .pdf417
            case "aztec": self = .aztec
            default: return nil
            }
        }
    }

    /// A one-dimensional code ready to draw.
    public struct Symbol: Sendable, Equatable {
        public var modules: [Bool]
        /// What's printed under the bars (with the check digit when there is one).
        public var text: String
        /// The data as stored, check digit included for EAN/UPC.
        public var data: String
        public var symbology: Symbology
    }

    public enum Error: Swift.Error, Equatable {
        case empty
        case invalid(String)
    }

    /// The most characters one code takes (longer barcodes don't scan reliably).
    public static let maxLength = 80

    public static func encode(_ raw: String, as symbology: Symbology, code39CheckDigit: Bool = false) throws -> Symbol {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Error.empty }
        switch symbology {
        case .code128: return try code128(text)
        case .ean13: return try ean13(text)
        case .upca: return try upcA(text)
        case .ean8: return try ean8(text)
        case .code39: return try code39(text, checkDigit: code39CheckDigit)
        case .pdf417, .aztec:
            throw Error.invalid("\(symbology.name) is a two-dimensional code and is made by Core Image.")
        }
    }

    // MARK: EAN and UPC

    /// The GS1 check digit for the digits before it (weights 3 and 1 from the right).
    public static func gs1CheckDigit(_ digits: [Int]) -> Int {
        var sum = 0
        for (i, d) in digits.reversed().enumerated() { sum += d * (i % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10
    }

    static let eanL = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
    static let eanG = ["0100111", "0110011", "0011011", "0100001", "0011101", "0111001", "0000101", "0010001", "0001001", "0010111"]
    static let eanR = ["1110010", "1100110", "1101100", "1000010", "1011100", "1001110", "1010000", "1000100", "1001000", "1110100"]
    /// Which of the left six digits use the G set, by the first digit of an EAN-13.
    static let eanParity = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]

    /// Digits with the check digit added (when `length - 1` are given) or checked (when `length` are).
    static func gs1Digits(_ text: String, length: Int, name: String) throws -> [Int] {
        let cleaned = text.filter { $0 != " " && $0 != "-" }
        guard cleaned.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw Error.invalid("\(name) holds digits only, and “\(text)” has other characters.")
        }
        var digits = cleaned.compactMap { $0.wholeNumberValue }
        if digits.count == length - 1 {
            digits.append(gs1CheckDigit(digits))
        } else if digits.count == length {
            let expected = gs1CheckDigit(Array(digits.dropLast()))
            guard digits.last == expected else {
                throw Error.invalid("“\(text)” has the wrong check digit for \(name): the last digit should be \(expected).")
            }
        } else {
            throw Error.invalid("\(name) needs \(length - 1) digits (or \(length) with the check digit); “\(text)” has \(digits.count).")
        }
        return digits
    }

    static func bits(_ s: String) -> [Bool] { s.map { $0 == "1" } }

    public static func ean13(_ text: String) throws -> Symbol {
        let d = try gs1Digits(text, length: 13, name: "EAN-13")
        return Symbol(modules: ean13Modules(d), text: d.map(String.init).joined(), data: d.map(String.init).joined(), symbology: .ean13)
    }

    static func ean13Modules(_ d: [Int]) -> [Bool] {
        var s = "101"
        let parity = Array(eanParity[d[0]])
        for i in 1...6 { s += parity[i - 1] == "G" ? eanG[d[i]] : eanL[d[i]] }
        s += "01010"
        for i in 7...12 { s += eanR[d[i]] }
        s += "101"
        return bits(s)
    }

    /// UPC-A is EAN-13 with a leading 0.
    public static func upcA(_ text: String) throws -> Symbol {
        let d = try gs1Digits(text, length: 12, name: "UPC-A")
        let digits = d.map(String.init).joined()
        return Symbol(modules: ean13Modules([0] + d), text: digits, data: digits, symbology: .upca)
    }

    public static func ean8(_ text: String) throws -> Symbol {
        let d = try gs1Digits(text, length: 8, name: "EAN-8")
        var s = "101"
        for i in 0...3 { s += eanL[d[i]] }
        s += "01010"
        for i in 4...7 { s += eanR[d[i]] }
        s += "101"
        let digits = d.map(String.init).joined()
        return Symbol(modules: bits(s), text: digits, data: digits, symbology: .ean8)
    }

    // MARK: Code 39

    /// Code 39's characters in check-digit order, and each one's 9 elements (bar, space, bar, …;
    /// 1 = wide). The start and stop character is "*".
    static let code39Characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%")
    static let code39Patterns: [Character: String] = [
        "0": "000110100", "1": "100100001", "2": "001100001", "3": "101100000", "4": "000110001",
        "5": "100110000", "6": "001110000", "7": "000100101", "8": "100100100", "9": "001100100",
        "A": "100001001", "B": "001001001", "C": "101001000", "D": "000011001", "E": "100011000",
        "F": "001011000", "G": "000001101", "H": "100001100", "I": "001001100", "J": "000011100",
        "K": "100000011", "L": "001000011", "M": "101000010", "N": "000010011", "O": "100010010",
        "P": "001010010", "Q": "000000111", "R": "100000110", "S": "001000110", "T": "000010110",
        "U": "110000001", "V": "011000001", "W": "111000000", "X": "010010001", "Y": "110010000",
        "Z": "011010000", "-": "010000101", ".": "110000100", " ": "011000100", "$": "010101000",
        "/": "010100010", "+": "010001010", "%": "000101010", "*": "010010100",
    ]

    /// Wide elements are three modules, narrow ones one; characters are split by a narrow space.
    public static func code39(_ text: String, checkDigit: Bool = false) throws -> Symbol {
        let upper = text.uppercased()
        guard upper.count <= maxLength else { throw Error.invalid("“\(text.prefix(30))…” is too long for one barcode.") }
        if let bad = upper.first(where: { !code39Characters.contains($0) }) {
            throw Error.invalid("Code 39 can't hold “\(bad)”. It takes A–Z, 0–9, space and - . $ / + %. Use Code 128 for other characters.")
        }
        var data = upper
        if checkDigit {
            let sum = upper.reduce(0) { $0 + (code39Characters.firstIndex(of: $1) ?? 0) }
            data.append(code39Characters[sum % 43])
        }
        var modules: [Bool] = []
        for (i, c) in ("*" + data + "*").enumerated() {
            if i > 0 { modules.append(false) }
            let pattern = Array(code39Patterns[c]!)
            for (j, w) in pattern.enumerated() {
                let bar = j % 2 == 0
                modules += Array(repeating: bar, count: w == "1" ? 3 : 1)
            }
        }
        return Symbol(modules: modules, text: "*" + data + "*", data: data, symbology: .code39)
    }

    // MARK: Code 128

    /// Bar and space widths of Code 128's 107 symbols (values 0…102, Start A/B/C, and Stop).
    static let code128Widths: [String] = [
        "212222", "222122", "222221", "121223", "121322", "131222", "122213", "122312", "132212", "221213",
        "221312", "231212", "112232", "122132", "122231", "113222", "123122", "123221", "223211", "221132",
        "221231", "213212", "223112", "312131", "311222", "321122", "321221", "312212", "322112", "322211",
        "212123", "212321", "232121", "111323", "131123", "131321", "112313", "132113", "132311", "211313",
        "231113", "231311", "112133", "112331", "132131", "113123", "113321", "133121", "313121", "211331",
        "231131", "213113", "213311", "213131", "311123", "311321", "331121", "312113", "312311", "332111",
        "314111", "221411", "431111", "111224", "111422", "121124", "121421", "141122", "141221", "112214",
        "112412", "122114", "122411", "142112", "142211", "241211", "221114", "413111", "241112", "134111",
        "111242", "121142", "121241", "114212", "124112", "124211", "411212", "421112", "421211", "212141",
        "214121", "412121", "111143", "111341", "131141", "114113", "114311", "411113", "411311", "113141",
        "114131", "311141", "411131", "211412", "211214", "211232", "2331112",
    ]
    static let startA = 103, startB = 104, startC = 105, stop = 106
    static let codeA = 101, codeB = 100, codeC = 99, shift = 98

    /// The symbol values for `text`: code set B for text, C for runs of four or more digits
    /// (two per symbol), A for control characters. Ends with the check value (not the stop).
    public static func code128Values(_ text: String) throws -> [Int] {
        let bytes = Array(text.unicodeScalars)
        guard bytes.count <= maxLength else { throw Error.invalid("“\(text.prefix(30))…” is too long for one barcode.") }
        if let bad = bytes.first(where: { $0.value > 127 }) {
            throw Error.invalid("Code 128 holds plain ASCII text, and “\(Character(bad))” isn't. Use a QR code for other characters.")
        }
        let codes = bytes.map { Int($0.value) }
        func digitRun(from i: Int) -> Int {
            var n = 0
            while i + n < codes.count, (48...57).contains(codes[i + n]) { n += 1 }
            return n
        }
        enum CodeSet { case a, b, c }
        var values: [Int] = []
        var set: CodeSet
        var i = 0
        let firstRun = digitRun(from: 0)
        if firstRun >= 4 || (firstRun == codes.count && firstRun >= 2 && firstRun % 2 == 0) {
            set = .c
            values.append(startC)
        } else if let first = codes.first, first < 32 {
            set = .a
            values.append(startA)
        } else {
            set = .b
            values.append(startB)
        }
        while i < codes.count {
            let run = digitRun(from: i)
            if set == .c {
                if run >= 2 {
                    values.append((codes[i] - 48) * 10 + (codes[i + 1] - 48))
                    i += 2
                    continue
                }
                let next = codes[i]
                if next < 32 { set = .a; values.append(codeA) } else { set = .b; values.append(codeB) }
                continue
            }
            // Switch to C for an even run of 4+ digits (an odd run keeps its first digit here).
            if run >= 4 {
                if run % 2 == 1 {
                    values.append(value(codes[i], in: set == .a))
                    i += 1
                }
                set = .c
                values.append(codeC)
                continue
            }
            let c = codes[i]
            if set == .b && c < 32 {
                set = .a
                values.append(codeA)
            } else if set == .a && c >= 96 {
                set = .b
                values.append(codeB)
            }
            values.append(value(c, in: set == .a))
            i += 1
        }
        var sum = values[0]
        for (k, v) in values.enumerated().dropFirst() { sum += k * v }
        values.append(sum % 103)
        return values
    }

    /// The value of an ASCII code in code set A (controls and upper case) or B (printable).
    static func value(_ c: Int, in setA: Bool) -> Int {
        if setA { return c < 32 ? c + 64 : c - 32 }
        return c - 32
    }

    public static func code128(_ text: String) throws -> Symbol {
        let values = try code128Values(text)
        var modules: [Bool] = []
        for v in values + [stop] {
            for (j, w) in code128Widths[v].enumerated() {
                modules += Array(repeating: j % 2 == 0, count: w.wholeNumberValue ?? 1)
            }
        }
        let printable = text.unicodeScalars.filter { $0.value >= 32 }.map { String(Character($0)) }.joined()
        return Symbol(modules: modules, text: printable, data: text, symbology: .code128)
    }

    // MARK: Lists

    /// The codes in a dropped list: one per line of a text file, or one per row of a CSV (the
    /// column headed code, barcode, ean, upc, gtin, sku or value, else the first; a second column
    /// headed name, label or file names the image). A typed code is always one.
    public static func entries(in text: String, fileExtension: String, onePerLine: Bool, baseName: String) throws -> [QRContent.Entry] {
        let ext = fileExtension.lowercased()
        var result: [QRContent.Entry] = []
        switch ext {
        case "csv", "tsv":
            let table = CSV.parse(text, delimiter: ext == "tsv" ? "\t" : nil)
            let keys = table.header.map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
            let known = ["barcode", "code", "ean", "ean13", "upc", "upca", "gtin", "sku", "isbn", "value", "data", "content", "text"]
            let codeColumn = known.lazy.compactMap { keys.firstIndex(of: $0) }.first
            let nameColumn = ["name", "label", "filename", "file", "title", "product"].lazy.compactMap { keys.firstIndex(of: $0) }.first
            let rows = codeColumn == nil ? [table.header] + table.rows : table.rows
            let column = codeColumn ?? 0
            for row in rows {
                guard column < row.count else { continue }
                let code = row[column].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !code.isEmpty else { continue }
                var name = QRContent.name(for: code)
                if let nameColumn, nameColumn < row.count {
                    let n = row[nameColumn].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !n.isEmpty { name = OutputNaming.sanitize(String(n.prefix(80))) }
                }
                result.append(QRContent.Entry(payload: code, name: name))
            }
        case typedExtension:
            let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !whole.isEmpty { result = [QRContent.Entry(payload: whole, name: baseName)] }
        default:
            if onePerLine {
                result = text.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .map { QRContent.Entry(payload: $0, name: QRContent.name(for: $0)) }
            } else {
                let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !whole.isEmpty { result = [QRContent.Entry(payload: whole, name: baseName)] }
            }
        }
        guard result.count <= QRContent.maxEntries else {
            throw ToolFailure("That's \(result.count) codes; one list can make at most \(QRContent.maxEntries).",
                              suggestion: "Split the list into smaller files.")
        }
        return result
    }

    /// Text typed into the app: always one code.
    public static let typedExtension = "barcodetext"

    // MARK: SVG

    /// An SVG of a one-dimensional code: `moduleWidth` user units per module, bars `height` tall,
    /// with the text underneath when `showText` is on. Adjacent bars are merged into one rectangle.
    public static func svg(_ symbol: Symbol, moduleWidth: Double, height: Double, quietZone: Int,
                           foreground: String, background: String?, showText: Bool) -> String {
        let total = symbol.modules.count + 2 * quietZone
        let width = Double(total) * moduleWidth
        let fontSize = max(8, moduleWidth * 9)
        let textBand = showText ? fontSize * 1.4 : 0
        let fullHeight = height + textBand
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        out += "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(n(width))\" height=\"\(n(fullHeight))\" viewBox=\"0 0 \(n(width)) \(n(fullHeight))\" shape-rendering=\"crispEdges\">\n"
        if let background { out += "<rect width=\"100%\" height=\"100%\" fill=\"\(background)\"/>\n" }
        out += "<path fill=\"\(foreground)\" d=\""
        var i = 0
        let m = symbol.modules
        while i < m.count {
            guard m[i] else { i += 1; continue }
            var j = i
            while j < m.count, m[j] { j += 1 }
            let x = Double(quietZone + i) * moduleWidth
            out += "M\(n(x)) 0h\(n(Double(j - i) * moduleWidth))v\(n(height))h-\(n(Double(j - i) * moduleWidth))z"
            i = j
        }
        out += "\"/>\n"
        if showText {
            out += "<text x=\"\(n(width / 2))\" y=\"\(n(height + fontSize * 1.15))\" font-family=\"Helvetica, Arial, sans-serif\" font-size=\"\(n(fontSize))\" text-anchor=\"middle\" fill=\"\(foreground)\">\(PackageXML.escape(symbol.text))</text>\n"
        }
        out += "</svg>\n"
        return out
    }

    static func n(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}

/// A two-dimensional code's modules (PDF417, Aztec), read from Core Image's output, for SVG.
public struct BarcodeMatrix: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// Row by row from the top.
    public let dark: [Bool]

    public init(width: Int, height: Int, dark: [Bool]) {
        self.width = width
        self.height = height
        self.dark = dark
    }

    public subscript(x x: Int, y y: Int) -> Bool { dark[y * width + x] }

    /// The matrix without light rows and columns around it, or nil when nothing is dark.
    public static func trimmed(dark: [Bool], width: Int, height: Int) -> BarcodeMatrix? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where dark[y * width + x] {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let w = maxX - minX + 1, h = maxY - minY + 1
        var out = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w { out[y * w + x] = dark[(y + minY) * width + x + minX] }
        }
        return BarcodeMatrix(width: w, height: h, dark: out)
    }

    /// An SVG with `margin` light modules around it, each module `module` units square.
    public func svg(margin: Int, module: Double, foreground: String, background: String?) -> String {
        let w = Double(width + 2 * margin) * module, h = Double(height + 2 * margin) * module
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        out += "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Barcode.n(w))\" height=\"\(Barcode.n(h))\" viewBox=\"0 0 \(Barcode.n(w)) \(Barcode.n(h))\" shape-rendering=\"crispEdges\">\n"
        if let background { out += "<rect width=\"100%\" height=\"100%\" fill=\"\(background)\"/>\n" }
        out += "<path fill=\"\(foreground)\" d=\""
        for y in 0..<height {
            var x = 0
            while x < width {
                guard self[x: x, y: y] else { x += 1; continue }
                var end = x
                while end < width, self[x: end, y: y] { end += 1 }
                out += "M\(Barcode.n(Double(x + margin) * module)) \(Barcode.n(Double(y + margin) * module))h\(Barcode.n(Double(end - x) * module))v\(Barcode.n(module))h-\(Barcode.n(Double(end - x) * module))z"
                x = end
            }
        }
        out += "\"/>\n</svg>\n"
        return out
    }
}
