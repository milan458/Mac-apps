import FitCore
import FitTools
import Foundation
import SwiftUI
import Translation

/// An invisible view in the main window that lets Translate Subtitles use Apple's translation.
/// On macOS 15 a translation session only comes from SwiftUI's `.translationTask`, so tool runs
/// queue their text here and the window translates it. Being in the window also lets macOS show
/// its own prompt to download a language the first time it's needed.
struct TranslationHostView: View {
    var body: some View {
        if #available(macOS 15, *) {
            TranslationHostBody()
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

@available(macOS 15, *)
private struct TranslationHostBody: View {
    private var relay: TranslationRelay { TranslationRelay.shared }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .translationTask(relay.configuration) { session in
                await relay.serve(session)
            }
            .onAppear { relay.attach() }
            .onDisappear { relay.detach() }
    }
}

/// Hands translation work from tool runs to the window, one request at a time.
@available(macOS 15, *)
@MainActor
@Observable
final class TranslationRelay {
    static let shared = TranslationRelay()

    private struct Request {
        let id: UUID
        let texts: [String]
        let source: String
        let target: String
        let continuation: CheckedContinuation<[String], Error>
    }

    /// Changing this (or invalidating it) makes `.translationTask` hand over a new session.
    var configuration: TranslationSession.Configuration?

    @ObservationIgnored private var queue: [Request] = []
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var pair = ""
    @ObservationIgnored private var hosts = 0

    func attach() {
        hosts += 1
        TranslationHosting.translator = RelayTranslator(relay: self)
    }

    func detach() {
        hosts = max(0, hosts - 1)
        guard hosts == 0 else { return }
        TranslationHosting.translator = nil
        let waiting = queue
        queue.removeAll()
        busy = false
        for request in waiting { request.continuation.resume(throwing: TranslationMessages.windowClosed()) }
    }

    func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String], Error>) in
                guard hosts > 0 else {
                    continuation.resume(throwing: TranslationMessages.windowClosed())
                    return
                }
                queue.append(Request(id: id, texts: texts, source: source, target: target, continuation: continuation))
                startNext()
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        // The request being translated is first in the queue; it finishes on its own.
        guard let index = queue.firstIndex(where: { $0.id == id }), index > 0 || !busy else { return }
        queue.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    /// Asks SwiftUI for a session for the first request's languages.
    private func startNext() {
        guard !busy, let next = queue.first else { return }
        busy = true
        let wanted = "\(next.source)>\(next.target)"
        if wanted == pair, configuration != nil {
            configuration?.invalidate()
        } else {
            pair = wanted
            configuration = TranslationSession.Configuration(source: Locale.Language(identifier: next.source),
                                                             target: Locale.Language(identifier: next.target))
        }
    }

    /// Called by `.translationTask` with a session for the current languages.
    func serve(_ session: TranslationSession) async {
        guard busy, let request = queue.first else { return }
        let from = Locale.Language(identifier: request.source), to = Locale.Language(identifier: request.target)
        let result: Result<[String], Error>
        let status = await LanguageAvailability().status(from: from, to: to)
        if status == .unsupported {
            result = .failure(TranslationMessages.unsupported(request.source, request.target))
        } else {
            do {
                // Shows macOS's download prompt in the window when the languages aren't on this Mac yet.
                try await session.prepareTranslation()
                let requests = request.texts.enumerated().map {
                    TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset))
                }
                let responses = try await session.translations(from: requests)
                result = .success(TranslationMessages.ordered(responses.map { (id: $0.clientIdentifier, text: $0.targetText) },
                                                              fallback: request.texts))
            } catch {
                if status == .supported, !(error is CancellationError) {
                    result = .failure(TranslationMessages.notDownloaded(request.source, request.target))
                } else {
                    result = .failure(TranslationMessages.failure(error, source: request.source, target: request.target))
                }
            }
        }
        // detach() may have already answered it.
        if let index = queue.firstIndex(where: { $0.id == request.id }) {
            queue.remove(at: index).continuation.resume(with: result)
        }
        busy = false
        startNext()
    }
}

/// What Translate Subtitles calls while the window is open.
@available(macOS 15, *)
private struct RelayTranslator: SubtitleTranslating {
    let relay: TranslationRelay

    func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
        try await relay.translate(texts, from: source, to: target)
    }
}
