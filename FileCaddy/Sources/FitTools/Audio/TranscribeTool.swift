import AVFoundation
import CoreMedia
import Foundation
import FitCore
import Speech

/// Speech to text, on this Mac only: Apple's on-device speech recogniser (Speech framework, with
/// `requiresOnDeviceRecognition`), writing a transcript and SRT/VTT subtitles. Long files are
/// decoded once and recognised in pieces of up to a minute, cut at the quietest moment so words
/// aren't split.
public struct TranscribeTool: FileTool {
    public struct Options: ToolOptions {
        /// A language like "en-US" or "fr-FR". Empty = the Mac's language.
        public var language: String = ""
        public var txt: Bool = true
        public var srt: Bool = true
        public var vtt: Bool = false
        /// Start each line of the .txt with its time, "[1:05]".
        public var timestamps: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var textOnly = Options(); textOnly.srt = false
            var subtitles = Options(); subtitles.txt = false; subtitles.vtt = true
            var timed = Options(); timed.srt = false; timed.timestamps = true
            return [
                ToolPreset("Text and subtitles", detail: "A .txt transcript and .srt subtitles", Options()),
                ToolPreset("Text only", detail: "A .txt transcript", textOnly),
                ToolPreset("Subtitles", detail: "SRT and WebVTT, for video players and the web", subtitles),
                ToolPreset("Text with times", detail: "Each line starts with its time, for notes", timed),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "transcribe",
        name: "Transcribe",
        summary: "Turn speech in audio and video into text and subtitles, privately on this Mac.",
        categories: [.audio],
        accepts: [.audio, .video],
        keywords: ["speech to text", "transcription", "transcript", "subtitles", "captions", "srt", "voice memo to text",
                   "dictation", "meeting notes", "interview"],
        pickerRank: 30,
        maxParallel: 1
    )

    /// Audio goes to the recogniser as 16 kHz mono, in pieces of at most this long.
    static let sampleRate = 16_000.0
    static let maxPiece = 60.0
    static let minPiece = 40.0

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        guard o.txt || o.srt || o.vtt else {
            throw ToolFailure("Choose at least one thing to save: text, SRT or WebVTT.")
        }

        let recognizer = try await SpeechAccess.recognizer(language: o.language)
        let languageName = Locale.current.localizedString(forIdentifier: recognizer.locale.identifier) ?? recognizer.locale.identifier

        let source = try await MediaSource.load(input)
        guard !source.audioTracks.isEmpty else {
            throw ToolFailure("“\(input.lastPathComponent)” has no sound to transcribe.")
        }
        try source.requireDuration()

        let words = try await Self.recognise(source, recognizer: recognizer, progress: job.progress)
        guard !words.isEmpty else {
            throw ToolSkip("No speech was found in “\(input.lastPathComponent)”.")
        }

        var layout = Transcript.Layout()
        layout.separator = Transcript.separator(forLanguage: recognizer.locale.identifier)
        let cues = Transcript.cues(from: words, layout: layout)
        let transcript = Transcript.text(cues, timestamps: o.timestamps, separator: layout.separator)

        var files: [ProducedFile] = []
        func save(_ text: String, ext: String) throws {
            let url = job.output(for: input, suffix: "", ext: ext)
            do { try Data(text.utf8).write(to: url, options: .atomic) } catch {
                throw ToolFailure("Couldn't write “\(url.lastPathComponent)”: \(error.localizedDescription)")
            }
            files.append(ProducedFile(url: url))
        }
        if o.txt { try save(transcript, ext: "txt") }
        if o.srt { try save(Subtitles.srt(cues), ext: "srt") }
        if o.vtt { try save(Subtitles.vtt(cues), ext: "vtt") }
        job.progress(1)

        let wordCount = words.count
        return ToolProduct(files: files, notes: ["\(wordCount) words, \(cues.count) subtitles."], text: transcript,
                           detail: "On-device · \(languageName)")
    }

