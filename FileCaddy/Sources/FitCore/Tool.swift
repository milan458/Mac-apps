import Foundation

// MARK: - Describing a tool

public enum ToolCategory: String, Sendable, Codable, CaseIterable {
    case video, audio, images, pdf, files

    public var title: String {
        switch self {
        case .video: return "Video"
        case .audio: return "Audio"
        case .images: return "Images"
        case .pdf: return "PDF"
        case .files: return "Files"
        }
    }
}

public enum ToolMode: String, Sendable, Codable {
    /// Each input file is processed on its own (in parallel) and gets its own output(s).
    case eachFile
    /// All inputs go into one run that produces one result (Merge PDFs, Images to PDF).
    case combine
}

/// Static facts about a tool: what it's called, what it accepts, and which output guarantees apply.
public struct ToolDescriptor: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let summary: String
    public let categories: [ToolCategory]
    public let accepts: Set<FileKind>
    public let mode: ToolMode
    /// Compress tools: if the result isn't smaller than the input, keep the original and say so.
    public let outputMustBeSmaller: Bool

    /// Tools whose job is making files smaller. Only these report "saved 12 MB": Extract Audio or
    /// Media Info also make a smaller file, but that's not space given back.
    public static let sizeToolIDs: Set<String> = [
        "compress-video", "compress-images", "compress-pdf", "compress-audio", "screen-recording-to-mp4", "resize-images",
    ]
    public var reportsSavings: Bool { outputMustBeSmaller || Self.sizeToolIDs.contains(id) }
    /// Extra words the search box should match ("heic", "shrink", "jpg").
    public let keywords: [String]
    /// Lower sorts first in the smart picker when several tools fit the dropped files.
    public let pickerRank: Int
    /// Upper bound on parallel items (video encoders saturate quickly). nil = one per core.
    public let maxParallel: Int?
    /// Changes the original files in place (their names, dates or folders) instead of saving new
    /// files. Such tools check every change before making any, never overwrite, offer a preview,
    /// and list each change in their result text. The app and AI apps say so before running.
    public let changesOriginals: Bool
    /// Takes web addresses as well as files: the app shows an address field, and the CLI and AI
    /// apps accept https:// addresses in place of paths (each becomes a link file, see `WebLinks`).
    public let acceptsLinks: Bool
    /// Results come from the internet rather than from the input file, so "next to the original"
    /// means the Downloads folder (Download Video).
    public let savesToDownloads: Bool

    public init(
        id: String,
        name: String,
        summary: String,
        categories: [ToolCategory],
        accepts: Set<FileKind>,
        mode: ToolMode = .eachFile,
        outputMustBeSmaller: Bool = false,
        keywords: [String] = [],
        pickerRank: Int = 50,
        maxParallel: Int? = nil,
        changesOriginals: Bool = false,
        acceptsLinks: Bool = false,
        savesToDownloads: Bool = false
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.categories = categories
        self.accepts = accepts
        self.mode = mode
        self.outputMustBeSmaller = outputMustBeSmaller
        self.keywords = keywords
        self.pickerRank = pickerRank
        self.maxParallel = maxParallel
        self.changesOriginals = changesOriginals
        self.acceptsLinks = acceptsLinks
        self.savesToDownloads = savesToDownloads
    }

    public func accepts(_ url: URL) -> Bool { accepts.contains(FileKind.of(url)) }
}

// MARK: - Options and presets

/// Every tool's settings are a Codable value with good defaults (`init()`), so they can be
/// remembered per tool, sent from the CLI as JSON, and exposed to Shortcuts later.
public protocol ToolOptions: Codable, Sendable, Equatable {
    init()
    /// Named starting points, by destination rather than codec ("Discord 20 MB", "Web 1600").
    static var presets: [ToolPreset<Self>] { get }
}

extension ToolOptions {
    public static var presets: [ToolPreset<Self>] { [] }
}

