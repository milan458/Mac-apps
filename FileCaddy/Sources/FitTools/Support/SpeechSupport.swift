import AVFoundation
import AppKit
import Foundation
import FitCore
import NaturalLanguage
import PDFKit

// Reading documents aloud with the Mac's own voices, for Text to Speech and Make Audiobook.

// MARK: - Documents

/// Turns any document these tools take into headings and paragraphs (`SpokenDocument`).
enum DocumentReader {
    static func read(_ url: URL) throws -> SpokenDocument {
        let ext = url.pathExtension.lowercased()
        let fallback = url.deletingPathExtension().lastPathComponent
        guard SpokenText.documentExtensions.contains(ext) else {
            throw ToolFailure("“\(url.lastPathComponent)” isn't a document that can be read aloud.",
                              suggestion: "Use a TXT, Markdown, RTF, Word, OpenDocument, web page, EPUB or PDF file.")
        }
        let doc: SpokenDocument
        switch ext {
        case "pdf":
            doc = try pdf(url, fallbackTitle: fallback)
        case "rtf", "doc", "odt":
            doc = try attributed(url, fallbackTitle: fallback)
        default:
            let data: Data
            do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
            switch ext {
            case "docx":
                doc = try SpokenText.docx(data, fallbackTitle: fallback)
            case "epub":
                doc = try SpokenText.epub(data, fallbackTitle: fallback)
            case "md", "markdown":
                doc = SpokenText.document(SpokenText.blocks(markdown: TextDecoding.string(from: data)), fallbackTitle: fallback)
            case "html", "htm", "xhtml":
                doc = SpokenText.document(SpokenText.blocks(html: TextDecoding.string(from: data)), fallbackTitle: fallback)
            default:
                doc = SpokenText.document(SpokenText.blocks(plainText: TextDecoding.string(from: data)), fallbackTitle: fallback)
            }
        }
        guard !doc.isEmpty else {
            throw ToolFailure("“\(url.lastPathComponent)” has no text to read aloud.",
                              suggestion: ext == "pdf" ? "If it's a scan, run Make PDF Searchable on it first." : nil)
        }
        return doc
    }

    // MARK: PDF

