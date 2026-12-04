import CoreGraphics
import Foundation
import FitCore

/// Runs Compress PDF's PDFKit work in the bundled `filecaddy` helper instead of in the app.
///
/// Since macOS 27, freeing a PDFDocument that was written with `optimizeImagesForScreenOption`
/// can crash inside CoreGraphics (an over-released colour space) on some image-heavy PDFs. By
/// then the file is already written and correct, so the helper checks it and exits without
/// freeing anything: the crash never happens. If Apple's code dies some other way, only the
/// helper goes, and the job ends with a clear message instead of the app quitting. Each run's
/// memory is also handed back when the helper exits.
public enum PDFEngineProcess {
    /// The helper's internal command. Not listed in `filecaddy --help`.
    public static let command = "_pdf-engine"
    /// Set in the helper's environment so it does the work itself rather than starting another.
    static let childVariable = "FILECADDY_PDF_ENGINE_CHILD"
    /// Tests point this at a built `filecaddy` to exercise the helper path.
    static let overrideVariable = "FILECADDY_PDF_HELPER"

    /// The helper to run, or nil to work in this process (tests, the helper itself).
    static var helperURL: URL? {
        let env = ProcessInfo.processInfo.environment
        if env[childVariable] != nil { return nil }
        let fm = FileManager.default
        if let path = env[overrideVariable] {
            return fm.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        let bundle = Bundle.main
        if bundle.bundleURL.pathExtension == "app" {
            let helper = bundle.bundleURL.appendingPathComponent("Contents/Helpers/filecaddy")
            return fm.isExecutableFile(atPath: helper.path) ? helper : nil
        }
        // The `filecaddy` command itself (Terminal, AI apps): run the work in a copy of itself.
        let exe = (bundle.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        return exe.lastPathComponent == "filecaddy" && fm.isExecutableFile(atPath: exe.path) ? exe : nil
    }

    enum Outcome {
        case done
        /// The helper declined to run (FileCaddy not activated as far as it can tell).
        case declined
    }

    /// Runs `_pdf-engine <arguments>` in the helper. The password goes over stdin, never argv.
    static func run(_ helper: URL, _ arguments: [String], password: String?, input: URL,
                    progress: @escaping ProgressSink) async throws -> Outcome {
        let process = Process()
        process.executableURL = helper
        process.arguments = [command] + arguments
        var env = ProcessInfo.processInfo.environment
        env[childVariable] = "1"
        process.environment = env

        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        // Written before launch: it sits in the pipe, so there's never a write to a closed pipe.
        stdin.fileHandleForWriting.write(Data(((password ?? "") + "\n").utf8))
        try? stdin.fileHandleForWriting.close()

        let lines = LineBuffer()
        stdout.fileHandleForReading.readabilityHandler = { handle in
            for line in lines.feed(handle.availableData) {
                if line.hasPrefix("progress "), let f = Double(line.dropFirst(9)) { progress(f) }
            }
        }
        // Drained as it arrives so a chatty helper can't fill the pipe and stall.
        stderr.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }

        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in continuation.resume() }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: ToolFailure("Couldn't start FileCaddy's PDF helper.",
                                                              suggestion: "Reinstall FileCaddy from filecaddy.app."))
                    return
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }

        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        let rest = (try? stdout.fileHandleForReading.readToEnd()) ?? Data()
        _ = lines.feed(rest)
        _ = lines.flush()
        let all = lines.seen
        try Task.checkCancellation()

        let name = input.lastPathComponent
        if process.terminationReason == .uncaughtSignal {
            throw ToolFailure("Apple's PDF engine crashed while working on “\(name)”.",
                              suggestion: "Try another strength. The original wasn't changed.")
        }
        switch process.terminationStatus {
        case 0:
            guard all.contains("done") else {
                throw ToolFailure("FileCaddy's PDF helper stopped before finishing “\(name)”.")
            }
            return .done
        case 3:
            return .declined
        default:
            if let line = all.last(where: { $0.hasPrefix("failed ") }),
               let data = line.dropFirst(7).data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: String],
               let message = object["message"] {
                throw ToolFailure(message, suggestion: object["suggestion"])
            }
            throw ToolFailure("FileCaddy's PDF helper couldn't finish “\(name)” (code \(process.terminationStatus)).")
        }
    }

    // MARK: Helper side

    /// `filecaddy _pdf-engine compress <in> <out> <level>` or
    /// `filecaddy _pdf-engine rasterize <in> <out> <dpi> <quality>`; the password is stdin's first line.
    /// `emit` writes one line to the parent (the CLI passes stdout; FitTools never prints itself).
    /// Never returns: it exits without freeing the document (see the type's comment).
    public static func childMain(_ arguments: [String], emit: @escaping @Sendable (String) -> Void) -> Never {
        let password = readLine(strippingNewline: true).flatMap { $0.isEmpty ? nil : $0 }
        let progress: ProgressSink = { f in emit(String(format: "progress %.4f", f)) }
        var kept: AnyObject?
        do {
            guard arguments.count >= 4 else { throw ToolFailure("Bad PDF helper request.") }
            let input = URL(fileURLWithPath: arguments[1]), output = URL(fileURLWithPath: arguments[2])
            switch arguments[0] {
            case "compress":
                guard let level = PDFCompressionLevel(rawValue: arguments[3]) else { throw ToolFailure("Bad PDF helper request.") }
                kept = try PDFCompressionEngine.compressHere(input, level: level, password: password, to: output, progress: progress)
            case "rasterize":
                guard arguments.count >= 5, let dpi = Double(arguments[3]), let quality = Double(arguments[4]) else {
                    throw ToolFailure("Bad PDF helper request.")
                }
                kept = try PDFCompressionEngine.rasterizeAllHere(input, password: password, dpi: CGFloat(dpi), quality: quality,
                                                                 to: output, progress: progress)
            default:
                throw ToolFailure("Bad PDF helper request.")
            }
        } catch {
            let f = ToolFailure.from(error)
            var object = ["message": f.message]
            if let s = f.suggestion { object["suggestion"] = s }
            let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
            emit("failed " + String(decoding: data, as: UTF8.self))
            _exit(1)
        }
        emit("done")
        withExtendedLifetime(kept) { _exit(0) }
    }
}

/// Splits a byte stream into lines; safe to feed from the pipe's reader thread. Keeps every
/// line, since the live reader and the final drain each see only part of the output.
private final class LineBuffer: @unchecked Sendable {
    private var pending = Data()
    private var lines: [String] = []
    private let lock = NSLock()

    var seen: [String] {
        lock.lock(); defer { lock.unlock() }
        return lines
    }

    func feed(_ data: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        pending.append(data)
        var lines: [String] = []
        while let i = pending.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(String(decoding: pending[pending.startIndex..<i], as: UTF8.self))
            pending.removeSubrange(pending.startIndex...i)
        }
        self.lines += lines
        return lines
    }

    func flush() -> [String] {
        lock.lock(); defer { lock.unlock() }
        guard !pending.isEmpty else { return [] }
        let last = String(decoding: pending, as: UTF8.self)
        pending.removeAll()
        lines.append(last)
        return [last]
    }
}