public struct ToolPreset<Options: ToolOptions>: Sendable {
    public let name: String
    public let detail: String
    public let options: Options

    public init(_ name: String, detail: String = "", _ options: Options) {
        self.name = name
        self.detail = detail
        self.options = options
    }
}

// MARK: - Running a tool

public typealias ProgressSink = @Sendable (Double) -> Void
/// A short line about what a tool is doing right now ("Getting the downloader…"), shown under the
/// progress bar. Most tools never need it.
public typealias StatusSink = @Sendable (String) -> Void

/// One unit of work handed to a tool: its inputs, its options, and a private scratch folder.
/// Tools write results into `workDirectory`; the job runner then applies the output policy
/// (never overwrite, collision-safe names, never larger) and moves them into place.
public struct ToolJob<Options: Sendable>: Sendable {
    public let inputs: [URL]
    public let options: Options
    public let workDirectory: URL
    public let progress: ProgressSink
    public let status: StatusSink

    public init(inputs: [URL], options: Options, workDirectory: URL, progress: @escaping ProgressSink = { _ in },
                status: @escaping StatusSink = { _ in }) {
        self.inputs = inputs
        self.options = options
        self.workDirectory = workDirectory
        self.progress = progress
        self.status = status
    }

    /// The single input of an `.eachFile` tool.
    public var input: URL { inputs[0] }

    /// A file in the scratch folder with exactly this name.
    public func output(named fileName: String) -> URL {
        workDirectory.appendingPathComponent(fileName, isDirectory: false)
    }

    /// "<input name><suffix>.<ext>" in the scratch folder, e.g. "clip-compressed.mp4".
    public func output(for input: URL, suffix: String, ext: String? = nil) -> URL {
        output(named: OutputNaming.fileName(for: input, suffix: suffix, ext: ext))
    }

    /// A unique scratch file for intermediate attempts (fit-under passes, temp renders).
    public func scratchFile(ext: String) -> URL {
        workDirectory.appendingPathComponent("tmp-\(UUID().uuidString).\(ext)", isDirectory: false)
    }
}

public struct ProducedFile: Sendable, Hashable {
    /// Where the tool wrote it (inside the job's scratch folder).
    public var url: URL
    /// The name it should get at its destination.
    public var preferredName: String

    public init(url: URL, preferredName: String? = nil) {
        self.url = url
        self.preferredName = preferredName ?? url.lastPathComponent
    }
}

public struct ToolProduct: Sendable {
    public var files: [ProducedFile]
    /// Plain-language notes shown on the result row ("Missed 10 MB target: best was 11.2 MB").
    public var notes: [String]
    /// Text result for copy-to-clipboard tools (OCR, transcription).
    public var text: String?
    /// How it was done ("HEVC · Hardware (VideoToolbox)").
    public var detail: String?

    public init(files: [ProducedFile] = [], notes: [String] = [], text: String? = nil, detail: String? = nil) {
        self.files = files
        self.notes = notes
        self.text = text
        self.detail = detail
    }

    public init(file url: URL, notes: [String] = [], detail: String? = nil) {
        self.init(files: [ProducedFile(url: url)], notes: notes, detail: detail)
    }
}

/// The contract every tool implements. Adding a tool is one file with one of these.
public protocol FileTool: Sendable {
    associatedtype Options: ToolOptions
    var descriptor: ToolDescriptor { get }
    func run(_ job: ToolJob<Options>) async throws -> ToolProduct
}

// MARK: - Failures

/// A failure explained in plain language, with a next step when there is one.
/// "No silent failures": every file ends as Done, Skipped (with a reason) or Failed (with this).
public struct ToolFailure: Error, Sendable, Equatable, LocalizedError, CustomStringConvertible {
    public let message: String
    public let suggestion: String?

    public init(_ message: String, suggestion: String? = nil) {
        self.message = message
        self.suggestion = suggestion
    }

    public var errorDescription: String? { message }
    public var recoverySuggestion: String? { suggestion }
    public var description: String {
        suggestion.map { "\(message) \($0)" } ?? message
    }

