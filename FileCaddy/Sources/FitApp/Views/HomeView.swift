import FitCore
import FitTools
import SwiftUI

/// Home: drop zone, "Fit under a limit" drop targets, popular tools.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var dropTargeted = false

    private let fitCards: [(target: SizeTarget, toolID: String, kinds: String)] = [
        (SizeTargets.discord, "compress-video", "Video"),
        (SizeTargets.email, "compress-video", "Video or PDF"),
        (SizeTargets.whatsapp, "compress-video", "Video"),
        (SizeTargets.claude, "compress-pdf", "PDF"),
    ]

    private let popular = ["compress-video", "compress-pdf", "merge-pdfs", "heic-to-jpg",
                           "trim", "remove-background", "extract-text", "convert-audio"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                dropZone
                fitUnderSection
                popularSection
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Home")
    }

    // MARK: Drop zone

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.accentColor)
            Text("Drop files or a folder")
                .font(.title2.weight(.semibold))
            Text("Videos, images, PDFs and audio. FileCaddy suggests the right tool. Nothing leaves your Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            HStack(spacing: 10) {
                Button("Choose Files…") {
                    let urls = OpenPanel.chooseFiles()
                    if !urls.isEmpty { model.receive(urls) }
                }
                .controlSize(.large)
                Text("⌘O").foregroundStyle(.secondary)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 210)
        .padding(24)
        .background(Color.accentColor.opacity(dropTargeted ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.accentColor.opacity(dropTargeted ? 0.8 : 0.35), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
        )
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.receive(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Drop zone")
    }

    // MARK: Fit under

    private var fitUnderSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Fit under a limit").font(.headline)
                Spacer()
                Text("Drop a video or PDF on a target to compress it straight to that size")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(fitCards, id: \.target.id) { card in
                    FitUnderCard(target: card.target, kinds: card.kinds) {
                        model.openFitUnder(card.target, toolID: card.toolID)
                    } onDrop: { urls in
                        model.fitUnder(card.target, files: urls)
                    }
                }
            }
        }
    }

    // MARK: Popular

    private var popularSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Popular tools").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(popular, id: \.self) { id in
                    ToolTile(id: id) { model.open(id) }
                }
            }
        }
    }
}

/// A "Discord · 20 MB" target: click to open the tool with that target, or drop files on it.
struct FitUnderCard: View {
    let target: SizeTarget
    let kinds: String
    let onOpen: () -> Void
    let onDrop: ([URL]) -> Void
    @State private var targeted = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 4) {
                Text(target.name).font(.callout.weight(.semibold))
                Text(ByteSize.format(target.bytes))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                Text(kinds).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(targeted ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.45),
                                  style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [5, 4]))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            onDrop(urls)
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel("Fit under \(target.name), \(ByteSize.format(target.bytes))")
        .accessibilityHint("Opens the compress tool with this size limit. You can also drop files here.")
    }
}

/// Icon, name, one-line summary and Free badge.
struct ToolTile: View {
    let id: String
    let action: () -> Void

    var body: some View {
        let descriptor = ToolRegistry.tool(id: id)?.descriptor
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: ToolIcon.symbol(for: id))
                    .font(.system(size: 15))
                    .frame(width: 30, height: 30)
                    .background(.background, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(ToolNames.name(for: id)).font(.callout.weight(.semibold))
                        if ToolNames.isFree(id) { FreeBadge() }
                    }
                    Text(descriptor?.summary ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
