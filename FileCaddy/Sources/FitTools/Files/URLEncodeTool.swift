import FitCore
import Foundation

/// URL Encode & Decode: makes a link with %20s in it readable, or makes text safe to put in a
/// link; HTML entities both ways; a long link's query parameters as a readable list. Works on text
/// typed in the app, text files (each line on its own) and .webloc/.url links. The logic is
/// `URLCoding` in FitCore.
public struct URLEncodeTool: FileTool {
    public struct Options: ToolOptions {
        public var action: URLCoding.Action = .decode
        /// Each line on its own (a list of links or values), keeping the line breaks.
        public var eachLine: Bool = true
        /// Forms and query strings: a space is "+" (and "+" decodes to a space).
        public var spaceAsPlus: Bool = false
        /// HTML: accented letters and symbols as &#x…; too, for ASCII-only pages.
        public var encodeNonASCII: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func make(_ a: URLCoding.Action) -> Options { var o = Options(); o.action = a; return o }
            return [
                ToolPreset("Decode a link", detail: "%20 and other codes back to text", Options()),
                ToolPreset("Encode a value", detail: "Safe to put after ?name= in a link", make(.encodeComponent)),
                ToolPreset("Encode a whole link", detail: "Spaces and accents encoded, the link's shape kept", make(.encodeURL)),
                ToolPreset("List the parameters", detail: "A long link's query, one per line", make(.queryList)),
                ToolPreset("HTML entities to text", detail: "&amp; and &eacute; back to & and é", make(.decodeHTML)),
                ToolPreset("Text to HTML entities", detail: "& < > \" ' made safe for a web page", make(.encodeHTML)),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "url-encode",
        name: "URL Encode & Decode",
        summary: "Decode links full of %20s, encode text to put in a link, convert HTML entities, and list a link's query parameters.",
        categories: [.files],
        accepts: [.other],
        keywords: ["url decode", "url encode", "percent encoding", "percent decode", "urlencode", "urldecode", "%20", "uri",
                   "escape", "unescape", "query string", "parameters", "html entities", "html encode", "html decode", "link"],
        pickerRank: 78
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let text = try TextInput.read(input, toolName: descriptor.name)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolSkip("“\(input.lastPathComponent)” is empty, so there's nothing to \(o.action == .queryList ? "list" : "convert").")
        }
        job.progress(0.2)
        let result = URLCoding.run(o.action, on: text, eachLine: o.eachLine, spaceAsPlus: o.spaceAsPlus, encodeNonASCII: o.encodeNonASCII)
        job.progress(0.8)

        let what = TextInput.describe(input)
        switch o.action {
        case .decode:
            guard result.text != text else {
                throw ToolSkip("Nothing to decode: \(what) has no %-codes\(o.spaceAsPlus ? " or + signs" : "").")
            }
        case .decodeHTML:
            guard result.text != text else { throw ToolSkip("Nothing to decode: \(what) has no HTML entities like &amp;.") }
        case .encodeComponent, .encodeURL, .encodeHTML:
            guard result.text != text else {
                throw ToolSkip("Nothing needed encoding: \(what) is already safe\(o.action == .encodeHTML ? " in a web page" : " in a link").")
            }
        case .queryList:
            break
        }

        var notes: [String] = []
        switch o.action {
        case .decode:
            notes.append("Decoded.")
            if result.invalidCodes > 0 {
                notes.append("\(result.invalidCodes) % sign\(result.invalidCodes == 1 ? " wasn't" : "s weren't") followed by a valid code, so \(result.invalidCodes == 1 ? "it was" : "they were") left as \(result.invalidCodes == 1 ? "it is" : "they are").")
            }
            if result.readAsLatin1 { notes.append("The codes weren't UTF-8 text, so they were read as Western (Latin-1) characters.") }
            if result.stillEncoded { notes.append("It still has %-codes in it, so it was probably encoded twice. Run it through again to decode the next layer.") }
        case .decodeHTML:
            notes.append("Entities turned back into characters.")
            if !result.unknownEntities.isEmpty {
                let shown = result.unknownEntities.prefix(5).joined(separator: ", ")
                notes.append("Left as they are, as they aren't known HTML entities: \(shown).")
            }
        case .encodeComponent:
            notes.append(o.spaceAsPlus ? "Encoded for a form or query string (spaces as +)." : "Encoded: safe to put in a link as one value.")
        case .encodeURL:
            notes.append("Encoded: the link's : / ? & = # are kept, and codes already there aren't encoded twice.")
        case .encodeHTML:
            notes.append("Encoded for HTML.")
        case .queryList:
            notes.append(result.parameters == 0 ? "No query parameters found." : "\(result.parameters) parameter\(result.parameters == 1 ? "" : "s").")
        }

        let suffix: String
        switch o.action {
        case .decode: suffix = "-decoded"
        case .encodeComponent, .encodeURL: suffix = "-encoded"
        case .encodeHTML: suffix = "-html"
        case .decodeHTML: suffix = "-text"
        case .queryList: suffix = "-parameters"
        }
        let output = job.output(for: input, suffix: suffix, ext: "txt")
        try TextInput.write(result.text.hasSuffix("\n") ? result.text : result.text + "\n", to: output)
        job.progress(1)
        return ToolProduct(files: [ProducedFile(url: output)], notes: notes, text: result.text, detail: Self.detail(o))
    }

    static func detail(_ o: Options) -> String {
        switch o.action {
        case .decode: return "Percent-decoded" + (o.spaceAsPlus ? ", + as space" : "")
        case .encodeComponent: return "Percent-encoded value" + (o.spaceAsPlus ? ", spaces as +" : "")
        case .encodeURL: return "Percent-encoded link"
        case .encodeHTML: return "HTML entities" + (o.encodeNonASCII ? ", ASCII only" : "")
        case .decodeHTML: return "HTML entities decoded"
        case .queryList: return "Query parameters"
        }
    }
}
