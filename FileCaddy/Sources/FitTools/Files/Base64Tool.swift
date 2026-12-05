import Foundation
import FitCore

/// Base64 Encode & Decode: any file to Base64 text (.b64) or a data: address for HTML and CSS,
/// and Base64 text or data: addresses back to the file they hold. Which way is worked out from
/// each file (`Base64Coding.direction`), or set. Decoded files get their type from the data:
/// address or their first bytes. Nothing leaves the Mac.
public struct Base64Tool: FileTool {
    public struct Options: ToolOptions {
        /// "auto", "encode" or "decode".
        public var direction: String = "auto"
        /// Encoding: "b64" (plain Base64 text) or "datauri" (data:…;base64,… for HTML, CSS and JSON).
        public var encodeAs: String = "b64"
        /// Encoding: break lines every 76 characters, as email does.
        public var lineBreaks: Bool = false
        /// Encoding: - and _ instead of + and /, no = padding (for links and file names).
        public var urlSafe: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var uri = Options(); uri.direction = "encode"; uri.encodeAs = "datauri"
            var encode = Options(); encode.direction = "encode"
            var decode = Options(); decode.direction = "decode"
            var email = Options(); email.direction = "encode"; email.lineBreaks = true
            var url = Options(); url.direction = "encode"; url.urlSafe = true
            return [
                ToolPreset("Encode or decode", detail: "Works out which from each file", Options()),
                ToolPreset("Data URI for HTML or CSS", detail: "data:image/png;base64,…", uri),
                ToolPreset("Encode to Base64", encode),
                ToolPreset("Decode Base64", detail: "Back to the original file", decode),
                ToolPreset("Email lines", detail: "Wrapped every 76 characters", email),
                ToolPreset("URL-safe", detail: "- and _ instead of + and /", url),
            ]
        }
    }

    /// Files bigger than this aren't encoded (the text would be a third bigger again).
    static let maxBytes: Int64 = 512 * 1024 * 1024

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "base64",
        name: "Base64 Encode & Decode",
        summary: "Turn any file into Base64 text or a data URI, and Base64 back into the file.",
        categories: [.files],
        accepts: [.video, .audio, .image, .pdf, .other],
        keywords: ["base64", "base 64", "encode", "decode", "base64 decode", "base64 encode", "data uri", "data url",
                   "image to base64", "base64 to image", "base64 to pdf", "b64"],
        pickerRank: 90
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let direction = o.direction.lowercased()
        guard ["auto", "encode", "decode"].contains(direction) else {
            throw ToolFailure("“\(o.direction)” isn't a direction.", suggestion: "Use auto, encode or decode.")
        }
        let encodeAs = o.encodeAs.lowercased()
        guard ["b64", "datauri"].contains(encodeAs) else {
            throw ToolFailure("“\(o.encodeAs)” isn't a Base64 format.", suggestion: "Use b64 or datauri.")
        }
        guard ByteSize.of(input) <= Self.maxBytes else {
            throw ToolFailure("“\(input.lastPathComponent)” is over 512 MB, too big to turn into text.",
                              suggestion: "Zip it first with Zip & Unzip, or split it with Split & Join Files.")
        }
        let data: Data
        do { data = try Data(contentsOf: input) } catch { throw ToolFailure.unreadable(input) }
        guard !data.isEmpty else { throw ToolSkip("“\(input.lastPathComponent)” is empty.") }
        job.progress(0.2)
        let ext = input.pathExtension.lowercased()
        let typed = ext == Base64Coding.typedExtension
        let way: Base64Coding.Direction = direction == "encode" ? .encode
            : direction == "decode" ? .decode
            : Base64Coding.direction(for: data, fileExtension: ext)
        let base = input.deletingPathExtension().lastPathComponent

        switch way {
        case .decode:
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  let decoded = Base64Coding.decode(text) else {
                throw ToolFailure("“\(input.lastPathComponent)” isn't Base64 text, so it can't be decoded.",
                                  suggestion: "Check it holds only Base64 (A–Z, a–z, 0–9, + and /) or a data: address, or choose Encode.")
            }
            let type = decoded.mimeType.flatMap(Base64Coding.fileExtension(forMIME:))
                ?? Base64Coding.fileType(of: decoded.data)?.ext
                ?? (String(data: decoded.data, encoding: .utf8) != nil ? "txt" : "bin")
            var name = base
            // "photo.png.b64" decodes to "photo.png".
            if (name as NSString).pathExtension.lowercased() == type || (type == "jpg" && (name as NSString).pathExtension.lowercased() == "jpeg") {
                name = (name as NSString).deletingPathExtension
            }
            let out = job.output(named: OutputNaming.sanitize(name.isEmpty ? "decoded" : name) + "." + type)
            do { try decoded.data.write(to: out) } catch {
                throw ToolFailure("Couldn't save the decoded file.", suggestion: "Check there's free space on the disk.")
            }
            job.progress(0.95)
            let what = type == "bin" ? "data of an unknown type (saved as .bin)" : "a .\(type) file"
            return ToolProduct(file: out, notes: ["Decoded \(ByteSize.format(Int64(decoded.data.count))) of \(what)."],
                               detail: "Base64 decode")

        case .encode:
            let mime = typed ? "text/plain" : (Base64Coding.fileType(of: data)?.mime ?? Base64Coding.mimeType(forExtension: ext))
            let text: String
            let outName: String
            if encodeAs == "datauri" {
                text = Base64Coding.dataURI(data, mimeType: mime)
                outName = (typed ? base : input.lastPathComponent) + ".txt"
            } else {
                text = Base64Coding.encode(data, urlSafe: o.urlSafe, lineLength: o.lineBreaks ? 76 : 0)
                outName = (typed ? base : input.lastPathComponent) + ".b64"
            }
            let out = job.output(named: OutputNaming.sanitize(outName))
            do { try Data(text.utf8).write(to: out) } catch {
                throw ToolFailure("Couldn't save the Base64 text.", suggestion: "Check there's free space on the disk.")
            }
            job.progress(0.95)
            var notes = ["Encoded \(ByteSize.format(Int64(data.count))) as \(TextStats.number(text.count)) characters of Base64."]
            if encodeAs == "datauri" && !mime.hasPrefix("image/") && mime != "application/pdf" && mime != "text/plain" {
                notes.append("Its type is \(mime); browsers show data URIs for pictures best.")
            }
            return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: text.count <= 200_000 ? text : nil,
                               detail: encodeAs == "datauri" ? "Data URI · \(mime)" : (o.urlSafe ? "Base64 · URL-safe" : "Base64"))
        }
    }
}
