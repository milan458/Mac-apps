import FitCore
import FitTools
import SwiftUI

/// After files are dropped on Home: what came in, and the tools that can take all of it.
/// Arrow keys move, Return opens, 1–9 open a row directly, Esc clears.
struct DroppedView: View {
    @Environment(AppModel.self) private var model
    @State private var selected = 0
    @FocusState private var listFocused: Bool

    var body: some View {
        let files = model.dropped
        let tools = model.suggestions
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    thumbnails(files)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("What do you want to do?").font(.headline)
                        if tools.isEmpty {
                            Text("No single tool takes all of these files together. Drop one kind of file at a time, or open a tool from the sidebar.")
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            suggestionList(tools, files: files)
                            Text("↑ ↓ to choose · Return to open · 1–9 to jump · Esc to clear")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(FileSummary.describe(files))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear") { model.clearDropped() }
            }
        }
        .onAppear {
            selected = 0
            listFocused = true
        }
    }

    // MARK: Files

    private func thumbnails(_ files: [URL]) -> some View {
        let shown = Array(files.prefix(6))
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                ForEach(shown, id: \.self) { url in
                    VStack(alignment: .leading, spacing: 6) {
                        FileThumbnail(url: url, size: CGSize(width: 200, height: 112))
                            .frame(maxWidth: .infinity)
                        Text(url.lastPathComponent)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(ByteSize.format(ByteSize.of(url)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if files.count > shown.count {
                Text("and \(files.count - shown.count) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Suggestions

    private func suggestionList(_ tools: [AnyTool], files: [URL]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
                SuggestionRow(tool: tool, index: index, isSelected: index == selected, hint: lastUsedHint(tool)) {
                    open(tool, files: files)
                }
            }
        }
        .padding(6)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
        .focusable()
        .focused($listFocused)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) {
            selected = min(selected + 1, tools.count - 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            selected = max(selected - 1, 0)
            return .handled
        }
        .onKeyPress(.return) {
            guard tools.indices.contains(selected) else { return .ignored }
            open(tools[selected], files: files)
            return .handled
        }
        .onKeyPress(.escape) {
            model.clearDropped()
            return .handled
        }
        .onKeyPress(characters: .decimalDigits) { press in
            guard let n = Int(press.characters), n >= 1, n <= min(9, tools.count) else { return .ignored }
            open(tools[n - 1], files: files)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggested tools")
    }

    private func open(_ tool: AnyTool, files: [URL]) {
        model.open(tool.id, files: files)
    }

    private func lastUsedHint(_ tool: AnyTool) -> String? {
        model.preferences.recents.first == tool.id ? "last used" : nil
    }
}

private struct SuggestionRow: View {
    let tool: AnyTool
    let index: Int
    let isSelected: Bool
    let hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: ToolIcon.symbol(for: tool.id))
                    .font(.system(size: 16))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(tool.descriptor.name).font(.body.weight(isSelected ? .semibold : .regular))
                        if tool.descriptor.isFree { FreeBadge() }
                    }
                    Text([tool.descriptor.summary, hint].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if index < 9 {
                    Text("\(index + 1)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                }
                if isSelected {
                    Text("Return ↩")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
