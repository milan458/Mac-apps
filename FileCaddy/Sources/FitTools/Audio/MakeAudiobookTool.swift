import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// Join audio files, documents or both, in order, into one M4B audiobook with chapters. Each audio
/// file is a chapter; documents are read aloud with one of the Mac's voices, a chapter per heading
/// (or per EPUB chapter, or per PDF bookmark).
public struct MakeAudiobookTool: FileTool {
    public struct Options: ToolOptions {
        /// Empty: the document's own title, the album name, or the first file's name.
        public var title: String = ""
        /// Empty: the document's author or the files' artist.
        public var author: String = ""
        /// Cover image. Empty: the EPUB's cover, the first file's artwork or a cover.jpg beside it.
        public var artwork: String = ""
        /// For documents: a voice name such as "Daniel". Empty: the best voice for the language.
        public var voice: String = ""
        /// For documents: 1 is normal speed.
        public var speed: Double = 1
        /// For documents: say each chapter's heading before it.
        public var readHeadings: Bool = true
        /// Output file name without extension. Empty: the title.
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var slow = Options(); slow.speed = 0.85
            return [
                ToolPreset("Audiobook", detail: "Chapters from files and headings", Options()),
                ToolPreset("Slower reading", detail: "Documents read a little slower", slow),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "make-audiobook",
        name: "Make Audiobook",
        summary: "Join MP3s or read a document aloud into one M4B audiobook, with a chapter for each file or heading.",
        categories: [.audio],
        accepts: [.audio, .other, .pdf],
        mode: .combine,
        keywords: ["m4b", "audiobook", "chapters", "join mp3", "combine mp3", "epub to audio", "book", "apple books"],
        pickerRank: 55
    )

    private enum Source {
        case audio(MediaSource, title: String)
        case document(URL, SpokenDocument)
    }

    private struct Part {
        let url: URL
        let asset: AVURLAsset
        let track: AVAssetTrack
        let range: CMTimeRange
        /// Chapter titles and starts within this part.
        let chapters: [MP4File.Chapter]
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard !job.inputs.isEmpty else { throw ToolSkip("Add audio files or a document.") }
        guard o.speed.isFinite, o.speed >= 0.5, o.speed <= 2 else {
            throw ToolFailure("Speed has to be between 0.5 and 2.")
        }

        // Read everything first, so a bad file fails before minutes of speaking.
        job.status("Reading the files")
        var sources: [Source] = []
        for url in job.inputs {
            try Task.checkCancellation()
            if FileKind.of(url) == .audio {
                let media = try await MediaSource.load(url)
                guard !media.audioTracks.isEmpty else { throw ToolFailure("“\(url.lastPathComponent)” has no audio.") }
                try media.requireDuration()
                let tagged = await Self.text(media, .commonKeyTitle)
                sources.append(.audio(media, title: tagged ?? AudioTagChanges.title(fromFileName: url.lastPathComponent)))
            } else if SpokenText.isDocument(url) {
                let doc = try DocumentReader.read(url)
                sources.append(.document(url, doc))
            } else {
                throw ToolFailure("“\(url.lastPathComponent)” isn't audio or a document.",
                                  suggestion: "Add MP3 or M4A files, or a TXT, Word, EPUB or PDF document.")
            }
        }
        job.progress(0.02)

        // Speak the documents. Progress is shared out by length.
        let words = sources.map { source -> Int in
            if case .document(_, let doc) = source { return max(1, doc.wordCount) }
            return 0
        }
        let totalWords = Double(max(1, words.reduce(0, +)))
        let hasDocuments = words.contains { $0 > 0 }
        let speakShare = hasDocuments ? 0.85 : 0.0
        var done = 0.0
        var parts: [Part] = []
        var spokenFiles: [URL] = []
        var voiceName: String?
        defer { for url in spokenFiles { try? FileManager.default.removeItem(at: url) } }

        for (i, source) in sources.enumerated() {
            try Task.checkCancellation()
            switch source {
            case .audio(let media, let title):
                let range = try await media.audioTracks[0].load(.timeRange)
                guard range.duration.seconds > 0.01 else { throw ToolFailure("“\(media.url.lastPathComponent)” has no playable length.") }
                parts.append(Part(url: media.url, asset: media.asset, track: media.audioTracks[0], range: range,
                                  chapters: [MP4File.Chapter(title: title, start: 0)]))
            case .document(let url, let doc):
                let base = 0.02 + done / totalWords * speakShare
                let share = Double(words[i]) / totalWords * speakShare
                let spoken = try await SpeechJob.render(doc, voiceName: o.voice, speed: o.speed, readHeadings: o.readHeadings,
                                                        workDirectory: job.workDirectory,
                                                        progress: { job.progress(base + $0 * share) }, status: job.status)
                spokenFiles.append(spoken.url)
                voiceName = spoken.voiceName
                done += Double(words[i])
                let media = try await MediaSource.load(spoken.url)
                guard let track = media.audioTracks.first else { throw ToolFailure("The spoken audio for “\(url.lastPathComponent)” is empty.") }
                let range = try await track.load(.timeRange)
                parts.append(Part(url: spoken.url, asset: media.asset, track: track, range: range,
                                  chapters: SpeechJob.chapters(doc.chapters.map(\.title), starts: spoken.chapterStarts)))
            }
        }
        job.status("Making the audiobook")