    /// Chapters from the PDF's bookmarks when it has them, otherwise from headings found in the text.
    static func pdf(_ url: URL, fallbackTitle: String) throws -> SpokenDocument {
        guard let pdf = PDFDocument(url: url) else {
            throw ToolFailure("Couldn't open “\(url.lastPathComponent)” as a PDF.", suggestion: "Check it opens in Preview; it may be damaged.")
        }
        if pdf.isLocked && !pdf.unlock(withPassword: "") {
            throw ToolFailure("“\(url.lastPathComponent)” is password-protected.",
                              suggestion: "Remove the password with Add / Remove Password, then try again.")
        }
        let attributes = pdf.documentAttributes ?? [:]
        let metaTitle = (attributes[PDFDocumentAttribute.titleAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (attributes[PDFDocumentAttribute.authorAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (metaTitle?.isEmpty ?? true) ? nil : metaTitle
        let pageCount = pdf.pageCount

        func pageText(_ range: Range<Int>) -> String {
            range.compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n\n")
        }

        // Bookmarks: the top level, or the level below a single "book title" bookmark.
        var marks: [(title: String, page: Int)] = []
        if var level = pdf.outlineRoot {
            if level.numberOfChildren == 1, let only = level.child(at: 0), only.numberOfChildren > 1 { level = only }
            for i in 0..<level.numberOfChildren {
                guard let item = level.child(at: i), let page = item.destination?.page else { continue }
                let index = pdf.index(for: page)
                guard index >= 0, index < pageCount else { continue }
                let label = (item.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                marks.append((label.isEmpty ? "Part \(marks.count + 1)" : label, index))
            }
            marks.sort { $0.page < $1.page }
        }
        if marks.count >= 2 {
            var chapters: [SpokenDocument.Chapter] = []
            if marks[0].page > 0 {
                let opening = paragraphs(SpokenText.reflow(pdfText: pageText(0..<marks[0].page)))
                if !opening.isEmpty { chapters.append(SpokenDocument.Chapter(title: "Opening", text: opening)) }
            }
            for (i, mark) in marks.enumerated() {
                let end = i + 1 < marks.count ? max(mark.page + 1, marks[i + 1].page) : pageCount
                // Bookmarks that share a page share its text: give it to the last of them.
                if i + 1 < marks.count && marks[i + 1].page == mark.page { continue }
                let text = paragraphs(SpokenText.reflow(pdfText: pageText(mark.page..<min(end, pageCount))))
                chapters.append(SpokenDocument.Chapter(title: mark.title, text: text))
            }
            return SpokenDocument(title: title ?? fallbackTitle, author: author, chapters: chapters)
        }
        return SpokenText.document(SpokenText.reflow(pdfText: pageText(0..<pageCount)), fallbackTitle: fallbackTitle,
                                   author: author, title: title)
    }

    private static func paragraphs(_ blocks: [DocumentBlock]) -> String {
        blocks.map { block -> String in
            switch block {
            case .heading(_, let t), .paragraph(let t): return t
            }
        }.joined(separator: "\n\n")
    }

    // MARK: Rich text, Word 97 and OpenDocument

    /// Read with AppKit's text system. Headings are the paragraphs set larger than the body text.
    static func attributed(_ url: URL, fallbackTitle: String) throws -> SpokenDocument {
        let type: NSAttributedString.DocumentType
        switch url.pathExtension.lowercased() {
        case "doc": type = .docFormat
        case "odt": type = .openDocument
        default: type = .rtf
        }
        var attributes: NSDictionary?
        let text: NSAttributedString
        do {
            text = try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: &attributes)
        } catch {
            throw ToolFailure("Couldn't read “\(url.lastPathComponent)”: \(error.localizedDescription)",
                              suggestion: "Open it in TextEdit or Pages and save it again.")
        }
        let info = attributes as? [String: Any] ?? [:]
        let title = (info[NSAttributedString.DocumentAttributeKey.title.rawValue] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let author = (info[NSAttributedString.DocumentAttributeKey.author.rawValue] as? String).flatMap { $0.isEmpty ? nil : $0 }

        // Each paragraph with its font size and whether it's bold.
        let string = text.string as NSString
        var paragraphs: [(text: String, size: Double, bold: Bool)] = []
        var location = 0
        while location < string.length {
            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(range)
            let line = string.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            var size = 12.0
            var bold = false
            if let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont {
                size = Double(font.pointSize)
                bold = font.fontDescriptor.symbolicTraits.contains(.bold)
            }
            paragraphs.append((line, size, bold))
        }

        // Body size: the size most of the text is set in.
        var weight: [Double: Int] = [:]
        for p in paragraphs { weight[p.size, default: 0] += p.text.count }
        let body = weight.max { $0.value < $1.value }?.key ?? 12
        let headingSizes = Set(paragraphs.filter { $0.size >= body * 1.15 && $0.text.count <= 120 }.map { $0.size }).sorted(by: >)
        var blocks: [DocumentBlock] = []
        for p in paragraphs {
            if let rank = headingSizes.firstIndex(of: p.size), p.text.count <= 120 {
                blocks.append(.heading(level: rank + 1, text: p.text))
            } else if p.bold, p.size >= body, p.text.count <= 80, SpokenText.isPlainHeading(p.text) {
                blocks.append(.heading(level: headingSizes.count + 1, text: p.text))
            } else if headingSizes.isEmpty, SpokenText.isPlainHeading(p.text) {
                blocks.append(.heading(level: 1, text: p.text))
            } else {
                blocks.append(.paragraph(p.text))
            }
        }
        return SpokenText.document(blocks, fallbackTitle: fallbackTitle, author: author, title: title)
    }
}

// MARK: - Voices

enum SpeechVoices {
    /// Voices worth offering: not the novelty ones (Bells, Zarvox…) or the owner's Personal Voice.
    static func usable() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter {
            !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice)
        }
    }

    static let settingsHint = "Add voices in System Settings › Accessibility › Spoken Content › System Voice › Manage Voices."

    /// The named voice (name or identifier), or the best voice for the text's language: the
    /// highest quality one, preferring the Mac's own region ("en-GB" on a British Mac).
    static func pick(_ requested: String, for sample: String) throws -> AVSpeechSynthesisVoice {
        let voices = usable()
        guard !voices.isEmpty else {
            throw ToolFailure("This Mac has no voices to read with.", suggestion: settingsHint)
        }
        let name = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            let all = AVSpeechSynthesisVoice.speechVoices()
            if let v = all.first(where: { $0.identifier == name })
                ?? all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
                ?? best(all.filter { $0.name.lowercased().hasPrefix(name.lowercased()) }, region: nil) {
                return v
            }
            let names = voices.map(\.name)
            let list = Array(Set(names)).sorted().prefix(15).joined(separator: ", ")
            throw ToolFailure("There's no voice called “\(name)” on this Mac.",
                              suggestion: "Leave Voice empty to pick one automatically, or use one of: \(list). \(settingsHint)")
        }
        let language = NLLanguageRecognizer.dominantLanguage(for: String(sample.prefix(2_000)))?.rawValue
            ?? Locale.current.language.languageCode?.identifier ?? "en"
        let base = String(language.split(separator: "-").first ?? Substring(language)).lowercased()
        let matching = voices.filter { $0.language.lowercased().hasPrefix(base) }
        guard !matching.isEmpty else {
            let languageName = Locale.current.localizedString(forLanguageCode: base) ?? base
            throw ToolFailure("This Mac has no \(languageName) voice to read this text.", suggestion: settingsHint)
        }
        let region = Locale.current.region?.identifier
        return best(matching, region: region) ?? matching[0]
    }

    private static func best(_ voices: [AVSpeechSynthesisVoice], region: String?) -> AVSpeechSynthesisVoice? {
        voices.max { a, b in score(a, region: region) < score(b, region: region) }
    }

    private static func score(_ v: AVSpeechSynthesisVoice, region: String?) -> Int {
        var s = v.quality.rawValue * 10
        if let region, v.language.uppercased().hasSuffix("-" + region.uppercased()) { s += 5 }
        // Siri-style "compact" voices are named in the identifier; prefer the fuller ones.
        if v.identifier.contains("compact") { s -= 1 }
        return s
    }

    /// AVSpeechUtterance's rate for a speed multiplier (1 = normal). The scale isn't linear:
    /// 0.5 is normal speech and 1 is the fastest.
    static func utteranceRate(speed: Double) -> Float {
        let s = min(max(speed, 0.5), 2)
        let normal = Double(AVSpeechUtteranceDefaultSpeechRate)
        let rate = s <= 1 ? normal * s : normal + (Double(AVSpeechUtteranceMaximumSpeechRate) - normal) * (s - 1) / 2
        return Float(min(max(rate, Double(AVSpeechUtteranceMinimumSpeechRate)), Double(AVSpeechUtteranceMaximumSpeechRate)))
    }

    /// Words per minute for `say` at a speed multiplier.
    static func wordsPerMinute(speed: Double) -> Int { Int((180 * min(max(speed, 0.5), 2)).rounded()) }
}

// MARK: - Writing the audio

/// An AAC (.m4a) file that speech and silence are appended to, keeping count of the time written.
final class SpeechAudioSink: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    /// Silence asked for before the first audio arrived (the format isn't known until then).
    private var pendingSilence = 0.0

    init(url: URL) {
        self.url = url
        try? FileManager.default.removeItem(at: url)
    }

    /// Seconds written so far, including silence still to be written.
    var seconds: Double {
        lock.lock(); defer { lock.unlock() }
        guard let file else { return pendingSilence }
        return Double(frames) / file.processingFormat.sampleRate
    }

    var hasAudio: Bool { lock.lock(); defer { lock.unlock() }; return file != nil && frames > 0 }

    func append(_ buffer: AVAudioPCMBuffer) throws {
        guard buffer.frameLength > 0 else { return }
        lock.lock(); defer { lock.unlock() }
        let file = try openIfNeeded(like: buffer.format)
        let target = file.processingFormat
        if buffer.format == target {
            try file.write(from: buffer)
            frames += AVAudioFramePosition(buffer.frameLength)
            return
        }
        guard let converter = AVAudioConverter(from: buffer.format, to: target) else {
            throw ToolFailure("The voice's audio couldn't be converted (\(buffer.format)).")
        }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 4_096
        let fed = MediaPump.Flag()
        while true {
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
                throw ToolFailure("Not enough memory to write the speech.")
            }
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, inputStatus in
                if fed.isSet {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                fed.set()
                inputStatus.pointee = .haveData
                return buffer
            }
            if status == .error {
                throw ToolFailure("The voice's audio couldn't be converted: \(error?.localizedDescription ?? "unknown error").")
            }
            if out.frameLength > 0 {
                try file.write(from: out)
                frames += AVAudioFramePosition(out.frameLength)
            }
            if status == .endOfStream || status == .inputRanDry || out.frameLength == 0 { break }
        }
    }

