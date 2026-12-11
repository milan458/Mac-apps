import Foundation

// MARK: - Results

public struct ItemReport: Sendable {
    public let inputs: [URL]
    public let inputBytes: Int64
    public let saved: [URL]
    public let outputBytes: Int64
    public let notes: [String]
    public let text: String?
    public let detail: String?

    /// "58.2 MB → 12.1 MB (−79%)", or the output size alone when a size comparison means nothing.
    public var sizeSummary: String {
        if inputBytes > 0 && outputBytes > 0 { return ByteSize.change(from: inputBytes, to: outputBytes) }
        return ByteSize.format(outputBytes)
    }
}

public enum ItemOutcome: Sendable {
    case done(ItemReport)
    case skipped(reason: String)
    case failed(ToolFailure)
    case cancelled

    public var isDone: Bool { if case .done = self { return true }; return false }
}

public struct JobSummary: Sendable {
    public let done: Int
    public let skipped: Int
    public let failed: Int
    public let cancelled: Int
    /// Bytes in vs out over the items that produced files.
    public let inputBytes: Int64
    public let outputBytes: Int64
    /// False for tools that don't make files smaller on purpose; the headline then leaves out "saved".
    public let reportsSavings: Bool

    public init(_ outcomes: [ItemOutcome], reportsSavings: Bool = true) {
        self.reportsSavings = reportsSavings
        var d = 0, s = 0, f = 0, c = 0
        var inB: Int64 = 0, outB: Int64 = 0
        for o in outcomes {
            switch o {
            case .done(let r):
                d += 1
                inB += r.inputBytes
                outB += r.outputBytes
            case .skipped: s += 1
            case .failed: f += 1
            case .cancelled: c += 1
            }
        }
        done = d; skipped = s; failed = f; cancelled = c
        inputBytes = inB; outputBytes = outB
    }

    /// "12 done, 1 skipped · saved 312 MB".
    public var headline: String {
        var parts = ["\(done) done"]
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if failed > 0 { parts.append("\(failed) failed") }
        if cancelled > 0 { parts.append("\(cancelled) cancelled") }
        var line = parts.joined(separator: ", ")
        if reportsSavings && inputBytes > outputBytes && outputBytes > 0 {
            line += " · saved \(ByteSize.format(inputBytes - outputBytes))"
        }
        return line
    }
}

public enum JobEvent: Sendable {
    case started(item: Int)
    case progress(item: Int, fraction: Double)
    /// What the item is doing right now, in a few words ("Getting the downloader…").
    case status(item: Int, text: String)
    case finished(item: Int, outcome: ItemOutcome)
    case allFinished(JobSummary)
}

// MARK: - Runner

/// The shared job pipeline every tool runs through. It provides, for every tool:
/// parallel workers, per-item status, cancellation, carrying on past failures,
/// output verification, the "never larger" rule and collision-safe saving.
public struct JobRunner: Sendable {
    public init() {}

    /// How the inputs split into items for this tool.
    public static func items(for tool: ToolDescriptor, inputs: [URL]) -> [[URL]] {
        switch tool.mode {
        case .eachFile: return inputs.map { [$0] }
        case .combine: return inputs.isEmpty ? [] : [inputs]
        }
    }

