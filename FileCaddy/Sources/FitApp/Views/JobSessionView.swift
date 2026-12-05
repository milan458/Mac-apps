import AppKit
import FitCore
import SwiftUI

/// A batch on the stage: the file being worked on with one clear progress bar, then the result
/// with its size and what to do next. Skipped and failed files always say why.
struct JobStage: View {
    let session: JobSession
    let onClear: () -> Void

    private var current: JobItemState? {
        session.items.first { if case .running = $0.status { return true }; return false }
            ?? session.items.first { !$0.isFinished }
            ?? session.items.first { if case .done = $0.status { return true }; return false }
            ?? session.items.first
    }

    private var resultText: String {
        session.items.compactMap { item -> String? in
            if case .done(let r) = item.status { return r.text }
            return nil
        }.joined(separator: "\n\n")
    }

    private var imageURL: URL? {
        if !session.isRunning, let made = session.savedFiles.first, FileManager.default.fileExists(atPath: made.path) { return made }
        return current?.inputs.first
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if !session.isRunning && session.savedFiles.isEmpty && !resultText.isEmpty {
                StageLight()
                ScrollView {
                    Text(resultText)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 22)
                        .padding(.top, 64)
                        .padding(.bottom, 160)
                }
            } else {
                StageBackground(url: imageURL)
            }
            Group {
                if session.isRunning { running } else { finished }
            }
            .stagePanel()
            .padding(14)
        }
    }

    // MARK: Running

    private var running: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.settingsLabel.map { "\(session.tool.name), \($0.plainText)" } ?? session.tool.name)
                        .font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(current?.statusText ?? (session.items.count == 1
                         ? (current?.title ?? "")
                         : "\(session.finishedCount) of \(session.items.count) finished"))
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 12)
                Text("\(Int((session.overallProgress * 100).rounded()))%")
                    .font(.system(size: 46, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(Theme.stageGreen).frame(width: max(10, geo.size.width * session.overallProgress))
                }
            }
            .frame(height: 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Batch progress")
            .accessibilityValue("\(Int((session.overallProgress * 100).rounded())) percent")
            HStack {
                Text("You can close this window. It keeps working.")
                Spacer()
                Button(session.items.count == 1 ? "Cancel" : "Cancel All") { session.cancel() }
                    .buttonStyle(StageButtonStyle())
            }
        }
    }

    // MARK: Finished

    private var report: ItemReport? {
        guard session.items.count == 1, case .done(let r) = session.items[0].status else { return nil }
        return r
    }

    private var problem: (title: String, reason: String)? {
        guard session.items.count == 1 else { return nil }
        switch session.items[0].status {
        case .skipped(let reason): return ("Skipped", reason)
        case .failed(let failure): return ("Couldn't finish this file", failure.description)
        case .cancelled: return ("Cancelled", "Nothing was saved for this file.")
        default: return nil
        }
    }

    private var title: String {
        if let problem { return problem.title }
        if session.items.count == 1 { return session.settingsLabel.map { "Done, \($0.plainText)" } ?? "Done" }
        return session.summary.map { "Finished: \($0.headline.components(separatedBy: " · ").first ?? "")" } ?? "Finished"
    }

    private var detail: String {
        if let problem { return problem.reason.plainText }
        if let r = report {
            if session.tool.reportsSavings, r.inputBytes > 0, r.outputBytes > 0, r.outputBytes < r.inputBytes {
                let pct = Int((1 - Double(r.outputBytes) / Double(r.inputBytes)) * 100)
                return "Was \(ByteSize.format(r.inputBytes)). It is now \(pct)% smaller."
            }
            return ([r.detail].compactMap { $0 } + r.notes).first?.plainText ?? r.saved.first?.lastPathComponent ?? ""
        }
        return session.savedBytes > 0 ? "Saved \(ByteSize.format(session.savedBytes)) in total." : session.tool.name
    }

    /// Green for a clean finish, amber when something was skipped, red when something failed.
    private var mark: (symbol: String, color: Color) {
        let s = session.summary
        if (s?.failed ?? 0) > 0 { return ("exclamationmark.triangle.fill", Color(hex: 0xFF8A80)) }
        if (s?.done ?? 0) == 0 { return ("minus.circle.fill", Color(hex: 0xFFC864)) }
        return ("checkmark", Theme.stageGreen)
    }

    private var bigNumber: String? {
        if let r = report { return r.outputBytes > 0 ? ByteSize.format(r.outputBytes) : nil }
        return session.savedBytes > 0 ? ByteSize.format(session.savedBytes) : nil
    }

    private var finished: some View {
        let saved = session.savedFiles
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Image(systemName: mark.symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(mark.color)
                            .accessibilityHidden(true)
                        Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    }
                    Text(detail).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if let bigNumber { BigNumber(text: bigNumber, size: 46).layoutPriority(1) }
            }
            HStack(spacing: 8) {
                if !saved.isEmpty {
                    Button(saved.count == 1 ? "Show in Finder" : "Show All in Finder") { NSWorkspace.shared.activateFileViewerSelecting(saved) }
                        .buttonStyle(StageButtonStyle(primary: true))
                }
                if saved.count == 1, let url = saved.first {
                    Button("Open") { NSWorkspace.shared.open(url) }.buttonStyle(StageButtonStyle())
                    DragOut(url: url)
                }
                if !resultText.isEmpty {
                    Button("Copy Text") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(resultText, forType: .string)
                    }
                    .buttonStyle(StageButtonStyle(primary: saved.isEmpty))
                }
                Spacer(minLength: 0)
                Button("Clear", action: onClear).buttonStyle(StageButtonStyle())
            }
        }
    }
}