    func silence(_ seconds: Double) throws {
        guard seconds > 0 else { return }
        lock.lock(); defer { lock.unlock() }
        guard let file else { pendingSilence += seconds; return }
        try writeSilence(seconds, to: file)
    }

    /// Closes the file and returns its length in seconds.
    func finish() throws -> Double {
        lock.lock(); defer { lock.unlock() }
        guard let file, frames > 0 else {
            throw ToolFailure("The voice didn't produce any sound.", suggestion: SpeechVoices.settingsHint)
        }
        let length = Double(frames) / file.processingFormat.sampleRate
        if #available(macOS 15, *) { file.close() }
        self.file = nil
        return length
    }

    private func openIfNeeded(like format: AVAudioFormat) throws -> AVAudioFile {
        if let file { return file }
        let rate = AudioSettings.aacSampleRate(for: format.sampleRate)
        let channels = format.channelCount >= 2 ? 2 : 1
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: AudioSettings.aacBitrate(requested: channels == 1 ? 64_000 : 96_000, sampleRate: rate, channels: channels),
        ]
        let made: AVAudioFile
        do {
            made = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            throw ToolFailure("Couldn't create the audio file: \(error.localizedDescription)")
        }
        file = made
        if pendingSilence > 0 {
            try writeSilence(pendingSilence, to: made)
            pendingSilence = 0
        }
        return made
    }

    private func writeSilence(_ seconds: Double, to file: AVAudioFile) throws {
        let format = file.processingFormat
        var remaining = AVAudioFrameCount((seconds * format.sampleRate).rounded())
        while remaining > 0 {
            let n = min(remaining, 16_384)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) else {
                throw ToolFailure("Not enough memory to write the speech.")
            }
            buffer.frameLength = n
            if let channels = buffer.floatChannelData {
                for c in 0..<Int(format.channelCount) { channels[c].update(repeating: 0, count: Int(n)) }
            }
            try file.write(from: buffer)
            frames += AVAudioFramePosition(n)
            remaining -= n
        }
    }
}