    /// Runs `tool` over `inputs`. Cancelling the consuming task (or dropping the stream) cancels all work.
    public func run(tool: AnyTool, inputs: [URL], options: Data? = nil,
                    location: OutputLocation = .nextToOriginal, maxParallel: Int? = nil) -> AsyncStream<JobEvent> {
        let items = Self.items(for: tool.descriptor, inputs: inputs)
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let limit = max(1, maxParallel ?? tool.descriptor.maxParallel ?? cores)

        return AsyncStream { continuation in
            let task = Task {
                let finalizer = OutputFinalizer(location: location)
                var outcomes = [ItemOutcome](repeating: .cancelled, count: items.count)
                await withTaskGroup(of: (Int, ItemOutcome).self) { group in
                    var next = 0
                    while next < items.count && next < limit {
                        let i = next
                        group.addTask { (i, await Self.runItem(i, inputs: items[i], tool: tool, options: options, finalizer: finalizer, events: continuation)) }
                        next += 1
                    }
                    while let result = await group.next() {
                        let (i, outcome) = result
                        outcomes[i] = outcome
                        continuation.yield(.finished(item: i, outcome: outcome))
                        if next < items.count {
                            let j = next
                            group.addTask { (j, await Self.runItem(j, inputs: items[j], tool: tool, options: options, finalizer: finalizer, events: continuation)) }
                            next += 1
                        }
                    }
                }
                continuation.yield(.allFinished(JobSummary(outcomes, reportsSavings: tool.descriptor.reportsSavings)))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Convenience: run and collect every outcome (CLI, tests, Shortcuts).
    public func runToCompletion(tool: AnyTool, inputs: [URL], options: Data? = nil,
                                location: OutputLocation = .nextToOriginal, maxParallel: Int? = nil,
                                onEvent: @Sendable (JobEvent) -> Void = { _ in }) async -> [ItemOutcome] {
        let count = Self.items(for: tool.descriptor, inputs: inputs).count
        var outcomes = [ItemOutcome](repeating: .cancelled, count: count)
        for await event in run(tool: tool, inputs: inputs, options: options, location: location, maxParallel: maxParallel) {
            onEvent(event)
            if case .finished(let i, let o) = event { outcomes[i] = o }
        }
        return outcomes
    }

    static func runItem(_ index: Int, inputs: [URL], tool: AnyTool, options: Data?,
                        finalizer: OutputFinalizer, events: AsyncStream<JobEvent>.Continuation) async -> ItemOutcome {
        if Task.isCancelled { return .cancelled }
        events.yield(.started(item: index))
        let fm = FileManager.default

        for url in inputs where !fm.isReadableFile(atPath: url.path) {
            return .failed(.unreadable(url))
        }
        for url in inputs where !tool.descriptor.accepts(url) {
            return .skipped(reason: "\(tool.descriptor.name) doesn't work on \(FileKind.of(url).title.lowercased()) files like “\(url.lastPathComponent)”.")
        }

        let work = fm.temporaryDirectory.appendingPathComponent("FileCaddy-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            return .failed(ToolFailure("Couldn't create a temporary folder.", suggestion: "Check your disk has free space."))
        }
        defer { try? fm.removeItem(at: work) }

        // A link file's few bytes say nothing about the result, so they don't count as the input's size.
        let measured = tool.descriptor.acceptsLinks ? inputs.filter { !WebLinks.isLinkFile($0) } : inputs
        let inputBytes = measured.reduce(Int64(0)) { $0 + ByteSize.of($1) }
        let throttle = ProgressThrottle()
        let product: ToolProduct
        do {
            product = try await tool.run(inputs: inputs, options: options, workDirectory: work, progress: { fraction in
                if let f = throttle.accept(fraction) { events.yield(.progress(item: index, fraction: f)) }
            }, status: { text in
                events.yield(.status(item: index, text: text))
            })
        } catch is CancellationError {
            return .cancelled
        } catch let skip as ToolSkip {
            return .skipped(reason: skip.reason)
        } catch {
            if Task.isCancelled { return .cancelled }
            return .failed(ToolFailure.from(error))
        }
        if Task.isCancelled { return .cancelled }

        // Check the output before calling the job done.
        if product.files.isEmpty && product.text == nil {
            return .failed(ToolFailure("\(tool.descriptor.name) finished but produced nothing.",
                                       suggestion: "This is a bug; please report it with the file if you can."))
        }
        var outputBytes: Int64 = 0
        for file in product.files {
            let size = ByteSize.ofItem(file.url)
            if size == 0 {
                return .failed(ToolFailure("The result for “\(inputs[0].lastPathComponent)” came out empty, so it wasn't saved.",
                                           suggestion: "Try a different preset; if it keeps happening the file may be damaged."))
            }
            outputBytes += size
        }

        // Never make a file worse.
        if tool.descriptor.outputMustBeSmaller && inputBytes > 0 && outputBytes >= inputBytes && product.files.count > 0 {
            return .skipped(reason: "Already optimised: the result wasn't smaller (\(ByteSize.format(inputBytes)) → \(ByteSize.format(outputBytes))), so your original is unchanged and nothing was saved.")
        }

        let saved: [URL]
        do {
            saved = try await finalizer.save(product.files, for: inputs)
        } catch {
            return .failed(ToolFailure.from(error))
        }
        events.yield(.progress(item: index, fraction: 1))
        return .done(ItemReport(inputs: inputs, inputBytes: inputBytes, saved: saved, outputBytes: outputBytes,
                                notes: product.notes, text: product.text, detail: product.detail))
    }
}

/// Drops progress updates smaller than 1% so the UI isn't flooded.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Double = -1

    func accept(_ fraction: Double) -> Double? {
        let f = min(max(fraction, 0), 1)
        lock.lock()
        defer { lock.unlock() }
        if f - last >= 0.01 || (f >= 1 && last < 1) {
            last = f
            return f
        }
        return nil
    }
}
