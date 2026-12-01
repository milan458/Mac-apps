import Foundation

/// Batch Rename settings. Steps run in order: find/replace → template → case.
///
/// Template tokens: `{name}` original name without extension, `{n}` sequence number,
/// `{n:3}` zero-padded to 3 digits, `{date}` (yyyy-MM-dd) or `{date:yyyyMMdd-HHmm}`,
/// `{folder}` parent folder name. The extension is kept automatically.
public struct RenameOptions: ToolOptions {
    public enum CaseStyle: String, Codable, Sendable, CaseIterable {
        case unchanged, lower, upper, title, kebab, snake
    }

    public var find: String = ""
    public var replace: String = ""
    public var matchCase: Bool = false
    public var useRegex: Bool = false
    public var template: String = "{name}"
    public var startNumber: Int = 1
    public var numberStep: Int = 1
    public var caseStyle: CaseStyle = .unchanged
    public var lowercaseExtension: Bool = false
    /// Sort before numbering: "name", "date" or "given" (order the files were dropped).
    public var sortBy: String = "name"

    public init() {}

    public static var presets: [ToolPreset<RenameOptions>] {
        var dated = RenameOptions(); dated.template = "{date}-{name}"; dated.sortBy = "date"
        var numbered = RenameOptions(); numbered.template = "{name}-{n:3}"
        var web = RenameOptions(); web.caseStyle = .kebab; web.lowercaseExtension = true
        return [
            ToolPreset("Date first", detail: "2026-11-30-IMG_1234.jpg", dated),
            ToolPreset("Numbered", detail: "photo-001.jpg", numbered),
            ToolPreset("Web friendly", detail: "my-holiday-photo.jpg", web),
        ]
    }
}

public struct RenamePlan: Sendable {
    public struct Entry: Sendable, Equatable {
        public let source: URL
        public let newName: String
        /// Why this rename can't happen, if it can't.
        public let problem: String?
        public var destination: URL { source.deletingLastPathComponent().appendingPathComponent(newName, isDirectory: false) }
        public var isChange: Bool { newName != source.lastPathComponent }
    }

    public let entries: [Entry]
    public var problems: [Entry] { entries.filter { $0.problem != nil } }
    public var changes: [Entry] { entries.filter { $0.isChange && $0.problem == nil } }
    public var canApply: Bool { problems.isEmpty && !changes.isEmpty }
}

/// What was renamed, so it can be undone.
public struct RenameRecord: Sendable, Codable, Equatable {
    public let moves: [Move]
    public struct Move: Sendable, Codable, Equatable {
        public let from: URL
        public let to: URL
    }
}

public enum BatchRename {
    /// Builds the live preview. `dateFor` supplies a capture date (EXIF on macOS); otherwise
    /// the file's creation then modification date is used.
    public static func plan(_ urls: [URL], options: RenameOptions, dateFor: (URL) -> Date? = { _ in nil },
                            fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> RenamePlan {
        let dates = Dictionary(urls.map { ($0, dateFor($0) ?? fileDate($0)) }, uniquingKeysWith: { a, _ in a })
        let ordered: [URL]
        switch options.sortBy {
        case "date": ordered = urls.sorted { (dates[$0] ?? .distantPast, $0.lastPathComponent) < (dates[$1] ?? .distantPast, $1.lastPathComponent) }
        case "given": ordered = urls
        default: ordered = urls.sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: [.numeric, .caseInsensitive]) == .orderedAscending }
        }

        var names: [String] = []
        var regexError: String?
        for (i, url) in ordered.enumerated() {
            var base = url.deletingPathExtension().lastPathComponent
            var ext = url.pathExtension
            if !options.find.isEmpty {
                do { base = try replacing(in: base, options: options) } catch { regexError = "The pattern “\(options.find)” isn't valid." }
            }
            base = expand(options.template, name: base, number: options.startNumber + i * options.numberStep,
                          date: dates[url] ?? Date(), folder: url.deletingLastPathComponent().lastPathComponent)
            base = applyCase(options.caseStyle, to: base)
            if options.lowercaseExtension { ext = ext.lowercased() }
            names.append(ext.isEmpty ? base : "\(base).\(ext)")
        }

