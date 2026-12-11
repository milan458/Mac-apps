import FitCore
import Foundation

/// Shared bits of the spreadsheet and data tools.
enum DataTools {
    /// "1 row", "12,345 rows".
    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        let number = n.formatted()
        return "\(number) \(n == 1 ? one : (many ?? one + "s"))"
    }

    static func read(_ url: URL) throws -> Data {
        do { return try Data(contentsOf: url, options: .mappedIfSafe) } catch { throw ToolFailure.unreadable(url) }
    }

    static func write(_ data: Data, to url: URL) throws {
        do { try data.write(to: url) } catch {
            throw ToolFailure("Couldn't write “\(url.lastPathComponent)”.", suggestion: "Check your disk has free space.")
        }
    }

    /// "comma", "semicolon", "tab" → the character; nil for "auto".
    static func delimiter(_ name: String, allowAuto: Bool = true) throws -> Character? {
        switch name.lowercased() {
        case "auto" where allowAuto: return nil
        case "comma": return ","
        case "semicolon": return ";"
        case "tab": return "\t"
        default:
            throw ToolFailure("“\(name)” isn't a delimiter.", suggestion: allowAuto ? "Use auto, comma, semicolon or tab." : "Use comma, semicolon or tab.")
        }
    }

    /// A CSV or TSV file as rows (header first), whatever its encoding and delimiter.
    static func readTable(_ url: URL, delimiter: Character? = nil) throws -> (rows: [[String]], delimiter: Character, hadBOM: Bool) {
        let data = try read(url)
        guard let decoded = CSV.decode(data) else {
            throw ToolFailure("Couldn't read “\(url.lastPathComponent)” as text.", suggestion: "Save it as CSV (UTF-8) and try again.")
        }
        let fallback: Character = url.pathExtension.lowercased() == "tsv" ? "\t" : ","
        let d = delimiter ?? CSV.detectDelimiter(decoded.text, fallback: fallback)
        return (CSV.records(decoded.text, delimiter: d), d, decoded.hadBOM)
    }

    /// A data-format problem as a plain failure naming the file.
    static func failure(_ error: Error, file: URL, format: String) -> ToolFailure {
        if let e = error as? DataFormatError {
            return ToolFailure("“\(file.lastPathComponent)” isn't valid \(format). \(e.description)",
                               suggestion: "Fix that spot in a text editor, then try again.")
        }
        return ToolFailure.from(error)
    }
}
