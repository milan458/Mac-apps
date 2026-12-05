import CArchive
import Foundation
import FitCore

/// Zip & Unzip's use of libarchive (the copy in macOS, see `CArchive`): writes ZIP (optionally
/// AES-256 or ZipCrypto encrypted) and 7z, and reads ZIP, 7z, RAR/RAR5, tar and the rest,
/// unpacking only to paths inside the destination. Everything runs synchronously on the caller's
/// thread, which holds a UTF-8 locale for the duration so non-ASCII names survive.
enum ArchiveEngine {
    enum Format: String {
        case zip, sevenZip = "7z"
        var fileExtension: String { rawValue }
        var title: String { self == .zip ? "ZIP" : "7z" }
    }

    enum Encryption: String {
        case aes256, zipcrypto
    }

    struct Entry {
        let source: URL
        let name: String
    }

    static let chunk = 1 << 20

    // MARK: Writing

    /// Writes `entries` into a new archive at `destination`. `progress` gets bytes read so far.
    static func write(_ entries: [Entry], to destination: URL, format: Format, password: String?,
                      encryption: Encryption, progress: (Int64) -> Void) throws {
        let saved = fc_archive_use_utf8()
        defer { fc_archive_restore_locale(saved) }
        guard let a = archive_write_new() else { throw ToolFailure("Couldn't start the archive.") }
        defer { archive_write_free(a) }

        switch format {
        case .zip:
            try check(archive_write_set_format_zip(a), a, "Couldn't start the ZIP file.")
            _ = archive_write_set_options(a, "zip:hdrcharset=UTF-8")
        case .sevenZip:
            try check(archive_write_set_format_7zip(a), a, "Couldn't start the 7z file.")
        }
        if let password, !password.isEmpty {
            guard format == .zip else {
                throw ToolFailure("7z files can't have a password in FileCaddy.", suggestion: "Choose ZIP to add a password.")
            }
            let option = encryption == .aes256 ? "zip:encryption=aes256" : "zip:encryption=zipcrypt"
            guard archive_write_set_options(a, option) >= FC_ARCHIVE_WARN,
                  archive_write_set_passphrase(a, password) >= FC_ARCHIVE_WARN else {
                throw ToolFailure("This Mac can't encrypt ZIP files.", suggestion: "Try ZipCrypto, or zip without a password. (\(message(a)))")
            }
        }
        try check(archive_write_open_filename(a, destination.path), a, "Couldn't create the archive.")

        for item in entries {
            try Task.checkCancellation()
            let attrs = try? FileManager.default.attributesOfItem(atPath: item.source.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? ByteSize.of(item.source)
            let perm = (attrs?[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o644
            let mtime = (attrs?[.modificationDate] as? Date) ?? Date()

            guard let reader = FileHandle(forReadingAtPath: item.source.path) else { throw ToolFailure.unreadable(item.source) }
            defer { try? reader.close() }
            guard let entry = archive_entry_new() else { throw ToolFailure("Couldn't add “\(item.source.lastPathComponent)”.") }
            defer { archive_entry_free(entry) }
            archive_entry_set_pathname_utf8(entry, item.name)
            archive_entry_set_filetype(entry, UInt32(FC_AE_IFREG))
            archive_entry_set_perm(entry, mode_t(perm & 0o777) | 0o400)
            archive_entry_set_size(entry, size)
            archive_entry_set_mtime(entry, time_t(mtime.timeIntervalSince1970), 0)
            try check(archive_write_header(a, entry), a, "Couldn't add “\(item.source.lastPathComponent)”.")

            var written: Int64 = 0
            while written < size {
                try Task.checkCancellation()
                let data: Data = try autoreleasepool { try reader.read(upToCount: chunk) ?? Data() }
                if data.isEmpty { break }
                let n = min(Int64(data.count), size - written)
                let result = data.withUnsafeBytes { archive_write_data(a, $0.baseAddress, Int(n)) }
                guard result >= 0 else {
                    throw ToolFailure("Couldn't write “\(item.source.lastPathComponent)” into the archive.",
                                      suggestion: "Check your disk has free space. (\(message(a)))")
                }
                written += n
                progress(n)
            }
            guard written == size else {
                throw ToolFailure("“\(item.source.lastPathComponent)” changed while it was being zipped, so the archive wasn't saved.",
                                  suggestion: "Wait until it has finished copying or downloading, then try again.")
            }
            try check(archive_write_finish_entry(a), a, "Couldn't add “\(item.source.lastPathComponent)”.")
        }
        try check(archive_write_close(a), a, "Couldn't finish the archive.", suggestion: "Check your disk has free space.")
    }

    // MARK: Reading

    struct Unpacked {
        var files = 0
        var folders = 0
        var skippedUnsafe = 0
        var skippedLinks = 0
        var format = ""
        var encrypted = false
    }

    /// Unpacks the archive made of `volumes` (one file, or the parts of a multi-volume RAR in
    /// order) into `destination`, which must exist. `progress` gets the fraction of input read.
    static func extract(_ volumes: [URL], password: String?, into destination: URL, displayName: String,
                        progress: (Double) -> Void) throws -> Unpacked {
        do {
            return try extract(volumes, password: password, raw: false, into: destination, displayName: displayName, progress: progress)
        } catch let failure as NotAnArchive {
            // "notes.txt.gz" is one compressed file, not an archive of files.
            let ext = volumes[0].pathExtension.lowercased()
            guard ArchivePlan.compressedFileExtensions.contains(ext) else { throw failure.toolFailure }
            for item in (try? FileManager.default.contentsOfDirectory(at: destination, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: item)
            }
            return try extract(volumes, password: password, raw: true, into: destination, displayName: displayName, progress: progress)
        }
    }

    private struct NotAnArchive: Error {
        let toolFailure: ToolFailure
    }

    private static func extract(_ volumes: [URL], password: String?, raw: Bool, into destination: URL, displayName: String,
                                progress: (Double) -> Void) throws -> Unpacked {
        let saved = fc_archive_use_utf8()
        defer { fc_archive_restore_locale(saved) }
        guard let a = archive_read_new() else { throw ToolFailure("Couldn't open “\(displayName)”.") }
        defer { archive_read_free(a) }
        archive_read_support_filter_all(a)
        if raw { archive_read_support_format_raw(a) } else { archive_read_support_format_all(a) }
        if let password, !password.isEmpty { archive_read_add_passphrase(a, password) }

        let paths = volumes.map { strdup($0.path) }
        defer { paths.forEach { free($0) } }
        var list: [UnsafePointer<CChar>?] = paths.map { UnsafePointer($0) } + [nil]
        let opened = list.withUnsafeMutableBufferPointer { archive_read_open_filenames(a, $0.baseAddress, 1 << 16) }
        guard opened >= FC_ARCHIVE_WARN else { throw failure(a, opening: displayName) }

        let total = max(1, volumes.reduce(Int64(0)) { $0 + ByteSize.of($1) })
        let fm = FileManager.default
        var result = Unpacked()
        var buffer = [UInt8](repeating: 0, count: chunk)
        var dates: [(URL, Date)] = []
        var made = Set<String>()
        // Links are made after everything else, so nothing is ever written through one.
        var links: [(parts: [String], target: String)] = []

        while true {
            try Task.checkCancellation()
            var entry: OpaquePointer?
            let r = archive_read_next_header(a, &entry)
            if r == FC_ARCHIVE_EOF { break }
            guard r >= FC_ARCHIVE_WARN, let entry else {
                if result.files == 0 && result.folders == 0 { throw failure(a, opening: displayName) }
                throw failure(a, reading: displayName)
            }
            if result.format.isEmpty, let name = archive_format_name(a) { result.format = String(cString: name) }

            let rawPath = raw ? ArchivePlan.unpackedName(for: displayName)
                : (archive_entry_pathname_utf8(entry) ?? archive_entry_pathname(entry)).map { String(cString: $0) } ?? ""
            guard let parts = ArchivePlan.safeComponents(rawPath) else {
                if !rawPath.isEmpty && !rawPath.hasPrefix("__MACOSX") && !rawPath.contains("/._") && !rawPath.hasPrefix("._") {
                    result.skippedUnsafe += 1
                }
                archive_read_data_skip(a)
                continue
            }
            let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
            let type = Int32(archive_entry_filetype(entry)) & FC_AE_IFMT
            if archive_entry_is_encrypted(entry) != 0 {
                result.encrypted = true
                if password?.isEmpty ?? true {
                    throw ToolFailure("“\(displayName)” is locked with a password.", suggestion: "Type the password in Password and run it again.")
                }
            }

            if type == FC_AE_IFDIR {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                if made.insert(target.path).inserted { result.folders += 1 }
                continue
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

            if let hard = archive_entry_hardlink_utf8(entry) ?? archive_entry_hardlink(entry) {
                // A second name for a file unpacked earlier: copy that file.
                let linkPath = String(cString: hard)
                if let source = ArchivePlan.safeComponents(linkPath), !fm.fileExists(atPath: target.path) {
                    let from = source.reduce(destination) { $0.appendingPathComponent($1) }
                    if (try? fm.copyItem(at: from, to: target)) != nil { result.files += 1 } else { result.skippedLinks += 1 }
                } else {
                    result.skippedLinks += 1
                }
                archive_read_data_skip(a)
                continue
            }
            if type == FC_AE_IFLNK {
                let link = (archive_entry_symlink_utf8(entry) ?? archive_entry_symlink(entry)).map { String(cString: $0) } ?? ""
                links.append((parts, link))
                continue
            }
            guard type == FC_AE_IFREG || type == 0 else {
                archive_read_data_skip(a)
                continue
            }

            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
            guard fm.createFile(atPath: target.path, contents: nil), let writer = FileHandle(forWritingAtPath: target.path) else {
                throw ToolFailure("Couldn't unpack “\(parts.last ?? rawPath)”.", suggestion: "Check your disk has free space.")
            }
            do {
                while true {
                    try Task.checkCancellation()
                    let n = buffer.withUnsafeMutableBytes { archive_read_data(a, $0.baseAddress, chunk) }
                    if n == 0 { break }
                    guard n > 0 else { throw failure(a, reading: displayName) }
                    try writer.write(contentsOf: Data(buffer[0..<n]))
                    progress(min(0.99, Double(archive_filter_bytes(a, -1)) / Double(total)))
                }
                try writer.close()
            } catch {
                try? writer.close()
                try? fm.removeItem(at: target)
                throw error
            }
            let perm = Int(archive_entry_perm(entry)) & 0o777
            if perm != 0 { try? fm.setAttributes([.posixPermissions: perm | 0o600], ofItemAtPath: target.path) }
            if archive_entry_mtime_is_set(entry) != 0 {
                dates.append((target, Date(timeIntervalSince1970: TimeInterval(archive_entry_mtime(entry)))))
            }
            result.files += 1
        }
        for (url, date) in dates { try? fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
        for link in links {
            let target = link.parts.reduce(destination) { $0.appendingPathComponent($1) }
            if ArchivePlan.linkStaysInside(entry: link.parts, target: link.target),
               !isLinkOnPath(link.parts.dropLast(), in: destination),
               (try? fm.destinationOfSymbolicLink(atPath: target.path)) == nil, !fm.fileExists(atPath: target.path),
               (try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)) != nil,
               (try? fm.createSymbolicLink(atPath: target.path, withDestinationPath: link.target)) != nil {
                result.files += 1
            } else {
                result.skippedLinks += 1
            }
        }
        return result
    }

    /// Whether any folder on the way down `parts` is a link (one made earlier from the archive).
    private static func isLinkOnPath(_ parts: ArraySlice<String>, in destination: URL) -> Bool {
        var url = destination
        for part in parts {
            url.appendPathComponent(part)
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil { return true }
        }
        return false
    }

    // MARK: Errors

    static func message(_ a: OpaquePointer) -> String {
        archive_error_string(a).map { String(cString: $0) } ?? "error \(archive_errno(a))"
    }

    private static func check(_ result: Int32, _ a: OpaquePointer, _ text: String, suggestion: String? = nil) throws {
        guard result < FC_ARCHIVE_WARN else { return }
        throw ToolFailure(text, suggestion: [suggestion, "(\(message(a)))"].compactMap { $0 }.joined(separator: " "))
    }

    private static func failure(_ a: OpaquePointer, opening name: String) -> Error {
        let text = message(a)
        if let known = explain(text, name: name) { return known }
        if text.localizedCaseInsensitiveContains("unrecognized archive format") {
            return NotAnArchive(toolFailure: ToolFailure("“\(name)” isn't an archive FileCaddy can open, or it's damaged.",
                                                         suggestion: "ZIP, 7z, RAR, tar and gz files open; download it again if it should be one of those."))
        }
        return ToolFailure("Couldn't open “\(name)”.", suggestion: "It may be damaged or incomplete. (\(text))")
    }

    private static func failure(_ a: OpaquePointer, reading name: String) -> ToolFailure {
        let text = message(a)
        return explain(text, name: name)
            ?? ToolFailure("“\(name)” is damaged or incomplete, so it couldn't be fully unpacked.",
                           suggestion: "Download or copy it again. If it's in parts, check every part is there. (\(text))")
    }

    private static func explain(_ text: String, name: String) -> ToolFailure? {
        let lower = text.lowercased()
        if lower.contains("incorrect passphrase") || lower.contains("passphrase is incorrect") || lower.contains("bad password") {
            return ToolFailure("The password for “\(name)” isn't right.", suggestion: "Check it and run it again; passwords are case-sensitive.")
        }
        if lower.contains("passphrase required") || (lower.contains("passphrase") && lower.contains("no ")) {
            return ToolFailure("“\(name)” is locked with a password.", suggestion: "Type the password in Password and run it again.")
        }
        if lower.contains("rar") && (lower.contains("encrypt") || lower.contains("password")) {
            return ToolFailure("FileCaddy can't open password-protected RAR files.",
                               suggestion: "Open it with The Unarchiver or Keka, which use RAR's own code.")
        }
        if lower.contains("encrypt") && !lower.contains("rar") {
            return ToolFailure("“\(name)” uses a kind of encryption FileCaddy can't open.", suggestion: "Try The Unarchiver or Keka. (\(text))")
        }
        if lower.contains("multivolume") || lower.contains("multi-volume") || lower.contains("next volume") {
            return ToolFailure("“\(name)” is one part of a multi-part archive and the other parts weren't found.",
                               suggestion: "Put all the parts in one folder and add the first one.")
        }
        return nil
    }
}
