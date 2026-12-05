import Foundation
import FitCore

/// Open Winmail.dat: gets the attachments out of the winmail.dat (TNEF) files Outlook sends
/// instead of real attachments, plus the message body when there is one. Our own TNEF reader
/// (`TNEFReader` in FitCore) with compressed RTF unpacking.
public struct OpenWinmailTool: FileTool {
    public struct Options: ToolOptions {
        /// Also save the message itself (body.rtf or body.html) next to the attachments.
        public var includeBody: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var only = Options(); only.includeBody = false
            return [
                ToolPreset("Attachments and message", detail: "The files, plus the message as RTF or HTML", Options()),
                ToolPreset("Attachments only", only),
            ]
        }
    }

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "open-winmail-dat", name: "Open Winmail.dat",
                       summary: "Get the attachments out of a winmail.dat file sent from Outlook.",
                       categories: [.files], accepts: [.other],
                       keywords: ["winmail.dat", "winmail", "tnef", "outlook", "attachment", "att00001.dat", "ms-tnef", "email attachment"],
                       pickerRank: 60)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let data: Data
        do { data = try Data(contentsOf: input, options: .mappedIfSafe) } catch { throw ToolFailure.unreadable(input) }
        guard TNEFReader.isTNEF(data) else {
            throw ToolFailure("“\(input.lastPathComponent)” isn't a winmail.dat file.",
                              suggestion: "Winmail.dat files come from Outlook as an attachment named winmail.dat or ATT00001.dat.")
        }
        let reader: TNEFReader
        do {
            reader = try TNEFReader(data: data)
        } catch {
            throw ToolFailure("“\(input.lastPathComponent)” is damaged and couldn't be read.",
                              suggestion: "Ask the sender to send it again, or to switch Outlook to HTML or plain-text mail.")
        }
        job.progress(0.4)

        var files: [(name: String, data: Data)] = reader.attachments.filter { !$0.isEmbeddedMessage && !$0.data.isEmpty }.map { ($0.name, $0.data) }
        let embedded = reader.attachments.filter { $0.isEmbeddedMessage || $0.data.isEmpty }.count
        var bodyNote: String?
        if job.options.includeBody {
            if let html = reader.htmlBody, !html.isEmpty {
                files.append(("message.html", Data(html.utf8)))
                bodyNote = "The message itself is saved as message.html."
            } else if let rtf = reader.rtfBody, !rtf.isEmpty {
                if let html = CompressedRTF.encapsulatedHTML(rtf) {
                    files.append(("message.html", Data(html.utf8)))
                    bodyNote = "The message itself is saved as message.html."
                } else {
                    files.append(("message.rtf", rtf))
                    bodyNote = "The message itself is saved as message.rtf (opens in TextEdit)."
                }
            } else if let text = reader.textBody, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                files.append(("message.txt", Data(text.utf8)))
                bodyNote = "The message itself is saved as message.txt."
            }
        }
        guard !files.isEmpty else {
            if embedded > 0 {
                throw ToolFailure("This winmail.dat only holds attached Outlook items, which can't be saved as files.",
                                  suggestion: "Ask the sender to forward those items as attachments in HTML or plain-text mail.")
            }
            throw ToolSkip("There are no attachments in “\(input.lastPathComponent)”.")
        }

        // One folder named after the file, holding everything.
        let folder = job.workDirectory.appendingPathComponent("winmail", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = MailFiles.uniqueNames(files.map(\.name))
        for (i, file) in files.enumerated() {
            try Task.checkCancellation()
            let url = folder.appendingPathComponent(names[i])
            do { try file.data.write(to: url) } catch {
                throw ToolFailure("Couldn't save “\(names[i])”.", suggestion: "Check your disk has free space.")
            }
            job.progress(0.4 + 0.55 * Double(i + 1) / Double(files.count))
        }
        let saved = files.count - (bodyNote == nil ? 0 : 1)
        var notes = ["Saved \(DocumentSupport.plural(saved, "attachment"))\(saved > 0 ? ": " + names.prefix(saved).joined(separator: ", ") : "")."]
        if let bodyNote { notes.append(bodyNote) }
        if embedded > 0 {
            notes.append("\(DocumentSupport.plural(embedded, "attached Outlook item")) (a message or calendar item) couldn't be saved as a file.")
        }
        if reader.rtfDamaged { notes.append("The message text was damaged, so it couldn't be saved.") }
        let base = input.deletingPathExtension().lastPathComponent
        let title = MailFiles.name(forSubject: reader.subject, fallback: base) + " attachments"
        return ToolProduct(files: [ProducedFile(url: folder, preferredName: title)], notes: notes, detail: "TNEF")
    }
}
