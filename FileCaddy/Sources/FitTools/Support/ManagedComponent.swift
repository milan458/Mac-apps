import Foundation
import FitCore
#if canImport(Darwin)
import Darwin
#endif

/// A helper program Download Video fetches on first use instead of bundling it, because sites
/// change weekly and so do these programs:
/// - **yt-dlp** (public domain, Unlicense): the official macOS build from yt-dlp's GitHub releases,
///   checked against the release's SHA2-256SUMS.
/// - **Deno** (MIT): the JavaScript runtime yt-dlp needs for YouTube, fetched only when the Mac has
///   neither Deno nor Node.js and a YouTube link is used (or yt-dlp asks for a runtime). The
///   official zip for this Mac's architecture, checked against the release's `<zip>.sha256sum`.
///
/// Each is kept in ~/Library/Application Support/FileCaddy/Components/<name>/. A week after the
/// last check it looks for a newer one in the background (keeping the old copy if that fails), and
/// right away when a download fails in a way a newer copy may fix.
public actor ManagedComponent {
    /// What is fetched and how it's described to people.
    public struct Kind: Sendable {
        /// The folder and file prefix: "yt-dlp", "deno".
        public let name: String
        /// The download's name in the checksum file.
        public let assetName: String
        /// For a zip: the program inside it. Nil when the download is the program.
        public let programInArchive: String?
        /// Shown while the first copy downloads.
        public let firstUseStatus: String
        /// "video downloader", "YouTube support": used in error messages.
        public let role: String
        /// "about 35 MB from yt-dlp's page on GitHub".
        public let source: String

        public init(name: String, assetName: String, programInArchive: String? = nil, firstUseStatus: String, role: String, source: String) {
            self.name = name
            self.assetName = assetName
            self.programInArchive = programInArchive
            self.firstUseStatus = firstUseStatus
            self.role = role
            self.source = source
        }

        public static let ytdlp = Kind(name: "yt-dlp", assetName: "yt-dlp_macos",
                                       firstUseStatus: "Getting the downloader (one-time, about 35 MB)…",
                                       role: "video downloader", source: "about 35 MB from yt-dlp's page on GitHub")

        /// Deno's zip for this Mac's processor.
        public static var deno: Kind {
            Kind(name: "deno", assetName: "deno-\(denoArchitecture)-apple-darwin.zip", programInArchive: "deno",
                 firstUseStatus: "Getting YouTube support (one-time, about 40 MB)…",
                 role: "YouTube support", source: "about 40 MB from Deno's page on GitHub")
        }

        static var denoArchitecture: String {
            #if arch(arm64)
            return "aarch64"
            #else
            return "x86_64"
            #endif
        }
    }

    public struct Configuration: Sendable {
        public var kind: Kind
        /// Where the program and its state live.
        public var directory: URL
        public var programURL: URL
        public var sumsURL: URL
        /// Check for a newer copy once the last check is this old.
        public var maxAge: TimeInterval
        /// Downloads `url` to the file `to`, reporting progress. Tests replace this.
        public var fetch: @Sendable (_ url: URL, _ to: URL, _ progress: @escaping ProgressSink) async throws -> Void
        public var now: @Sendable () -> Date

        public init(kind: Kind = .ytdlp, directory: URL, programURL: URL, sumsURL: URL, maxAge: TimeInterval = 7 * 86_400,
                    fetch: @escaping @Sendable (URL, URL, @escaping ProgressSink) async throws -> Void = ManagedComponent.download,
                    now: @escaping @Sendable () -> Date = { Date() }) {
            self.kind = kind
            self.directory = directory
            self.programURL = programURL
            self.sumsURL = sumsURL
            self.maxAge = maxAge
            self.fetch = fetch
            self.now = now
        }

        static var components: URL {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            return support.appendingPathComponent("FileCaddy/Components", isDirectory: true)
        }

        /// yt-dlp's latest release.
        public static var ytdlp: Configuration {
            let release = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
            return Configuration(kind: .ytdlp, directory: components.appendingPathComponent("yt-dlp", isDirectory: true),
                                 programURL: URL(string: release + "yt-dlp_macos")!,
                                 sumsURL: URL(string: release + "SHA2-256SUMS")!)
        }

        /// Deno's latest release; each zip has its own `.sha256sum` next to it.
        public static var deno: Configuration {
            let kind = Kind.deno
            let release = "https://github.com/denoland/deno/releases/latest/download/"
            return Configuration(kind: kind, directory: components.appendingPathComponent("deno", isDirectory: true),
                                 programURL: URL(string: release + kind.assetName)!,
                                 sumsURL: URL(string: release + kind.assetName + ".sha256sum")!)
        }
    }

    /// A ready-to-run copy.
    public struct Installed: Sendable, Equatable {
        public let executable: URL
        public let state: VideoDownload.ComponentState
    }

    public static let ytdlp = ManagedComponent(.ytdlp)
    public static let deno = ManagedComponent(.deno)

    public let configuration: Configuration
    private var running: Task<Installed, Error>?

    public init(_ configuration: Configuration) {
        self.configuration = configuration
    }

    public nonisolated var kind: Kind { configuration.kind }
    /// The program's own cache (yt-dlp keeps YouTube player code there), kept with the program.
    public nonisolated var cacheDirectory: URL { configuration.directory.appendingPathComponent("cache", isDirectory: true) }
    private var stateURL: URL { configuration.directory.appendingPathComponent("state.json") }

    /// The copy on disk, if there is a working one.
    public func current() -> Installed? {
        guard let data = try? Data(contentsOf: stateURL), let state = VideoDownload.ComponentState.decode(data) else { return nil }
        let program = configuration.directory.appendingPathComponent(state.file)
        guard FileManager.default.isExecutableFile(atPath: program.path) else { return nil }
        return Installed(executable: program, state: state)
    }

    /// A copy to run now. The first time, downloads it (saying so through `status`); when the
    /// copy is a week old, starts checking for a newer one in the background and returns the
    /// current one straight away.
    public func ready(progress: @escaping ProgressSink, status: @escaping StatusSink) async throws -> Installed {
        if let installed = current() {
            if installed.state.needsCheck(now: configuration.now(), maxAge: configuration.maxAge) {
                _ = update(progress: { _ in })
            }
            return installed
        }
        status(kind.firstUseStatus)
        return try await update(progress: progress).value
    }

    /// After a failure a newer copy may fix: waits for any check already running, else checks
    /// now. Returns the newer copy, or nil when `used` is still the latest.
    public func newer(than used: Installed) async throws -> Installed? {
        if let running { _ = try? await running.value }
        if let installed = current(), installed.state.sha256 != used.state.sha256 { return installed }
        let latest = try await update(progress: { _ in }).value
        return latest.state.sha256 == used.state.sha256 ? nil : latest
    }

    /// Starts (or joins) a check-and-download.
    private func update(progress: @escaping ProgressSink) -> Task<Installed, Error> {
        if let running { return running }
        let task = Task { () throws -> Installed in
            defer { self.running = nil }
            return try await self.install(progress: progress)
        }
        running = task
        return task
    }

    /// Reads the published checksum; downloads and checks the program only when it changed.
    private func install(progress: @escaping ProgressSink) async throws -> Installed {
        let fm = FileManager.default
        let dir = configuration.directory
        let kind = configuration.kind
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let previous = current()
        // Leftovers of a check that was cut short (the `filecaddy` command can exit mid-way).
        for item in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        where [".download-", ".sums-", ".unpack-"].contains(where: { item.lastPathComponent.hasPrefix($0) }) {
            try? fm.removeItem(at: item)
        }

        let sumsFile = dir.appendingPathComponent(".sums-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: sumsFile) }
        try await fetch(configuration.sumsURL, to: sumsFile, progress: { _ in })
        let sums = String(decoding: (try? Data(contentsOf: sumsFile)) ?? Data(), as: UTF8.self)
        guard let expected = VideoDownload.expectedSHA256(in: sums, for: kind.assetName) else {
            throw ToolFailure("Couldn't check FileCaddy's \(kind.role): its published checksum is missing.",
                              suggestion: "Try again later.")
        }
        let now = configuration.now()
        if let previous, previous.state.sha256 == expected {
            var state = previous.state
            state.checkedAt = now
            try write(state)
            return Installed(executable: previous.executable, state: state)
        }

        let partial = dir.appendingPathComponent(".download-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: partial) }
        try await fetch(configuration.programURL, to: partial, progress: progress)
        let actual = try FileHasher.hash(partial, algorithms: [.sha256])[.sha256]
        guard actual == expected else {
            throw ToolFailure("The \(kind.role) FileCaddy fetched didn't match its published checksum, so it wasn't used.",
                              suggestion: "Try again later. If it keeps happening, your network may be changing downloads.")
        }

        let name = "\(kind.name)-\(expected.prefix(12))"
        let program = dir.appendingPathComponent(name)
        try? fm.removeItem(at: program)
        if let inside = kind.programInArchive {
            try await Self.unpack(partial, program: inside, to: program, in: dir)
        } else {
            try fm.moveItem(at: partial, to: program)
        }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        #if canImport(Darwin)
        // Downloads FileCaddy makes itself aren't quarantined, but make sure Gatekeeper won't stop it.
        removexattr(program.path, "com.apple.quarantine", 0)
        #endif

        let version: String
        do {
            version = try await Self.version(of: program, kind: kind)
        } catch {
            try? fm.removeItem(at: program)
            throw error
        }
        let state = VideoDownload.ComponentState(version: version, sha256: expected, file: name, installedAt: now, checkedAt: now)
        try write(state)
        // Older copies are no longer needed.
        for item in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent.hasPrefix(kind.name + "-") && item.lastPathComponent != name {
            try? fm.removeItem(at: item)
        }
        return Installed(executable: program, state: state)
    }

    private func write(_ state: VideoDownload.ComponentState) throws {
        try state.encoded().write(to: stateURL, options: .atomic)
    }

    private func fetch(_ url: URL, to file: URL, progress: @escaping ProgressSink) async throws {
        do {
            try await configuration.fetch(url, file, progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as ToolFailure {
            throw failure
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw ToolFailure("Couldn't get FileCaddy's \(configuration.kind.role).",
                              suggestion: "Check your internet connection and try again. It's a one-time download of \(configuration.kind.source).")
        }
    }

    /// Takes `program` out of a zip (with macOS's own `ditto`) and moves it to `destination`.
    static func unpack(_ zip: URL, program: String, to destination: URL, in dir: URL) async throws {
        let fm = FileManager.default
        let folder = dir.appendingPathComponent(".unpack-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let result = try await ExternalProcess.run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", zip.path, folder.path], timeout: 300)
        let found = (fm.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .first { $0.lastPathComponent == program }
        guard result.succeeded, let found else {
            throw ToolFailure("Couldn't unpack FileCaddy's \(program) download.", suggestion: "Try again. \(result.messages.prefix(200))")
        }
        try fm.moveItem(at: found, to: destination)
    }

    /// "2026.11.30" (yt-dlp) or "2.9.8" (from "deno 2.9.8 (stable, …)"): also proves it runs on this Mac.
    static func version(of program: URL, kind: Kind) async throws -> String {
        let result = try await ExternalProcess.run(program, ["--version"], collectOutput: true, timeout: 120)
        let text = String(decoding: result.stdout, as: UTF8.self)
        guard result.succeeded, let version = VideoDownload.versionNumber(fromOutput: text, program: kind.name) else {
            throw ToolFailure("FileCaddy's \(kind.role) didn't start on this Mac.",
                              suggestion: "Try again. If it keeps happening, please tell us: \(result.messages.prefix(200))")
        }
        return version
    }

    // MARK: Downloading

    /// Downloads with URLSession, reporting progress, and stops when the task is cancelled.
    public static let download: @Sendable (URL, URL, @escaping ProgressSink) async throws -> Void = { url, destination, progress in
        let delegate = DownloadDelegate(destination: destination, progress: progress)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 30 * 60
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                delegate.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }
}

/// URLSession's callbacks for one download: moves the file into place and resumes the waiting task.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let destination: URL
    let progress: ProgressSink
    var continuation: CheckedContinuation<Void, Error>?
    private var problem: Error?

    init(destination: URL, progress: @escaping ProgressSink) {
        self.destination = destination
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            problem = ToolFailure("GitHub answered with HTTP \(http.statusCode) when FileCaddy asked for \(destination.lastPathComponent).",
                                  suggestion: "Try again later.")
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            problem = error
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let c = continuation
        continuation = nil
        if let error = error ?? problem {
            if (error as? URLError)?.code == .cancelled { c?.resume(throwing: CancellationError()) } else { c?.resume(throwing: error) }
        } else {
            c?.resume()
        }
    }
}
