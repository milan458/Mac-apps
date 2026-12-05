import Foundation
import FitCore

/// Runs a helper program (Download Video's yt-dlp) and reads its output line by line as it
/// arrives, so progress shows live. Cancelling the task stops the program. Nothing it prints
/// reaches FileCaddy's own stdout (the MCP server uses that).
enum ExternalProcess {
    struct Result: Sendable {
        let status: Int32
        /// Ended by a signal (crashed or was killed) rather than exiting.
        let signalled: Bool
        /// All of stdout when `collectOutput` was set, else empty.
        let stdout: Data
        /// The end of stderr (the last 256 KB is plenty for error messages).
        let stderr: String
        /// The last lines of stdout, for error messages when stderr says nothing.
        let stdoutTail: String

        var succeeded: Bool { status == 0 && !signalled }
        /// Everything useful for explaining a failure.
        var messages: String { stderr.isEmpty ? stdoutTail : stderr + "\n" + stdoutTail }
    }

    /// Runs `executable` and waits for it. `onLine` sees every line of stdout and stderr (split at
    /// newlines and carriage returns). `timeout` stops a program that hangs.
    static func run(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
                    directory: URL? = nil, collectOutput: Bool = false, timeout: TimeInterval? = nil,
                    onLine: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Result {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }
        let stdout = Pipe(), stderr = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = stderr

        let out = OutputCollector(keepAll: collectOutput, limit: 256 * 1024, onLine: onLine)
        let err = OutputCollector(keepAll: false, limit: 256 * 1024, onLine: onLine)
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { out.feed(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { err.feed(data) }
        }

        try Task.checkCancellation()
        let watchdog = timeout.map { seconds in
            Task {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if process.isRunning { process.terminate() }
            }
        }
        defer { watchdog?.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in continuation.resume() }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: ToolFailure("Couldn't start \(executable.lastPathComponent).",
                                                              suggestion: error.localizedDescription))
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }

        // Whatever is still in the pipes once the program has ended.
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        if let rest = try? stdout.fileHandleForReading.readToEnd() { out.feed(rest) }
        if let rest = try? stderr.fileHandleForReading.readToEnd() { err.feed(rest) }
        out.finish()
        err.finish()
        try Task.checkCancellation()

        return Result(status: process.terminationStatus, signalled: process.terminationReason == .uncaughtSignal,
                      stdout: out.data, stderr: err.text, stdoutTail: out.tail)
    }
}

/// Collects one output stream, splitting it into lines for `onLine`. Fed from the pipe's reader
/// thread and from the final drain, so it locks.
final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let keepAll: Bool
    private let limit: Int
    private let onLine: @Sendable (String) -> Void
    private var all = Data()
    private var pending = Data()
    private var recent: [String] = []

    init(keepAll: Bool, limit: Int, onLine: @escaping @Sendable (String) -> Void) {
        self.keepAll = keepAll
        self.limit = limit
        self.onLine = onLine
    }

    func feed(_ data: Data) {
        guard !data.isEmpty else { return }
        var lines: [String] = []
        lock.lock()
        all.append(data)
        if !keepAll && all.count > limit { all.removeFirst(all.count - limit) }
        pending.append(data)
        while let i = pending.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let line = String(decoding: pending[pending.startIndex..<i], as: UTF8.self)
            pending.removeSubrange(pending.startIndex...i)
            if !line.isEmpty { lines.append(line) }
        }
        recent += lines.map { $0.count > 2000 ? String($0.prefix(2000)) + "…" : $0 }
        if recent.count > 40 { recent.removeFirst(recent.count - 40) }
        lock.unlock()
        lines.forEach(onLine)
    }

    func finish() {
        lock.lock()
        let last = pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
        pending.removeAll()
        if let last { recent.append(last.count > 2000 ? String(last.prefix(2000)) + "…" : last) }
        lock.unlock()
        if let last { onLine(last) }
    }

    var data: Data {
        lock.lock(); defer { lock.unlock() }
        return keepAll ? all : Data()
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: all, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var tail: String {
        lock.lock(); defer { lock.unlock() }
        return recent.suffix(20).joined(separator: "\n")
    }
}