    /// Decodes the sound of `source` once (only `timeRange`, when given) and recognises it piece by
    /// piece, cut at quiet moments. Word times are from the start of the file. Make Clips uses this
    /// for its captions.
    static func recognise(_ source: MediaSource, timeRange: CMTimeRange? = nil, recognizer: SFSpeechRecognizer,
                          progress: @escaping ProgressSink) async throws -> [TranscriptWord] {
        let input = source.url
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: source.asset) } catch { throw ToolFailure.unreadable(input) }
        if let timeRange { reader.timeRange = timeRange }
        let output = AVAssetReaderAudioMixOutput(audioTracks: source.audioTracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ToolFailure("Couldn't decode the sound of “\(input.lastPathComponent)”.") }
        reader.add(output)
        guard reader.startReading() else {
            throw ToolFailure("Couldn't read “\(input.lastPathComponent)”: \(reader.error?.localizedDescription ?? "unknown error").")
        }
        defer { reader.cancelReading() }

        let rate = Self.sampleRate
        let maxSamples = Int(Self.maxPiece * rate)
        let rangeStart: Double = {
            guard let s = timeRange?.start.seconds, s.isFinite else { return 0 }
            return s
        }()
        let duration: Double = {
            guard let d = timeRange?.duration.seconds, d.isFinite else { return source.duration }
            return d
        }()
        var pending: [Float] = []
        var pieceStart = rangeStart
        var words: [TranscriptWord] = []

        func recognisePending(upTo count: Int) async throws {
            let piece = Array(pending[..<count])
            pending.removeFirst(count)
            let found = try await SpeechAccess.recognise(piece, sampleRate: rate, with: recognizer)
            words += Transcript.offset(found, by: pieceStart)
            pieceStart += Double(count) / rate
            progress(min(0.98, (pieceStart - rangeStart) / max(duration, 0.1)))
        }

        while true {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { break }
            if let block = CMSampleBufferGetDataBuffer(sample), CMBlockBufferGetDataLength(block) >= MemoryLayout<Float>.size {
                let length = CMBlockBufferGetDataLength(block)
                var floats = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
                floats.withUnsafeMutableBytes { raw in
                    _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count, destination: raw.baseAddress!)
                }
                pending += floats
            }
            if pending.count >= maxSamples {
                let cut = Transcript.quietestPoint(in: pending, lower: Int(Self.minPiece * rate), upper: maxSamples,
                                                   window: Int(rate / 10))
                try await recognisePending(upTo: max(1, cut))
            }
        }
        if reader.status == .failed {
            throw ToolFailure("Couldn't read “\(input.lastPathComponent)”: \(reader.error?.localizedDescription ?? "unknown error").",
                              suggestion: "The file may be damaged or use a format macOS can't decode.")
        }
        if pending.count > Int(rate / 5) { try await recognisePending(upTo: pending.count) }
        return words
    }
}

/// Permission, language and the on-device check for Apple's speech recogniser, plus recognising
/// one piece of audio.
enum SpeechAccess {
    static let usageKey = "NSSpeechRecognitionUsageDescription"

    /// A recogniser for `language` (empty = the Mac's language) that runs on this Mac, or a
    /// plain-English failure saying what to do.
    static func recognizer(language: String) async throws -> SFSpeechRecognizer {
        // macOS stops any process that asks for speech recognition without saying why in its
        // Info.plist, so check first (the command-line tool and test runners have no such key).
        guard Bundle.main.object(forInfoDictionaryKey: usageKey) != nil else {
            throw ToolFailure("Transcribe needs to run in the FileCaddy app.",
                              suggestion: "macOS only lets apps that ask for permission use speech recognition. Open FileCaddy and use Transcribe there.")
        }
        try await authorize()

        let requested = language.trimmingCharacters(in: .whitespaces)
        let locale = requested.isEmpty ? Locale.current : Locale(identifier: requested.replacingOccurrences(of: "_", with: "-"))
        let name = Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
        guard let recognizer = SFSpeechRecognizer(locale: locale) else {
            let examples = SFSpeechRecognizer.supportedLocales().map(\.identifier).sorted().prefix(12).joined(separator: ", ")
            throw ToolFailure(requested.isEmpty
                              ? "Transcribe can't recognise this Mac's language (\(name)) yet."
                              : "Transcribe can't recognise “\(requested)”.",
                              suggestion: "Choose a language code such as \(examples).")
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw ToolFailure("The \(name) speech model isn't on this Mac yet.",
                              suggestion: "Open System Settings › Keyboard, turn on Dictation and add \(name) under Languages. macOS downloads the model once; then try again. Your audio never leaves this Mac.")
        }
        guard recognizer.isAvailable else {
            throw ToolFailure("Speech recognition isn't available right now.", suggestion: "Try again in a moment.")
        }
        // Callbacks arrive on this queue, not the main thread (which a CLI or busy UI may not service).
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        recognizer.queue = queue
        return recognizer
    }

