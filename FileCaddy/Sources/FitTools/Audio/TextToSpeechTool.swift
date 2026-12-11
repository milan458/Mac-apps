import AVFoundation
import Foundation
import FitCore

/// Read a document aloud into an M4A with one of the Mac's own voices. Headings become chapters.
public struct TextToSpeechTool: FileTool {
    public struct Options: ToolOptions {
        /// A voice name such as "Daniel" or "Samantha". Empty: the best voice for the text's language.
        public var voice: String = ""
        /// 1 is normal speed; 0.5 is half as fast, 2 twice as fast.
        public var speed: Double = 1
        /// Say each chapter's heading before it.
        public var readHeadings: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var slow = Options(); slow.speed = 0.8
            var fast = Options(); fast.speed = 1.3
            return [
                ToolPreset("Normal", detail: "The best voice for the text's language", Options()),
                ToolPreset("Slower", detail: "Easier to follow", slow),
                ToolPreset("Faster", detail: "For skimming", fast),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "text-to-speech",
        name: "Text to Speech",
        summary: "Read a text, Word, EPUB or PDF document aloud into an M4A with one of your Mac's voices.",
        categories: [.audio],
        accepts: [.other, .pdf],
        keywords: ["tts", "read aloud", "speak", "voice", "narrate", "spoken", "txt to mp3", "docx", "epub", "say"],
        pickerRank: 80
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard SpokenText.isDocument(input) else {
            throw ToolSkip("Not a document that can be read aloud.")
        }
        guard o.speed.isFinite, o.speed >= 0.5, o.speed <= 2 else {
            throw ToolFailure("Speed has to be between 0.5 and 2.")
        }
        job.status("Reading the document")
        let doc = try DocumentReader.read(input)
        try Task.checkCancellation()
        let spoken = try await SpeechJob.render(doc, voiceName: o.voice, speed: o.speed, readHeadings: o.readHeadings,
                                                workDirectory: job.workDirectory, progress: job.progress, status: job.status)
        defer { try? FileManager.default.removeItem(at: spoken.url) }

        var file = try MP4File(contentsOf: spoken.url)
        var tags = AudioTagChanges()
        tags.title = doc.title
        tags.artist = doc.author
        tags.comment = "Read by \(spoken.voiceName)"
        tags.artwork = doc.cover
        file.apply(tags)
        let chapters = SpeechJob.chapters(doc.chapters.map(\.title), starts: spoken.chapterStarts)
        if chapters.count >= 2 { try file.setChapters(chapters) }
        let output = job.output(for: input, suffix: "", ext: "m4a")
        try file.write(to: output)
        try await SpeechJob.verify(output, expectedChapters: chapters.count >= 2 ? chapters.count : 0)

        var notes = ["\(doc.wordCount) words, \(TimeCode.format(spoken.seconds)) long, read by \(spoken.voiceName)."]
        if chapters.count >= 2 { notes.append("\(chapters.count) chapters, one for each heading.") }
        return ToolProduct(file: output, notes: notes, detail: "M4A · \(spoken.voiceName)")
    }
}

/// The work Text to Speech and Make Audiobook share: speak a document into an M4A and note where
/// each chapter starts.
enum SpeechJob {
    struct Spoken {
        let url: URL
        let seconds: Double
        let chapterStarts: [Double]
        let voiceName: String
    }

    static func render(_ doc: SpokenDocument, voiceName: String, speed: Double, readHeadings: Bool, workDirectory: URL,
                       progress: @escaping ProgressSink, status: @escaping StatusSink) async throws -> Spoken {
        let sample = doc.chapters.prefix(4).map(\.text).joined(separator: " ")
        let voice = try SpeechVoices.pick(voiceName, for: sample)
        let pieces = SpokenText.pieces(doc, chapterTitles: readHeadings)
        let url = workDirectory.appendingPathComponent("speech-\(UUID().uuidString).m4a")
        let sink = SpeechAudioSink(url: url)
        let renderer = SpeechRenderer(voice: voice, speed: speed)
        var starts = [Double](repeating: 0, count: doc.chapters.count)
        status("Speaking with \(voice.name)")
        do {
            try await renderer.speak(pieces, into: sink, workDirectory: workDirectory, progress: { progress(min(0.97, $0 * 0.97)) }) { index, seconds in
                if index < starts.count { starts[index] = seconds }
            }
        } catch {
            _ = try? sink.finish()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        let seconds = try sink.finish()
        return Spoken(url: url, seconds: seconds, chapterStarts: starts, voiceName: voice.name)
    }

    /// Chapter markers from titles and start times, dropping any that start within a second of the
    /// one before (an empty chapter) so every chapter can be skipped to.
    static func chapters(_ titles: [String], starts: [Double]) -> [MP4File.Chapter] {
        var out: [MP4File.Chapter] = []
        for (title, start) in zip(titles, starts) {
            if let last = out.last, start - last.start < 1 {
                continue
            }
            out.append(MP4File.Chapter(title: title.isEmpty ? "Chapter \(out.count + 1)" : title, start: start))
        }
        return out
    }

    /// The saved file must play, and Apple's own reader must see its chapters.
    static func verify(_ url: URL, expectedChapters: Int) async throws {
        let source = try await MediaSource.load(url)
        guard !source.audioTracks.isEmpty, source.duration > 0 else {
            throw ToolFailure("The spoken audio didn't play back, so it wasn't saved.", suggestion: "Please send us this message.")
        }
        guard expectedChapters > 0 else { return }
        let locales = (try? await source.asset.load(.availableChapterLocales)) ?? []
        var groups = try await source.asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: locales.map(\.identifier) + ["und"])
        if groups.isEmpty, let locale = locales.first {
            groups = try await source.asset.loadChapterMetadataGroups(withTitleLocale: locale, containingItemsWithCommonKeys: [])
        }
        guard groups.count == expectedChapters else {
            throw ToolFailure("The chapters didn't read back (\(groups.count) of \(expectedChapters)), so the file wasn't saved.",
                              suggestion: "Please send us this message.")
        }
    }
}