/// A handle for dragging a result straight into another app.
private struct DragOut: View {
    let url: URL

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "hand.draw")
            Text("Drag to another app").lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help("Drag the result into another app")
        .accessibilityLabel("Drag the result into another app")
    }
}

/// The batch's files, under the stage.
struct JobList: View {
    let session: JobSession
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Files in this batch").font(.system(size: 15, weight: .semibold))
                Spacer()
                if session.isRunning {
                    Text("\(session.finishedCount) of \(session.items.count) finished").foregroundStyle(.quiet).monospacedDigit()
                } else {
                    Button("Clear", action: onClear).buttonStyle(LinkButtonStyle())
                }
            }
            .padding(.horizontal, 6)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(session.items) { item in
                        JobItemRow(item: item)
                        if item.id != session.items.last?.id { Divider().padding(.horizontal, 14) }
                    }
                }
            }
            .frame(height: CGFloat(min(session.items.count, 3)) * 62)
            .pane()
        }
    }
}

struct JobItemRow: View {
    let item: JobItemState

    var body: some View {
        HStack(spacing: 12) {
            if let url = item.inputs.first {
                FileThumbnail(url: url, size: CGSize(width: 60, height: 40))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                detail
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(height: 61)
    }

    @ViewBuilder
    private var detail: some View {
        switch item.status {
        case .queued:
            Text("Waiting").foregroundStyle(.quiet)
        case .running:
            Text(item.statusText ?? "Working").foregroundStyle(.quiet).lineLimit(1)
        case .done(let report):
            let saved = report.saved.isEmpty ? nil : (report.saved.count == 1 ? "Saved as \(report.saved[0].lastPathComponent)" : "Saved \(report.saved.count) files")
            let text = ([saved, report.detail].compactMap { $0 } + report.notes).joined(separator: ". ").plainText
            Text(text.isEmpty ? "Done" : text).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle).help(text)
        case .skipped(let reason):
            Text(reason.plainText).foregroundStyle(.quiet).lineLimit(1).help(reason.plainText)
        case .failed(let failure):
            Text(failure.description).foregroundStyle(.red).lineLimit(1).help(failure.description)
        case .cancelled:
            Text("Nothing was saved for this file.").foregroundStyle(.quiet)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch item.status {
        case .queued:
            Text(ByteSize.format(item.inputs.reduce(0) { $0 + ByteSize.of($1) })).foregroundStyle(.quiet).monospacedDigit()
        case .running(let fraction):
            Text("\(Int((fraction * 100).rounded()))%").fontWeight(.semibold).monospacedDigit()
        case .done(let report):
            HStack(spacing: 8) {
                if report.inputBytes > 0 && report.outputBytes > 0 {
                    Text("\(ByteSize.format(report.inputBytes)) to \(ByteSize.format(report.outputBytes))")
                        .fontWeight(.semibold).monospacedDigit()
                    SavingsBadge(before: report.inputBytes, after: report.outputBytes)
                } else if report.outputBytes > 0 {
                    Text(ByteSize.format(report.outputBytes)).fontWeight(.semibold).monospacedDigit()
                }
                if let url = report.saved.first {
                    Menu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(report.saved) }
                        Button("Open") { NSWorkspace.shared.open(url) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Actions for \(item.title)")
                }
            }
            .fixedSize()
            .onDrag { report.saved.first.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
        case .skipped:
            StatusPill(text: "Skipped", systemImage: "minus", tint: .secondary)
        case .failed:
            StatusPill(text: "Failed", systemImage: "exclamationmark", tint: .red)
        case .cancelled:
            StatusPill(text: "Cancelled", systemImage: "xmark", tint: .secondary)
        }
    }
}
