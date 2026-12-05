import Foundation
import FitCore
import NaturalLanguage
#if compiler(>=6.2)
import Translation
#endif

/// Translates batches of text with Apple's on-device Translation framework.
public protocol SubtitleTranslating: Sendable {
    /// One translation per text, in the same order. `source` and `target` are language
    /// identifiers ("en", "fr", "zh-Hans").
    func translate(_ texts: [String], from source: String, to target: String) async throws -> [String]
}

/// On macOS 15 Apple only hands translation sessions to SwiftUI views, so the app installs a
/// translator here that works through an invisible view in its window (FitApp's
/// TranslationHostView), which can also show Apple's prompt to download a language.
/// On macOS 26 a session can be made directly, so the CLI and AI apps can translate too.
public enum TranslationHosting {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var value: (any SubtitleTranslating)?
    }

    private static let box = Box()

    public static var translator: (any SubtitleTranslating)? {
        get { box.lock.lock(); defer { box.lock.unlock() }; return box.value }
        set { box.lock.lock(); box.value = newValue; box.lock.unlock() }
    }
}

/// The messages shared by the app's translator and the direct one.
public enum TranslationMessages {
    static let settingsPath = "System Settings › General › Language & Region › Translation Languages"

    public static func name(_ id: String) -> String {
        let listed = SubtitleTranslation.languageName(id)
        if listed != id { return listed }
        return Locale(identifier: "en_GB").localizedString(forIdentifier: id) ?? id
    }

    public static func notDownloaded(_ source: String, _ target: String) -> ToolFailure {
        ToolFailure("\(name(source)) to \(name(target)) translation isn't downloaded on this Mac.",
                    suggestion: "Download both languages in \(settingsPath), then try again.")
    }

    public static func unsupported(_ source: String, _ target: String) -> ToolFailure {
        ToolFailure("Apple's translation can't translate \(name(source)) into \(name(target)).",
                    suggestion: "Pick another language. The list is in \(settingsPath).")
    }

    public static func windowClosed() -> ToolFailure {
        ToolFailure("Translating stopped because FileCaddy's window closed.", suggestion: "Open the window and run it again.")
    }

    /// Any error from the Translation framework, in plain words.
    public static func failure(_ error: Error, source: String, target: String) -> Error {
        if error is CancellationError || error is ToolFailure { return error }
        return ToolFailure("Couldn't translate from \(name(source)) to \(name(target)): \(error.localizedDescription)",
                           suggestion: "Check both languages are downloaded in \(settingsPath), then try again.")
    }

    /// Responses put back in request order (their ids are the text's index); anything missing
    /// keeps its original text.
    public static func ordered(_ responses: [(id: String?, text: String)], fallback: [String]) -> [String] {
        var out = fallback
        for (i, response) in responses.enumerated() {
            let index = response.id.flatMap { Int($0) } ?? i
            if out.indices.contains(index) { out[index] = response.text }
        }
        return out
    }
}

#if compiler(>=6.2)
@available(macOS 26, *)
struct DirectTranslator: SubtitleTranslating {
    func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
        let from = Locale.Language(identifier: source), to = Locale.Language(identifier: target)
        switch await LanguageAvailability().status(from: from, to: to) {
        case .installed: break
        case .supported: throw TranslationMessages.notDownloaded(source, target)
        case .unsupported: throw TranslationMessages.unsupported(source, target)
        @unknown default: break
        }
        let session = TranslationSession(installedSource: from, target: to)
        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
        do {
            let responses = try await session.translations(from: requests)
            return TranslationMessages.ordered(responses.map { (id: $0.clientIdentifier, text: $0.targetText) }, fallback: texts)
        } catch {
            throw TranslationMessages.failure(error, source: source, target: target)
        }
    }
}
#endif