    static func authorize() async throws {
        var status = SFSpeechRecognizer.authorizationStatus()
        if status == .notDetermined {
            status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
        }
        switch status {
        case .authorized:
            return
        case .denied:
            throw ToolFailure("FileCaddy isn't allowed to use speech recognition.",
                              suggestion: "Turn it on in System Settings › Privacy & Security › Speech Recognition, then try again.")
        case .restricted:
            throw ToolFailure("Speech recognition is turned off on this Mac.",
                              suggestion: "It may be restricted by Screen Time or by your organisation.")
        default:
            throw ToolFailure("FileCaddy couldn't get permission to use speech recognition.",
                              suggestion: "Check System Settings › Privacy & Security › Speech Recognition.")
        }
    }

    /// Resumes a continuation exactly once, whichever of the recogniser, cancellation or the
    /// watchdog gets there first.
    final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<[TranscriptWord], Error>?
        var task: SFSpeechRecognitionTask?
        var watchdog: Task<Void, Never>?

        func set(_ c: CheckedContinuation<[TranscriptWord], Error>) { lock.lock(); continuation = c; lock.unlock() }

        func finish(_ result: Result<[TranscriptWord], Error>) {
            lock.lock()
            let c = continuation
            continuation = nil
            lock.unlock()
            watchdog?.cancel()
            c?.resume(with: result)
        }
    }

    /// Recognises one piece of 16 kHz mono audio; times are from the start of the piece.
    static func recognise(_ samples: [Float], sampleRate: Double, with recognizer: SFSpeechRecognizer) async throws -> [TranscriptWord] {
        guard !samples.isEmpty else { return [] }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false) else {
            throw ToolFailure("Couldn't prepare the audio for speech recognition.")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.taskHint = .dictation

        let once = Once()
        let watchdogSeconds = max(60, Double(samples.count) / sampleRate * 3)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[TranscriptWord], Error>) in
                once.set(continuation)
                once.task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.isFinal {
                        let words = result.bestTranscription.segments.map {
                            TranscriptWord(text: $0.substring, start: $0.timestamp, duration: $0.duration)
                        }
                        once.finish(.success(words))
                    } else if let error {
                        once.finish(SpeechAccess.isNoSpeech(error) ? .success([]) : .failure(SpeechAccess.failure(error)))
                    }
                }
                let piece = Int(sampleRate)
                var offset = 0
                while offset < samples.count {
                    let n = min(piece, samples.count - offset)
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { break }
                    buffer.frameLength = AVAudioFrameCount(n)
                    samples.withUnsafeBufferPointer { src in
                        buffer.floatChannelData![0].update(from: src.baseAddress! + offset, count: n)
                    }
                    request.append(buffer)
                    offset += n
                }
                request.endAudio()
                once.watchdog = Task {
                    guard (try? await Task.sleep(nanoseconds: UInt64(watchdogSeconds * 1_000_000_000))) != nil else { return }
                    once.task?.cancel()
                    once.finish(.failure(ToolFailure("Speech recognition stopped responding.",
                                                     suggestion: "Try again; if it keeps happening, restart your Mac.")))
                }
            }
        } onCancel: {
            once.task?.cancel()
            once.finish(.failure(CancellationError()))
        }
    }

    /// "No speech detected" just means a quiet piece.
    static func isNoSpeech(_ error: Error) -> Bool {
        let ns = error as NSError
        return (ns.domain == "kAFAssistantErrorDomain" && (ns.code == 1110 || ns.code == 203))
            || ns.localizedDescription.localizedCaseInsensitiveContains("no speech")
    }

    static func failure(_ error: Error) -> ToolFailure {
        let ns = error as NSError
        return ToolFailure("Speech recognition stopped: \(ns.localizedDescription)",
                           suggestion: "Check the language is right and the recording has clear speech, then try again.")
    }
}
