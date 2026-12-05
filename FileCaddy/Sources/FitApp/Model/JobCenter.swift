import FitCore
import FitTools
import Foundation
import Observation

/// One file (or, for combine tools, one group of files) in a running job, as the UI shows it.
public struct JobItemState: Identifiable, Sendable {
    public enum Status: Sendable {
        case queued
        case running(Double)
        case done(ItemReport)
        case skipped(String)
        case failed(ToolFailure)
        case cancelled
    }

    public let id: Int
    public let inputs: [URL]
    public var status: Status
    /// What a running item is doing, when its tool says ("Getting the downloader…").
    public var statusText: String?

    /// "standup.mov", or "3 files" for a combine item.
    public var title: String {
        inputs.count == 1 ? inputs[0].lastPathComponent : "\(inputs.count) files"
    }

    public var isFinished: Bool {
        switch status {
        case .queued, .running: return false
        default: return true
        }
    }

    public var progress: Double {
        switch status {
        case .queued: return 0
        case .running(let f): return f
        default: return 1
        }
    }
}

/// One run of a tool over a batch of files. Lives on after it finishes so the results stay visible.
@MainActor
@Observable
public final class JobSession: Identifiable {
    public let id = UUID()
    public let tool: ToolDescriptor
    public private(set) var items: [JobItemState]
    public let startedAt = Date()
    public private(set) var finishedAt: Date?
    public private(set) var summary: JobSummary?
    /// What the user chose, for the header ("Fit under Discord · 20 MB").
    public let settingsLabel: String?

    @ObservationIgnored private var task: Task<Void, Never>?

    init(tool: ToolDescriptor, items: [[URL]], settingsLabel: String?) {
        self.tool = tool
        self.items = items.enumerated().map { JobItemState(id: $0.offset, inputs: $0.element, status: .queued) }
        self.settingsLabel = settingsLabel
    }

    public var isRunning: Bool { finishedAt == nil }
    public var finishedCount: Int { items.filter(\.isFinished).count }

    public var overallProgress: Double {
        guard !items.isEmpty else { return 1 }
        return items.reduce(0) { $0 + $1.progress } / Double(items.count)
    }

    /// Bytes saved so far across finished items.
    public var savedBytes: Int64 {
        guard tool.reportsSavings else { return 0 }
        return items.reduce(Int64(0)) { total, item in
            if case .done(let r) = item.status, r.inputBytes > r.outputBytes, r.outputBytes > 0 {
                return total + (r.inputBytes - r.outputBytes)
            }
            return total
        }
    }

    /// Every file saved by this session, for "Show All in Finder".
    public var savedFiles: [URL] {
        items.flatMap { item -> [URL] in
            if case .done(let r) = item.status { return r.saved }
            return []
        }
    }

    public func cancel() { task?.cancel() }

    func start(_ stream: AsyncStream<JobEvent>, onFinish: @escaping @MainActor (JobSession) -> Void) {
        task = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                self.apply(event)
            }
            guard let self else { return }
            if self.finishedAt == nil {
                // Stream ended without a summary (cancelled): mark what never finished.
                for i in self.items.indices where !self.items[i].isFinished { self.items[i].status = .cancelled }
                self.summary = JobSummary(self.items.map(Self.outcome), reportsSavings: self.tool.reportsSavings)
                self.finishedAt = Date()
            }
            onFinish(self)
        }
    }

    private func apply(_ event: JobEvent) {
        switch event {
        case .started(let i):
            guard items.indices.contains(i) else { return }
            items[i].status = .running(0)
        case .progress(let i, let f):
            guard items.indices.contains(i), case .running = items[i].status else { return }
            // A bad value from a framework (NaN, infinity) would crash the percentage text.
            items[i].status = .running(f.isFinite ? min(max(f, 0), 1) : 0)
        case .status(let i, let text):
            guard items.indices.contains(i), case .running = items[i].status else { return }
            items[i].statusText = text
        case .finished(let i, let outcome):
            guard items.indices.contains(i) else { return }
            items[i].statusText = nil
            switch outcome {
            case .done(let r): items[i].status = .done(r)
            case .skipped(let reason): items[i].status = .skipped(reason)
            case .failed(let f): items[i].status = .failed(f)
            case .cancelled: items[i].status = .cancelled
            }
        case .allFinished(let s):
            summary = s
            finishedAt = Date()
        }
    }

    nonisolated static func outcome(_ item: JobItemState) -> ItemOutcome {
        switch item.status {
        case .done(let r): return .done(r)
        case .skipped(let s): return .skipped(reason: s)
        case .failed(let f): return .failed(f)
        case .queued, .running, .cancelled: return .cancelled
        }
    }
}