        // One part from speech is already an M4A; anything else is joined into one.
        let joined: URL
        var chapters: [MP4File.Chapter] = []
        if parts.count == 1, case .document = sources[0] {
            joined = parts[0].url
            chapters = parts[0].chapters
        } else {
            let composition = AVMutableComposition()
            guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ToolFailure("Couldn't start the audiobook.")
            }
            var cursor = CMTime.zero
            for part in parts {
                do {
                    try track.insertTimeRange(part.range, of: part.track, at: cursor)
                } catch {
                    throw ToolFailure("Couldn't add “\(part.url.lastPathComponent)” to the audiobook: \(error.localizedDescription)",
                                      suggestion: "Check it plays in QuickTime Player, or convert it to M4A first.")
                }
                let offset = cursor.seconds
                chapters += part.chapters.map { MP4File.Chapter(title: $0.title, start: offset + $0.start) }
                cursor = cursor + part.range.duration
            }
            joined = job.scratchFile(ext: "m4a")
            spokenFiles.append(joined)
            let base = 0.02 + speakShare
            try await MergeAudioTool.exportM4A(composition, audioMix: nil, to: joined) { job.progress(base + $0 * (0.97 - base)) }
        }
        chapters = SpeechJob.chapters(chapters.map(\.title), starts: chapters.map(\.start))

        // Title, author and cover.
        var title = o.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var author = o.author.trimmingCharacters(in: .whitespacesAndNewlines)
        var cover: AudioTags.Artwork?
        for source in sources {
            switch source {
            case .document(_, let doc):
                if title.isEmpty { title = doc.title }
                if author.isEmpty { author = doc.author ?? "" }
                if cover == nil { cover = doc.cover }
            case .audio(let media, _):
                if title.isEmpty { title = await Self.text(media, .commonKeyAlbumName) ?? "" }
                if author.isEmpty { author = await Self.text(media, .commonKeyArtist) ?? "" }
                if cover == nil { cover = await Self.artwork(media) }
            }
        }
        if title.isEmpty { title = job.inputs[0].deletingPathExtension().lastPathComponent }
        let artworkPath = o.artwork.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artworkPath.isEmpty {
            cover = try CoverArt.load(URL(fileURLWithPath: (artworkPath as NSString).expandingTildeInPath), scratch: job.scratchFile(ext: "jpg"))
        } else if cover == nil, let found = CoverArt.inFolder(of: job.inputs[0]) {
            cover = try? CoverArt.load(found, scratch: job.scratchFile(ext: "jpg"))
        }

        var file = try MP4File(contentsOf: joined)
        var tags = AudioTagChanges()
        tags.title = title
        tags.album = title
        tags.artist = author.isEmpty ? nil : author
        tags.albumArtist = author.isEmpty ? nil : author
        tags.genre = "Audiobook"
        if let voiceName { tags.comment = "Read by \(voiceName)" }
        tags.artwork = cover
        file.apply(tags)
        if chapters.count >= 2 { try file.setChapters(chapters) }
        file.markAsAudiobook()

        let name = o.outputName.trimmingCharacters(in: .whitespaces)
        let output = job.output(named: OutputNaming.sanitize(name.isEmpty ? title : name) + ".m4b")
        try file.write(to: output)
        try await SpeechJob.verify(output, expectedChapters: chapters.count >= 2 ? chapters.count : 0)
        job.progress(1)

        let length = file.duration
        var notes = ["\(TimeCode.format(length)) long, \(chapters.count) chapter\(chapters.count == 1 ? "" : "s")."]
        if let voiceName { notes.append("Documents read by \(voiceName).") }
        if cover == nil { notes.append("No cover art: add one with the Artwork option.") }
        return ToolProduct(file: output, notes: notes, detail: "M4B · \(chapters.count) chapter\(chapters.count == 1 ? "" : "s")")
    }

    private static func text(_ media: MediaSource, _ key: AVMetadataKey) async -> String? {
        guard let item = media.metadata.first(where: { $0.commonKey == key }) else { return nil }
        guard let value = try? await item.load(.stringValue) else { return nil }
        let t = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func artwork(_ media: MediaSource) async -> AudioTags.Artwork? {
        guard let item = media.metadata.first(where: { $0.commonKey == .commonKeyArtwork }),
              let data = try? await item.load(.dataValue) else { return nil }
        return AudioTags.Artwork.sniff(data)
    }
}