        // Problems: invalid names, duplicates inside the batch, clashes with other files.
        let sources = Set(ordered.map { $0.standardizedFileURL.path.lowercased() })
        var counts: [String: Int] = [:]
        for (url, name) in zip(ordered, names) {
            counts[url.deletingLastPathComponent().appendingPathComponent(name).path.lowercased(), default: 0] += 1
        }
        let entries = zip(ordered, names).map { url, name -> RenamePlan.Entry in
            let dest = url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: false)
            var problem: String?
            if let regexError { problem = regexError }
            else if name.isEmpty || name.hasPrefix(".") { problem = "The new name is empty." }
            else if name.contains("/") || name.contains(":") { problem = "Names can't contain “/” or “:”." }
            else if name.utf8.count > 255 { problem = "The new name is too long." }
            else if (counts[dest.path.lowercased()] ?? 0) > 1 { problem = "Two files would get the name “\(name)”." }
            else if name != url.lastPathComponent && fileExists(dest) && !sources.contains(dest.standardizedFileURL.path.lowercased())
                        && name.lowercased() != url.lastPathComponent.lowercased() {
                problem = "“\(name)” already exists in that folder."
            }
            return RenamePlan.Entry(source: url, newName: name, problem: problem)
        }
        return RenamePlan(entries: entries)
    }

    /// Renames in two phases (via temporary names) so swaps like a→b, b→a work.
    public static func apply(_ plan: RenamePlan) throws -> RenameRecord {
        guard plan.problems.isEmpty else {
            throw ToolFailure("Some names have problems, so nothing was renamed.", suggestion: plan.problems.first?.problem)
        }
        let fm = FileManager.default
        let changes = plan.changes
        var staged: [(temp: URL, entry: RenamePlan.Entry)] = []
        var done: [RenameRecord.Move] = []
        do {
            for entry in changes {
                let temp = entry.source.deletingLastPathComponent().appendingPathComponent(".filecaddy-rename-\(UUID().uuidString)")
                try fm.moveItem(at: entry.source, to: temp)
                staged.append((temp, entry))
            }
            for (temp, entry) in staged {
                try fm.moveItem(at: temp, to: entry.destination)
                done.append(.init(from: entry.source, to: entry.destination))
            }
        } catch {
            // Roll back everything we touched.
            for move in done.reversed() { try? fm.moveItem(at: move.to, to: move.from) }
            let finished = Set(done.map(\.from))
            for (temp, entry) in staged where !finished.contains(entry.source) { try? fm.moveItem(at: temp, to: entry.source) }
            throw ToolFailure("Renaming stopped and was rolled back: \(error.localizedDescription)")
        }
        return RenameRecord(moves: done)
    }

    /// Undoes a previous `apply`.
    public static func undo(_ record: RenameRecord) throws {
        let reversed = RenamePlan(entries: record.moves.map {
            RenamePlan.Entry(source: $0.to, newName: $0.from.lastPathComponent, problem: nil)
        })
        _ = try apply(reversed)
    }

    // MARK: Steps

    static func replacing(in base: String, options: RenameOptions) throws -> String {
        if options.useRegex {
            let regex = try NSRegularExpression(pattern: options.find, options: options.matchCase ? [] : [.caseInsensitive])
            let range = NSRange(base.startIndex..., in: base)
            return regex.stringByReplacingMatches(in: base, range: range, withTemplate: options.replace)
        }
        return base.replacingOccurrences(of: options.find, with: options.replace,
                                         options: options.matchCase ? [] : [.caseInsensitive])
    }

    static func expand(_ template: String, name: String, number: Int, date: Date, folder: String) -> String {
        var out = ""
        var i = template.startIndex
        while i < template.endIndex {
            let ch = template[i]
            if ch == "{", let close = template[i...].firstIndex(of: "}") {
                let token = String(template[template.index(after: i)..<close])
                let parts = token.split(separator: ":", maxSplits: 1).map(String.init)
                let key = parts.first?.lowercased() ?? ""
                let arg = parts.count > 1 ? parts[1] : nil
                switch key {
                case "name": out += name
                case "folder": out += folder
                case "n":
                    let width = arg.flatMap(Int.init) ?? 0
                    let digits = String(abs(number))
                    out += (number < 0 ? "-" : "") + String(repeating: "0", count: max(0, width - digits.count)) + digits
                case "date":
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US_POSIX")
                    f.dateFormat = arg ?? "yyyy-MM-dd"
                    out += f.string(from: date)
                default:
                    out += "{\(token)}"
                }
                i = template.index(after: close)
            } else {
                out.append(ch)
                i = template.index(after: i)
            }
        }
        return out
    }

    static func applyCase(_ style: RenameOptions.CaseStyle, to s: String) -> String {
        switch style {
        case .unchanged: return s
        case .lower: return s.lowercased()
        case .upper: return s.uppercased()
        case .title: return words(s).map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined(separator: " ")
        case .kebab: return words(s).map { $0.lowercased() }.joined(separator: "-")
        case .snake: return words(s).map { $0.lowercased() }.joined(separator: "_")
        }
    }

    static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == " " || $0 == "_" || $0 == "-" || $0 == "." }).map(String.init)
    }

    static func fileDate(_ url: URL) -> Date {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date) ?? Date()
    }
}