/// Translate SRT and WebVTT subtitles into another language on this Mac with Apple's
/// translation, keeping every time, cue id, position tag, style and note.
public struct TranslateSubtitlesTool: FileTool {
    public struct Options: ToolOptions {
        /// "auto" (work it out from the text) or a language ("en", "French").
        public var source: String = "auto"
        /// "system" (this Mac's language) or a language.
        public var target: String = "system"

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            func to(_ id: String) -> Options { var o = Options(); o.target = id; return o }
            return [
                ToolPreset("This Mac's language", detail: "", Options()),
                ToolPreset("English", detail: "", to("en")),
                ToolPreset("Spanish", detail: "", to("es")),
                ToolPreset("French", detail: "", to("fr")),
                ToolPreset("German", detail: "", to("de")),
            ]
        }
    }

    /// Texts per request, so progress moves on long films.
    static let batchSize = 80

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "translate-subtitles",
        name: "Translate Subtitles",
        summary: "Translate SRT and VTT subtitles on your Mac, keeping the timings.",
        categories: [.video],
        accepts: [.other],
        keywords: ["translate", "translation", "subtitles", "srt", "vtt", "captions", "language", "foreign film"],
        pickerRank: 74,
        maxParallel: 1
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let document = try SubtitleFiles.open(input, toolName: descriptor.name)
        let plan = SubtitleTranslation.plan(document)
        guard !plan.texts.isEmpty else {
            throw ToolSkip("“\(input.lastPathComponent)” has no words to translate.")
        }

        let target = try Self.targetLanguage(o.target)
        let source: String
        if o.source.trimmingCharacters(in: .whitespaces).lowercased() == "auto" || o.source.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let detected = Self.detectLanguage(plan.texts) else {
                throw ToolFailure("Couldn't tell what language “\(input.lastPathComponent)” is in.", suggestion: "Choose it under From.")
            }
            source = detected
        } else {
            guard let id = SubtitleTranslation.languageID(o.source) else {
                throw ToolFailure("“\(o.source)” isn't a language FileCaddy knows.", suggestion: "Use a name like French or a code like fr.")
            }
            source = id
        }
        if SubtitleTranslation.sameLanguage(source, target) {
            throw ToolSkip("“\(input.lastPathComponent)” is already in \(TranslationMessages.name(target)).")
        }

        let translator = try Self.translator()
        job.status("Translating \(TranslationMessages.name(source)) to \(TranslationMessages.name(target))…")
        var translated: [String] = []
        var start = 0
        while start < plan.texts.count {
            try Task.checkCancellation()
            let batch = Array(plan.texts[start..<min(start + Self.batchSize, plan.texts.count)])
            let result: [String]
            do {
                result = try await translator.translate(batch, from: source, to: target)
            } catch {
                throw TranslationMessages.failure(error, source: source, target: target)
            }
            translated += result.count == batch.count ? result : batch
            start += batch.count
            job.progress(0.95 * Double(start) / Double(plan.texts.count))
        }

        let output = job.output(named: SubtitleTranslation.outputName(for: input.lastPathComponent, target: target))
        try SubtitleFiles.write(SubtitleTranslation.apply(translated, to: plan).rendered(), to: output)
        var notes = ["\(TranslationMessages.name(source)) → \(TranslationMessages.name(target)) · \(document.cueCount) subtitle\(document.cueCount == 1 ? "" : "s")"]
        if plan.untouchedCount > 0 {
            notes.append("\(plan.untouchedCount) without words (music notes, numbers) kept as they were.")
        }
        return ToolProduct(file: output, notes: notes, detail: "Apple Translation · on this Mac")
    }

    static func targetLanguage(_ text: String) throws -> String {
        let s = text.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s.lowercased() == "system" {
            let preferred = Locale.preferredLanguages.first ?? "en"
            return SubtitleTranslation.languageID(preferred) ?? "en"
        }
        guard let id = SubtitleTranslation.languageID(s) else {
            throw ToolFailure("“\(text)” isn't a language FileCaddy knows.", suggestion: "Use a name like Spanish or a code like es.")
        }
        return id
    }

    /// The main language of the subtitles ("en", "zh-Hans"), from up to 300 of them.
    static func detectLanguage(_ texts: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(texts.prefix(300).joined(separator: "\n"))
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return language.rawValue
    }

    static func translator() throws -> any SubtitleTranslating {
        if let installed = TranslationHosting.translator { return installed }
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return DirectTranslator() }
        #endif
        if #available(macOS 15, *) {
            throw ToolFailure("On this version of macOS, Translate Subtitles needs FileCaddy's window open.",
                              suggestion: "Open FileCaddy and run it there. On macOS 26 or later the command line and AI apps can translate too.")
        }
        throw ToolFailure("Translating subtitles needs macOS 15 Sequoia or later, where Apple's translation is built in.",
                          suggestion: "Update macOS in System Settings › General › Software Update.")
    }
}
