import Foundation
import FitCore

/// Add Subtitle Track: puts SRT or VTT files into an MP4, M4V or MOV as subtitle tracks viewers
/// switch on and off (3GPP timed text, which QuickTime, Apple TV, iPhone, VLC and most TVs show).
/// The picture and sound are copied exactly, with no re-encoding: only the file's index grows and
/// the subtitle text is added after it. Each file's language comes from its name ("Film.fr.srt")
/// or the language set here.
public struct AddSubtitleTrackTool: FileTool {
    public struct Options: ToolOptions {
        /// Used for subtitle files whose names don't say ("en", "fr", "pt-BR"). Empty = unknown.
        public var language: String = ""
        /// Select the first added track when the video starts (viewers can still switch it off).
        public var showByDefault: Bool = false
        /// Keep subtitle tracks already in the video.
        public var keepExisting: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var on = Options(); on.showByDefault = true
            var replace = Options(); replace.keepExisting = false
            return [
                ToolPreset("Off until chosen", detail: "Viewers switch them on", Options()),
                ToolPreset("On by default", detail: "The first track shows at once", on),
                ToolPreset("Replace existing subtitles", detail: "Remove the tracks already there", replace),
            ]
        }
    }

    public init() {}

    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov"]

    public let descriptor = ToolDescriptor(
        id: "add-subtitle-track",
        name: "Add Subtitle Track",
        summary: "Add SRT or VTT files to an MP4 or MOV as subtitles viewers can switch on and off, without re-encoding.",
        categories: [.video],
        accepts: [.video, .other],
        mode: .combine,
        keywords: ["add subtitles to video", "soft subtitles", "subtitle track", "embed subtitles", "mux subtitles", "srt", "vtt",
                   "captions", "closed captions", "cc", "languages", "tx3g", "mp4 subtitles"],
        pickerRank: 46,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let videos = job.inputs.filter { FileKind.of($0) == .video }
        let subtitles = job.inputs.filter { SubtitleFiles.extensions.contains($0.pathExtension.lowercased()) }
        let others = job.inputs.filter { FileKind.of($0) != .video && !SubtitleFiles.extensions.contains($0.pathExtension.lowercased()) }
        guard !videos.isEmpty else { throw ToolSkip("Add a video along with its .srt or .vtt subtitles.") }
        guard !subtitles.isEmpty else {
            throw ToolSkip("Add the .srt or .vtt subtitle files too; each becomes a track in the video.")
        }
        var fallback: String?
        if !o.language.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let id = SubtitleLanguage.identifier(o.language) else {
                throw ToolFailure("“\(o.language)” isn't a language code.", suggestion: "Use a code like en, fr, de or pt-BR.")
            }
            fallback = id
        }

        var files: [ProducedFile] = []
        var notes = others.map { "“\($0.lastPathComponent)” isn't a video or subtitle file, so it was left out." }
        var failures: [ToolFailure] = []
        var unused = Set(subtitles)
        for (i, video) in videos.enumerated() {
            try Task.checkCancellation()
            // Subtitles named after this video, or all of them when there's one video.
            let base = video.deletingPathExtension().lastPathComponent.lowercased()
            var mine = subtitles.filter {
                let name = $0.deletingPathExtension().lastPathComponent.lowercased()
                return name == base || name.hasPrefix(base + ".")
            }
            if mine.isEmpty && videos.count == 1 { mine = subtitles }
            do {
                guard !mine.isEmpty else {
                    throw ToolFailure("No subtitles found for “\(video.lastPathComponent)”.",
                                      suggestion: "Name them after the video, e.g. “\(base).en.srt”.")
                }
                mine.forEach { unused.remove($0) }
                let (url, note) = try add(mine, to: video, options: o, fallback: fallback, job: job)
                files.append(ProducedFile(url: url))
                notes.append(note)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if videos.count == 1 { throw error }
                let failure = (error as? ToolSkip).map { ToolFailure($0.reason) } ?? ToolFailure.from(error)
                failures.append(failure)
                notes.append("“\(video.lastPathComponent)” wasn't done: \(failure.message)")
            }
            job.progress(Double(i + 1) / Double(videos.count))
        }
        for s in unused.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            notes.append("“\(s.lastPathComponent)” doesn't match any video's name, so it wasn't added.")
        }
        if files.isEmpty, let first = failures.first { throw first }
        return ToolProduct(files: files, notes: notes, detail: "Soft subtitles · video and sound copied as they are")
    }

    private func add(_ subtitles: [URL], to video: URL, options o: Options, fallback: String?,
                     job: ToolJob<Options>) throws -> (URL, String) {
        let ext = video.pathExtension.lowercased()
        guard Self.videoExtensions.contains(ext) else {
            if MediaSource.ffmpegOnlyExtensions.contains(ext) {
                throw ToolFailure("Subtitle tracks in \(ext.uppercased()) files need the ffmpeg engine, which isn't in this build yet.",
                                  suggestion: "Convert the video to MP4 with Convert Video (Fast), then add the subtitles.")
            }
            throw ToolFailure("Subtitle tracks can be added to MP4, M4V and MOV videos.",
                              suggestion: "Convert the video to MP4 with Convert Video (Fast) first.")
        }
        var file: MP4File
        do {
            file = try MP4File(contentsOf: video)
        } catch let failure as ToolFailure {
            throw ToolFailure("Couldn't read “\(video.lastPathComponent)”: \(failure.message)", suggestion: failure.suggestion)
        }
        guard file.videoSize.width > 0 else {
            throw ToolFailure("“\(video.lastPathComponent)” has no picture.", suggestion: "Add subtitles to a video file.")
        }
        var removed = 0
        if !o.keepExisting { removed = file.removeSubtitleTracks() }

        var specs: [SubtitleTrackSpec] = []
        var described: [String] = []
        for (k, url) in subtitles.enumerated() {
            let doc = try SubtitleFiles.open(url, toolName: descriptor.name)
            guard !doc.cues.isEmpty else { throw ToolFailure("“\(url.lastPathComponent)” has no subtitles in it.") }
            let named = SubtitleLanguage.fromFileName(url.lastPathComponent, videoName: video.lastPathComponent)
            let language = named.language ?? fallback ?? ""
            specs.append(SubtitleTrackSpec(cues: doc.cues, language: language, isDefault: o.showByDefault && k == 0, isForced: named.forced))
            let name = language.isEmpty ? "unknown language" : SubtitleTranslation.languageName(language)
            described.append("\(name)\(named.forced ? " (forced)" : "")")
        }
        try file.addSubtitleTracks(specs)
        let out = job.output(for: video, suffix: "-subtitles", ext: video.pathExtension)
        try file.write(to: out)
        var note = "Added \(specs.count) subtitle track\(specs.count == 1 ? "" : "s") to “\(video.lastPathComponent)”: \(described.joined(separator: ", "))."
        if removed > 0 { note += " Removed \(removed) that \(removed == 1 ? "was" : "were") there before." }
        if described.contains(where: { $0.hasPrefix("unknown") }) {
            note += " Name files like “Film.fr.srt”, or set the language, so players can label them."
        }
        return (out, note)
    }
}
