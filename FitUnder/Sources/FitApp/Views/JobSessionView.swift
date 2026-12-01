import AppKit
import FitCore
import SwiftUI

/// A batch's live progress and results: before → after sizes, Show in Finder, Open, drag out;
/// Skipped and Failed rows always say why.
struct JobSessionView: View {
    let session: JobSession
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ProgressView(value: session.overallProgress)
                .progressViewStyle(.linear)
                .tint(session.isRunning ? Color.accentColor : Color.green)
                .accessibilityLabel("Batch progress")
            VStack(spacing: 2) {
                ForEach(session.items) { item in
                    JobItemRow(item: item)
                    if item.id != session.items.last?.id { Divider().padding(.leading, 12) }
                }
            }
            .padding(.vertical, 4)
            .background(.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            footer
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if session.isRunning {
                Text("\(session.finishedCount) of \(session.items.count) finished").font(.headline)
            } else if let summary = session.summary {
                Text("Finished: \(summary.headline)").font(.headline)
            }
            if let label = session.settingsLabel {
                Text(label).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if session.isRunning {
                Text("Mac kept awake").font(.caption).foregroundStyle(.secondary)
                Button("Cancel All") { session.cancel() }
            } else {
                Button("Clear", action: onClear)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        let saved = session.savedBytes
        let text = session.items.compactMap { item -> String? in
            if case .done(let r) = item.status { return r.text }
            return nil
        }.joined(separator: "\n\n")
        HStack(spacing: 10) {
            if saved > 0 {
                Text(session.isRunning ? "Saved \(ByteSize.format(saved)) so far" : "Saved \(ByteSize.format(saved))")
                    .font(.callout.weight(.medium))
            }
            if session.isRunning {
                Text("You can close this window; work continues in the background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !text.isEmpty {
                Button("Copy Text") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }
            if !session.savedFiles.isEmpty {
                Button("Show All in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(session.savedFiles)
                }
            }
        }
    }
}

struct JobItemRow: View {
    let item: JobItemState

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let url = item.inputs.first {
                FileThumbnail(url: url)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                detail
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var detail: some View {
        switch item.status {
        case .queued:
            Text("Waiting").font(.caption).foregroundStyle(.secondary)
        case .running:
            Text("Working…").font(.caption).foregroundStyle(.secondary)
        case .done(let report):
            let lines = ([report.detail] + report.notes.map { Optional($0) }).compactMap { $0 }
            let savedName = report.saved.count == 1 ? report.saved[0].lastPathComponent : "\(report.saved.count) files"
            Text((["→ \(savedName)"] + lines).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        case .skipped(let reason):
            Text(reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .failed(let failure):
            Text(failure.description).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        case .cancelled:
            Text("Cancelled. Nothing was saved for this file.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch item.status {
        case .queued:
            Text("Queued").font(.caption).foregroundStyle(.secondary)
        case .running(let fraction):
            HStack(spacing: 8) {
                ProgressView(value: fraction)
                    .frame(width: 160)
                    .accessibilityLabel("Progress")
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }
        case .done(let report):
            HStack(spacing: 8) {
                if report.inputBytes > 0 && report.outputBytes > 0 {
                    Text("\(ByteSize.format(report.inputBytes)) → \(ByteSize.format(report.outputBytes))")
                        .font(.callout.monospacedDigit())
                    SavingsBadge(before: report.inputBytes, after: report.outputBytes)
                } else if report.outputBytes > 0 {
                    Text(ByteSize.format(report.outputBytes)).font(.callout.monospacedDigit())
                }
                if let url = report.saved.first {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting(report.saved)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .help("Show in Finder")
                    .accessibilityLabel("Show in Finder")
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .help("Open")
                    .accessibilityLabel("Open")
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                        .help("Drag the result into another app")
                        .accessibilityLabel("Drag the result into another app")
                }
            }
        case .skipped:
            StatusPill(text: "Skipped", systemImage: "minus", tint: .secondary)
        case .failed:
            StatusPill(text: "Failed", systemImage: "exclamationmark", tint: .red)
        case .cancelled:
            StatusPill(text: "Cancelled", systemImage: "xmark", tint: .secondary)
        }
    }
}
