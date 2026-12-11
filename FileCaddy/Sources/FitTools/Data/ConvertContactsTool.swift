import FitCore
import Foundation

/// Convert Contacts: vCard (.vcf) files to a CSV that Google Contacts or Outlook imports, CSV
/// back to vCards, one card per file, or many cards in one file. Reading and writing is `VCard`
/// and `ContactsCSV` (FitCore): vCard 2.1, 3.0 and 4.0, folded lines and quoted-printable text.
/// Cards that are only split or merged are copied exactly as they were, photos included.
public struct ConvertContactsTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (vCards to CSV, CSV to vCards), "toCSV", "toVCard", "split" or "merge".
        public var action: String = "auto"
        /// CSV: "google" or "outlook" column layout.
        public var csvLayout: String = "google"
        /// vCards made from CSV: "3.0" (works everywhere) or "4.0".
        public var vcardVersion: String = "3.0"
        /// Leave out a contact when one with the same name and first email or phone came before.
        public var removeDuplicates: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var outlook = Options(); outlook.action = "toCSV"; outlook.csvLayout = "outlook"
            var google = Options(); google.action = "toCSV"
            var cards = Options(); cards.action = "toVCard"
            var split = Options(); split.action = "split"
            var merge = Options(); merge.action = "merge"
            return [
                ToolPreset("Automatic", detail: "vCards to CSV, CSV to vCards", Options()),
                ToolPreset("CSV for Google", detail: "Imports into Google Contacts", google),
                ToolPreset("CSV for Outlook", detail: "Imports into Outlook", outlook),
                ToolPreset("vCard", detail: "One .vcf for Contacts on Mac and iPhone", cards),
                ToolPreset("One card per file", detail: "Splits a .vcf into single cards", split),
                ToolPreset("Merge into one", detail: "All cards in one .vcf", merge),
            ]
        }
    }

    public static let extensions: Set<String> = ["vcf", "vcard", "csv"]

    public init() {}

    public var descriptor: ToolDescriptor {
        ToolDescriptor(id: "convert-contacts", name: "Convert Contacts",
                       summary: "Turn vCards into a CSV for Google or Outlook and back, or split and merge .vcf files.",
                       categories: [.files], accepts: [.other], mode: .combine,
                       keywords: ["vcard", "vcf", "contacts", "address book", "csv", "google contacts", "outlook", "split vcf",
                                  "merge vcf", "export contacts", "import contacts", "phone numbers"],
                       pickerRank: 64)
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        if let bad = job.inputs.first(where: { !Self.extensions.contains($0.pathExtension.lowercased()) }) {
            throw ToolFailure("Convert Contacts takes .vcf and .csv files, and “\(bad.lastPathComponent)” isn't one.",
                              suggestion: "Export your contacts as vCard or CSV first.")
        }
        guard let layout = ContactsCSV.Layout(rawValue: o.csvLayout.lowercased()) else {
            throw ToolFailure("“\(o.csvLayout)” isn't a CSV layout.", suggestion: "Use google or outlook.")
        }
        guard let version = VCard.Version(rawValue: o.vcardVersion) else {
            throw ToolFailure("“\(o.vcardVersion)” isn't a vCard version this tool writes.", suggestion: "Use 3.0 or 4.0.")
        }
        let allCards = job.inputs.allSatisfy { $0.pathExtension.lowercased() != "csv" }
        let allCSV = job.inputs.allSatisfy { $0.pathExtension.lowercased() == "csv" }
        var action = o.action.lowercased()
        switch action {
        case "auto": action = allCards ? "tocsv" : (allCSV ? "tovcard" : "merge")
        case "tocsv", "tovcard", "split", "merge": break
        default: throw ToolFailure("“\(o.action)” isn't something this tool does.", suggestion: "Use auto, toCSV, toVCard, split or merge.")
        }

        // Read every contact, in order.
        var contacts: [VCard.Contact] = []
        var emptyFiles: [String] = []
        for (i, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let found: [VCard.Contact]
            if url.pathExtension.lowercased() == "csv" {
                found = ContactsCSV.contacts(from: try DataTools.readTable(url).rows)
            } else {
                guard let text = CSV.decode(try DataTools.read(url))?.text else {
                    throw ToolFailure("Couldn't read “\(url.lastPathComponent)” as text.", suggestion: "Export it again from your contacts app.")
                }
                found = VCard.parse(text)
            }
            if found.isEmpty { emptyFiles.append(url.lastPathComponent) }
            contacts += found
            job.progress(0.5 * Double(i + 1) / Double(job.inputs.count))
        }
        guard !contacts.isEmpty else {
            throw ToolSkip(job.inputs.count == 1 ? "No contacts found in this file." : "No contacts found in these files.")
        }

        var notes: [String] = []
        if o.removeDuplicates {
            var seen = Set<String>()
            let before = contacts.count
            contacts = contacts.filter { seen.insert($0.identity).inserted }
            if before > contacts.count { notes.append("Left out \(DataTools.count(before - contacts.count, "repeated contact")).") }
        }

        let base: String
        if job.inputs.count == 1 {
            base = OutputNaming.sanitize(job.inputs[0].deletingPathExtension().lastPathComponent)
        } else {
            base = "Contacts"
        }
        // A card from a .vcf is kept as it was; one from CSV is written fresh.
        func card(_ c: VCard.Contact) -> String { c.original.isEmpty ? VCard.format(c, version: version) : c.original }

        var files: [ProducedFile] = []
        let detail: String
        switch action {
        case "tocsv":
            if job.inputs.count == 1 && allCSV {
                throw ToolSkip("It's already a CSV. Choose vCard to turn it into cards.")
            }
            var text = CSV.format(ContactsCSV.rows(contacts, layout: layout))
            if layout == .outlook { text = "\u{FEFF}" + text }
            let out = job.output(named: "\(base).csv")
            try DataTools.write(Data(text.utf8), to: out)
            files.append(ProducedFile(url: out))
            detail = layout == .google ? "CSV for Google Contacts" : "CSV for Outlook"
            if layout == .outlook && contacts.contains(where: { $0.emails.count > 3 }) {
                notes.append("Outlook's layout has room for 3 email addresses; any more were left out.")
            }
        case "tovcard", "merge":
            if action == "merge" && job.inputs.count == 1 && allCards {
                throw ToolSkip("There's only one file, so there's nothing to merge.")
            }
            let text = contacts.map(card).joined()
            let out = job.output(named: "\(base).vcf")
            try DataTools.write(Data(text.utf8), to: out)
            files.append(ProducedFile(url: out))
            detail = "vCard"
            if contacts.contains(where: { !$0.original.isEmpty }) && contacts.contains(where: { $0.original.isEmpty }) {
                notes.append("Cards from .vcf files were copied as they were; cards from CSV were written as vCard \(version.rawValue).")
            } else if contacts.allSatisfy({ $0.original.isEmpty }) {
                notes.append("Written as vCard \(version.rawValue).")
            }
        default: // split
            guard contacts.count > 1 else { throw ToolSkip("There's only one contact, so there's nothing to split.") }
            for (i, c) in contacts.enumerated() {
                let out = job.output(named: "card-\(i + 1).vcf")
                try DataTools.write(Data(card(c).utf8), to: out)
                files.append(ProducedFile(url: out, preferredName: VCard.fileName(for: c, fallback: "Contact \(i + 1)") + ".vcf"))
            }
            detail = "One card per file"
        }
        notes.insert("\(DataTools.count(contacts.count, "contact")).", at: 0)
        if !emptyFiles.isEmpty { notes.append("No contacts found in: \(emptyFiles.prefix(5).joined(separator: ", ")).") }
        job.progress(1)
        return ToolProduct(files: files, notes: notes, detail: detail)
    }
}