    public static func unreadable(_ url: URL) -> ToolFailure {
        ToolFailure("Couldn't read “\(url.lastPathComponent)”.",
                    suggestion: "Check the file still exists and opens in Preview or QuickTime.")
    }

    public static func unsupported(_ url: URL, by toolName: String) -> ToolFailure {
        ToolFailure("\(toolName) can't open “\(url.lastPathComponent)”.",
                    suggestion: "Try converting it to a common format first.")
    }

    public static func notAvailableYet(_ feature: String) -> ToolFailure {
        ToolFailure("\(feature) isn't available in this build yet.",
                    suggestion: "Pick another format for now.")
    }

    /// Wraps any error so the user never sees a raw domain/code.
    public static func from(_ error: Error) -> ToolFailure {
        if let f = error as? ToolFailure { return f }
        let ns = error as NSError
        let text = ns.localizedDescription
        if text.isEmpty || text.contains("error -") || text.contains("NSOSStatusErrorDomain") {
            return ToolFailure("Something went wrong while processing this file.",
                               suggestion: "Try again; if it keeps failing, the file may be damaged. (\(ns.domain) \(ns.code))")
        }
        return ToolFailure(text)
    }
}

/// Thrown by a tool to mark a file Skipped rather than Failed ("Already has text", "Already JPG").
public struct ToolSkip: Error, Sendable, Equatable {
    public let reason: String
    public init(_ reason: String) { self.reason = reason }
}

// MARK: - Type erasure

/// A tool with its options type erased to JSON, so the registry, CLI, and job runner can
/// treat all tools alike.
public struct AnyTool: Sendable, Identifiable {
    public let descriptor: ToolDescriptor
    public let presets: [PresetInfo]
    public var presetNames: [String] { presets.map(\.name) }
    private let _defaultOptions: @Sendable () throws -> Data
    private let _preset: @Sendable (String) throws -> Data?
    private let _run: @Sendable ([URL], Data?, URL, @escaping ProgressSink, @escaping StatusSink) async throws -> ToolProduct
    private let _validate: @Sendable (Data) throws -> Void

    public var id: String { descriptor.id }

    public init<T: FileTool>(_ tool: T) {
        descriptor = tool.descriptor
        presets = T.Options.presets.map { PresetInfo(name: $0.name, detail: $0.detail) }
        _defaultOptions = { try OptionsCoding.encode(T.Options()) }
        _preset = { name in
            guard let p = T.Options.presets.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
            return try OptionsCoding.encode(p.options)
        }
        let toolName = tool.descriptor.name
        _validate = { data in
            do {
                _ = try JSONDecoder().decode(T.Options.self, from: data)
            } catch {
                throw ToolFailure("These settings aren't valid for \(toolName).", suggestion: OptionsCoding.explain(error))
            }
        }
        _run = { inputs, data, work, progress, status in
            let options: T.Options
            if let data {
                do {
                    options = try JSONDecoder().decode(T.Options.self, from: data)
                } catch {
                    throw ToolFailure("These settings aren't valid for \(toolName).",
                                      suggestion: OptionsCoding.explain(error))
                }
            } else {
                options = T.Options()
            }
            return try await tool.run(ToolJob(inputs: inputs, options: options, workDirectory: work, progress: progress, status: status))
        }
    }

    public func defaultOptionsJSON() throws -> Data { try _defaultOptions() }
    /// Throws a plain-language ToolFailure if `data` doesn't decode as this tool's options.
    public func validateOptions(_ data: Data) throws { try _validate(data) }
    public func presetJSON(named name: String) throws -> Data? { try _preset(name) }

    public func run(inputs: [URL], options: Data?, workDirectory: URL, progress: @escaping ProgressSink = { _ in },
                    status: @escaping StatusSink = { _ in }) async throws -> ToolProduct {
        try await _run(inputs, options, workDirectory, progress, status)
    }
}