/// Starts jobs and keeps the app honest while they run: Mac kept awake, Dock progress,
/// a notification with the savings when a batch finishes.
@MainActor
@Observable
public final class JobCenter {
    public private(set) var sessions: [JobSession] = []
    private let system: SystemIntegration
    private let preferences: Preferences
    private let history: FileHistory

    init(system: SystemIntegration, preferences: Preferences, history: FileHistory) {
        self.system = system
        self.preferences = preferences
        self.history = history
    }

    /// Every item running or waiting right now, across sessions (for Home's "Running now").
    public var activeItems: [(session: JobSession, item: JobItemState)] {
        sessions.filter(\.isRunning).flatMap { s in s.items.filter { !$0.isFinished }.map { (s, $0) } }
    }

    public var isBusy: Bool { sessions.contains { $0.isRunning } }

    /// The most recent session for a tool (running or finished).
    public func latest(for toolID: String) -> JobSession? {
        sessions.first { $0.tool.id == toolID }
    }

    @discardableResult
    public func start(tool: AnyTool, inputs: [URL], options: Data, settingsLabel: String? = nil,
                      location: OutputLocation? = nil) -> JobSession {
        let session = JobSession(tool: tool.descriptor, items: JobRunner.items(for: tool.descriptor, inputs: inputs),
                                 settingsLabel: settingsLabel)
        sessions.insert(session, at: 0)
        if sessions.count > 20 { sessions.removeLast(sessions.count - 20) }

        // Watched Folders choose their own place for results.
        let stream = JobRunner().run(tool: tool, inputs: inputs, options: options,
                                     location: location ?? Self.location(for: inputs, tool: tool.descriptor, preferred: preferences.outputLocation))
        system.jobStarted()
        session.start(stream) { [weak self] finished in
            self?.finished(finished)
        }
        updateDock()
        observeProgress(session)
        return session
    }

    /// "Next to the original" makes no sense for a typed web address (its link file is in a
    /// temporary folder) or a downloaded video, so those results go to Downloads.
    static func location(for inputs: [URL], tool: ToolDescriptor? = nil, preferred: OutputLocation) -> OutputLocation {
        WebLinks.location(for: inputs, tool: tool, preferred: preferred)
    }

    public func clearFinished() {
        sessions.removeAll { !$0.isRunning }
    }

    private func finished(_ session: JobSession) {
        system.jobEnded()
        updateDock()
        history.record(session)
        guard let summary = session.summary else { return }
        if preferences.notifyWhenDone {
            system.notify(title: "\(session.tool.name): \(summary.headline)",
                          body: Self.notificationBody(session: session, summary: summary),
                          reveal: session.savedFiles)
        }
        if preferences.revealWhenDone, !session.savedFiles.isEmpty {
            system.reveal(session.savedFiles)
        }
    }

    static func notificationBody(session: JobSession, summary: JobSummary) -> String {
        var parts: [String] = []
        if summary.done > 0 && session.savedBytes > 0 { parts.append("Saved \(ByteSize.format(session.savedBytes)).") }
        if summary.failed > 0 { parts.append("\(summary.failed) couldn't be processed. Click to see why.") }
        else if summary.skipped > 0 { parts.append("\(summary.skipped) skipped. Click to see why.") }
        return parts.isEmpty ? "Click to show the results." : parts.joined(separator: " ")
    }

    /// Re-renders the Dock tile while any session runs (Observation tracking re-arms itself).
    private func observeProgress(_ session: JobSession) {
        withObservationTracking {
            _ = session.overallProgress
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateDock()
                if session.isRunning { self.observeProgress(session) }
            }
        }
    }

    private func updateDock() {
        let running = sessions.filter { $0.isRunning }
        if running.isEmpty {
            system.setDockProgress(nil)
        } else {
            let total = running.reduce(0.0) { $0 + $1.overallProgress } / Double(running.count)
            system.setDockProgress(total)
        }
    }
}