// MARK: - Speaking

/// Speaks `SpeechPiece`s into a `SpeechAudioSink` with AVSpeechSynthesizer's offline renderer
/// (`write(_:toBufferCallback:)`). If that stalls, which it can when nothing drives the main
/// run loop, the rest is spoken with `/usr/bin/say` instead, which uses the same voices.
final class SpeechRenderer: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    let voice: AVSpeechSynthesisVoice
    let speed: Double
    private let synthesizer = AVSpeechSynthesizer()
    private let lock = NSLock()
    private var current: UtteranceRun?
    private var useSay = false

    /// Seconds without any audio before the synthesizer counts as stuck.
    var firstBufferTimeout: Double = 45
    /// Seconds of quiet after audio has arrived that count as the end of an utterance, for macOS
    /// versions that send neither the empty end buffer nor `didFinish`. Rendering runs much faster
    /// than real time, so a gap this long mid-sentence doesn't happen.
    var endGap: Double = 5

    init(voice: AVSpeechSynthesisVoice, speed: Double) {
        self.voice = voice
        self.speed = speed
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks the pieces in order. `chapterStarted(index, seconds)` is called as each chapter begins.
    func speak(_ pieces: [SpeechPiece], into sink: SpeechAudioSink, workDirectory: URL,
               progress: ProgressSink, chapterStarted: (Int, Double) -> Void = { _, _ in }) async throws {
        let total = Double(max(1, pieces.count))
        var i = 0
        while i < pieces.count {
            try Task.checkCancellation()
            switch pieces[i] {
            case .chapter(let index):
                chapterStarted(index, sink.seconds)
            case .pause(let seconds):
                try sink.silence(seconds)
            case .text(let text):
                if !useSay {
                    do {
                        try await speakWithSynthesizer(text, into: sink)
                    } catch SpeechStall.stalled {
                        useSay = true
                    }
                }
                if useSay {
                    try await speakWithSay(text, into: sink, workDirectory: workDirectory)
                }
            }
            i += 1
            progress(Double(i) / total)
        }
    }

    // MARK: AVSpeechSynthesizer

    private enum SpeechStall: Error { case stalled }

    private final class UtteranceRun: @unchecked Sendable {
        let utterance: AVSpeechUtterance
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Error>?
        private(set) var lastActivity = Date()
        private(set) var gotAudio = false

        init(utterance: AVSpeechUtterance, continuation: CheckedContinuation<Void, Error>) {
            self.utterance = utterance
            self.continuation = continuation
        }

        var isDone: Bool { lock.lock(); defer { lock.unlock() }; return continuation == nil }

        func touch(audio: Bool) {
            lock.lock(); lastActivity = Date(); if audio { gotAudio = true }; lock.unlock()
        }

        func idle() -> (seconds: Double, gotAudio: Bool) {
            lock.lock(); defer { lock.unlock() }
            return (Date().timeIntervalSince(lastActivity), gotAudio)
        }

        func finish(_ error: Error? = nil) {
            lock.lock()
            let c = continuation
            continuation = nil
            lock.unlock()
            if let error { c?.resume(throwing: error) } else { c?.resume() }
        }
    }

    private func speakWithSynthesizer(_ text: String, into sink: SpeechAudioSink) async throws {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = SpeechVoices.utteranceRate(speed: speed)
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        var watchdog: Task<Void, Never>?
        defer { watchdog?.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let run = UtteranceRun(utterance: utterance, continuation: continuation)
                self.lock.lock(); self.current = run; self.lock.unlock()
                let firstLimit = self.firstBufferTimeout, gapLimit = self.endGap
                watchdog = Task { [weak self] in
                    while !Task.isCancelled && !run.isDone {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        let (idle, gotAudio) = run.idle()
                        if gotAudio && idle > gapLimit {
                            run.finish()
                        } else if !gotAudio && idle > firstLimit {
                            self?.synthesizer.stopSpeaking(at: .immediate)
                            run.finish(SpeechStall.stalled)
                        }
                    }
                }
                self.synthesizer.write(utterance) { buffer in
                    guard !run.isDone else { return }
                    guard let pcm = buffer as? AVAudioPCMBuffer else { run.touch(audio: false); return }
                    if pcm.frameLength == 0 {
                        // An empty buffer marks the end of the utterance.
                        run.finish()
                        return
                    }
                    run.touch(audio: true)
                    do { try sink.append(pcm) } catch {
                        run.finish(error)
                    }
                }
            }
        } onCancel: {
            self.synthesizer.stopSpeaking(at: .immediate)
            self.lock.lock(); let run = self.current; self.lock.unlock()
            run?.finish(CancellationError())
        }
        lock.lock(); current = nil; lock.unlock()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        lock.lock(); let run = current; lock.unlock()
        // Some macOS versions never send the empty end buffer; this delegate call is the fallback.
        // It can arrive before the last buffers, so give them a moment.
        guard let run, run.utterance === utterance else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { run.finish() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        lock.lock(); let run = current; lock.unlock()
        guard let run, run.utterance === utterance else { return }
        run.finish(CancellationError())
    }

    // MARK: say

    private func speakWithSay(_ text: String, into sink: SpeechAudioSink, workDirectory: URL) async throws {
        let textFile = workDirectory.appendingPathComponent("say-\(UUID().uuidString).txt")
        let audioFile = workDirectory.appendingPathComponent("say-\(UUID().uuidString).aiff")
        defer {
            try? FileManager.default.removeItem(at: textFile)
            try? FileManager.default.removeItem(at: audioFile)
        }
        try Data(text.utf8).write(to: textFile)
        let say = URL(fileURLWithPath: "/usr/bin/say")
        let rate = String(SpeechVoices.wordsPerMinute(speed: speed))
        var result = try await ExternalProcess.run(say, ["-v", voice.name, "-r", rate, "-o", audioFile.path, "-f", textFile.path],
                                                   timeout: 600)
        if !result.succeeded {
            // `say` names some voices differently; its default voice is better than nothing.
            result = try await ExternalProcess.run(say, ["-r", rate, "-o", audioFile.path, "-f", textFile.path], timeout: 600)
        }
        guard result.succeeded else {
            throw ToolFailure("The Mac's speech engine didn't respond.",
                              suggestion: "Try another voice, or restart the Mac if speech has stopped working everywhere.")
        }
        let input: AVAudioFile
        do { input = try AVAudioFile(forReading: audioFile) } catch {
            throw ToolFailure("The Mac's speech engine produced no audio.", suggestion: SpeechVoices.settingsHint)
        }
        let chunk: AVAudioFrameCount = 32_768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: chunk) else {
            throw ToolFailure("Not enough memory to write the speech.")
        }
        while input.framePosition < input.length {
            try input.read(into: buffer, frameCount: chunk)
            if buffer.frameLength == 0 { break }
            try sink.append(buffer)
        }
    }
}
