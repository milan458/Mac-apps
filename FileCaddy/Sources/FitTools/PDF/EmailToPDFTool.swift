import Foundation
import FitCore
import PDFKit

/// Email to PDF: saves .eml, .emlx and Outlook .msg messages as PDFs with the sender, recipients,
/// date and subject at the top and the attachments listed, for records or a case file. Our own
/// MIME and Outlook readers (FitCore); WebKit lays the page out with scripts off. Pictures stored
/// online are never loaded (that would tell the sender the message was opened).
public struct EmailToPDFTool: FileTool {
    public struct Options: ToolOptions {
        /// "a4" or "letter".
        public var pageSize: String = "a4"
        public var pageNumbers: Bool = true
        /// Also save the attachments, in a folder next to the PDF.
        public var saveAttachments: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var letter = Options(); letter.pageSize = "letter"
            var attachments = Options(); attachments.saveAttachments = true
            return [
                ToolPreset("A4 PDF", Options()),
                ToolPreset("Letter PDF", letter),
                ToolPreset("Save attachments too", detail: "In a folder next to each PDF", attachments),
            ]
        }
    }

    public static let extensions: Set<String> = ["eml", "emlx", "msg", "mht", "mhtml"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "email-to-pdf", name: "Email to PDF",
                       summary: "Save emails (.eml and Outlook .msg) as PDFs, with the attachments listed or saved beside them.",
                       categories: [.pdf], accepts: [.other],
                       keywords: ["eml to pdf", "msg to pdf", "email", "outlook", "mail", "message", "eml", "msg", "emlx", "print email",
                                  "case file", "records"],
                       pickerRank: 55, maxParallel: 2)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) else {
            throw ToolSkip("Email to PDF takes .eml and .msg files, not “\(input.lastPathComponent)”.")
        }
        let pageSize = try DocumentSupport.pageSize(o.pageSize)
        let data: Data
        do { data = try Data(contentsOf: input, options: .mappedIfSafe) } catch { throw ToolFailure.unreadable(input) }

        let message: EmailMessage
        var notes: [String] = []
        if CompoundFile.isCompoundFile(data) {
            do {
                let result = try OutlookMessage.read(data)
                message = result.message
                if result.embeddedItems > 0 {
                    notes.append("\(DocumentSupport.plural(result.embeddedItems, "attached Outlook item")) (messages or calendar items) can't be shown or saved.")
                }
            } catch OutlookMessage.Failure.notMessage {
                throw ToolFailure("“\(input.lastPathComponent)” isn't an Outlook message.",
                                  suggestion: "It may be another Office file. Drag the email out of Outlook again to save it as .msg.")
            } catch {
                throw ToolFailure("“\(input.lastPathComponent)” is damaged and couldn't be read.",
                                  suggestion: "Save the email from Outlook again, or save it as .eml instead.")
            }
        } else {
            var bytes = data
            if ext == "emlx" { bytes = Self.emlxMessage(data) }
            guard MIMEMessage.isLikelyMessage(bytes) else {
                throw ToolFailure("“\(input.lastPathComponent)” doesn't look like an email.",
                                  suggestion: "Save the message from your mail app (in Mail: File › Save As, format Raw Message Source).")
            }
            message = MIMEMessage.parse(bytes)
        }
        job.progress(0.2)

        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .short
        let page = EmailPage.html(for: message) { formatter.string(from: $0) }
        let title = message.subject.isEmpty ? input.deletingPathExtension().lastPathComponent : message.subject
        let out = job.output(for: input, suffix: "", ext: "pdf")
        job.status("Laying out the message…")
        let result = try await MarkdownToPDFTool.renderPDF(html: page.html, title: title, baseURL: nil, pageSize: pageSize,
                                                           pageNumbers: o.pageNumbers, offline: true, to: out)
        job.progress(0.85)

        var files = [ProducedFile(url: out)]
        notes.insert("\(DocumentSupport.plural(result.pages, "page")).", at: 0)
        if result.truncated { notes.append("The message is very long, so only its first part fitted.") }
        if page.remoteImages > 0 {
            notes.append("\(DocumentSupport.plural(page.remoteImages, "picture")) stored online \(page.remoteImages == 1 ? "wasn't" : "weren't") loaded, so the sender can't tell the message was opened.")
        }
        let attachments = message.attachments
        if !attachments.isEmpty {
            if o.saveAttachments {
                let folder = job.workDirectory.appendingPathComponent("attachments", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for a in attachments {
                    do { try a.data.write(to: folder.appendingPathComponent(a.name)) } catch {
                        throw ToolFailure("Couldn't save the attachment “\(a.name)”.", suggestion: "Check your disk has free space.")
                    }
                }
                let base = input.deletingPathExtension().lastPathComponent
                files.append(ProducedFile(url: folder, preferredName: "\(base) attachments"))
                notes.append("Saved \(DocumentSupport.plural(attachments.count, "attachment")) in a folder next to the PDF.")
            } else {
                notes.append("Lists \(DocumentSupport.plural(attachments.count, "attachment")). Choose “Save attachments too” to save the files as well.")
            }
        }
        job.progress(1)
        return ToolProduct(files: files, notes: notes, detail: CompoundFile.isCompoundFile(data) ? "Outlook message · WebKit" : "Email · WebKit")
    }

    /// Apple Mail's .emlx: a byte count on the first line, the message, then a property list.
    static func emlxMessage(_ data: Data) -> Data {
        guard let newline = data.firstIndex(of: 10),
              let count = Int(String(decoding: data[data.startIndex..<newline], as: UTF8.self).trimmingCharacters(in: .whitespaces)),
              count > 0 else { return data }
        let start = data.index(after: newline)
        let end = min(data.endIndex, start + count)
        return data.subdata(in: start..<end)
    }
}
