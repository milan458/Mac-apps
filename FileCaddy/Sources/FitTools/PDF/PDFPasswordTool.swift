import Foundation
import FitCore
import PDFKit

/// Add / Remove Password. Adding sets an open password; removing needs the current password.
public struct PDFPasswordTool: FileTool {
    public struct Options: ToolOptions {
        /// "add" or "remove".
        public var action: String = "add"
        /// The open password to set, or the current password when removing.
        public var password: String = ""
        /// Owner (permissions) password when adding. Empty = same as `password`.
        public var ownerPassword: String = ""

        public init() {}
    }

    public let descriptor = ToolDescriptor(
        id: "pdf-password",
        name: "Add / Remove Password",
        summary: "Lock a PDF with a password, or unlock one you have the password for.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["password", "protect", "encrypt", "unlock", "decrypt", "lock"],
        pickerRank: 45
    )

    public init() {}

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        switch job.options.action.lowercased() {
        case "remove", "unlock", "decrypt":
            return try remove(job)
        default:
            return try add(job)
        }
    }

    private func add(_ job: ToolJob<Options>) throws -> ToolProduct {
        let opts = job.options
        guard !opts.password.isEmpty else {
            throw ToolFailure("Enter a password to protect the PDF with.")
        }
        guard let doc = PDFDocument(url: job.input) else {
            throw ToolFailure("Couldn't open “\(job.input.lastPathComponent)” as a PDF.", suggestion: "Check it opens in Preview; it may be damaged.")
        }
        if doc.isEncrypted {
            throw ToolSkip("“\(job.input.lastPathComponent)” already has a password. Remove it first to set a new one.")
        }
        let count = doc.pageCount
        let out = job.output(for: job.input, suffix: "-protected", ext: "pdf")
        let owner = opts.ownerPassword.isEmpty ? opts.password : opts.ownerPassword
        try PDFSupport.write(doc, to: out, options: [.userPasswordOption: opts.password, .ownerPasswordOption: owner],
                             expectedPages: count)
        guard let check = PDFDocument(url: out), check.isEncrypted, check.isLocked else {
            throw ToolFailure("The password didn't stick, so the file wasn't saved.", suggestion: "Try again; if it keeps failing, the PDF may be damaged.")
        }
        guard check.unlock(withPassword: opts.password) else {
            throw ToolFailure("The protected copy didn't open with your password, so it wasn't saved.")
        }
        job.progress(1)
        return ToolProduct(file: out, notes: ["Protected with a password. Keep it safe: it can't be recovered."])
    }

    private func remove(_ job: ToolJob<Options>) throws -> ToolProduct {
        let opts = job.options
        guard let doc = PDFDocument(url: job.input) else {
            throw ToolFailure("Couldn't open “\(job.input.lastPathComponent)” as a PDF.", suggestion: "Check it opens in Preview; it may be damaged.")
        }
        guard doc.isEncrypted else {
            throw ToolSkip("“\(job.input.lastPathComponent)” has no password.")
        }
        if doc.isLocked {
            guard !opts.password.isEmpty else {
                throw ToolFailure("Enter the PDF's current password to remove it.")
            }
            guard doc.unlock(withPassword: opts.password) else {
                throw ToolFailure("That password didn't unlock “\(job.input.lastPathComponent)”.")
            }
        }
        let count = doc.pageCount
        let out = job.output(for: job.input, suffix: "-unlocked", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)

        if PDFDocument(url: out)?.isEncrypted ?? true {
            // Rebuild into a fresh document, which carries no encryption.
            try? FileManager.default.removeItem(at: out)
            let fresh = PDFDocument()
            for i in 0..<count {
                guard let page = doc.page(at: i) else { continue }
                fresh.insert(PDFSupport.copy(page), at: fresh.pageCount)
            }
            try PDFSupport.write(fresh, to: out, expectedPages: count)
            guard let check = PDFDocument(url: out), !check.isEncrypted else {
                throw ToolFailure("Couldn't remove the password from this PDF.", suggestion: "Its permissions may not allow it.")
            }
        }
        job.progress(1)
        return ToolProduct(file: out, notes: ["Password removed."])
    }
}
