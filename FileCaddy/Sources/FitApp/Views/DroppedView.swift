import FitCore
import FitTools
import SwiftUI

/// After files are dropped on Home: what came in, large, and on the right the tools that can take all of it.
/// Arrow keys move, Return opens, 1–9 open a row directly, Esc clears.
struct DroppedView: View {
    @Environment(AppModel.self) private var model
    @State private var selected = 0
    @FocusState private var listFocused: Bool

    var body: some View {
        let files = model.dropped
        let tools = model.suggestions
        Workbench {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(FileSummary.countText(files)).font(.system(size: 26, weight: .bold))
                    Text(ByteSize.format(files.reduce(0) { $0 + ByteSize.of($1) })).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    Button("Clear") { model.clearDropped() }.buttonStyle(LinkButtonStyle())
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 12)
                preview(files)
            }
            .pane()
        } side: {
            VStack(alignment: .leading, spacing: 0) {
                Text("What do you want to do?").font(.system(size: 18, weight: .semibold))
                    .padding(18)
                if tools.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("No single tool takes all of these files together. Drop one kind of file at a time, or pick a tool.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Browse Tools") { model.route = .tools }.buttonStyle(PrimaryButtonStyle())
                    }
                    .padding(.horizontal, 18)
                    Spacer()
                } else {
                    suggestionList(tools, files: files)
                    Divider().padding(.horizontal, 18)
                    Text("Use the arrow keys and Return, or press 1 to 9. Esc clears.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(18)
                }
            }
        }
        .navigationTitle(FileSummary.describe(files))
        .onAppear {
            selected = 0
            listFocused = true
        }
    }

    // MARK: Files

    /// One file fills the space; several are a grid.
    @ViewBuilder
    private func preview(_ files: [URL]) -> some View {
        if files.count == 1, let url = files.first {
            StageBackground(url: url)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(url.lastPathComponent).font(.system(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        Text(ByteSize.format(ByteSize.of(url)))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .stagePanel()
                    .padding(14)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding([.horizontal, .bottom], Theme.gap)
        } else {
            let shown = Array(files.prefix(60))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 14)], spacing: 16) {
                    ForEach(shown, id: \.self) { url in
                        VStack(alignment: .leading, spacing: 6) {
                            FileThumbnail(url: url, size: CGSize(width: 220, height: 104), fills: true)
                            Text(url.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            Text(ByteSize.format(ByteSize.of(url))).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
                if files.count > shown.count {
                    Text("and \(files.count - shown.count) more").foregroundStyle(.secondary).padding(.bottom, 18)
                }
            }
        }
    }

    // MARK: Suggestions

    private func suggestionList(_ tools: [AnyTool], files: [URL]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
                        SuggestionRow(tool: tool, index: index, isSelected: index == selected, hint: lastUsedHint(tool)) {
                            open(tool, files: files)
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .onChange(of: selected) { _, now in proxy.scrollTo(now) }
        }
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
        model.preferences.recents.first == tool.id ? "Last used" : nil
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
            HStack(spacing: 11) {
                KindIcon(symbol: ToolIcon.symbol(for: tool.id), category: tool.descriptor.categories.first ?? .files, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.descriptor.name).fontWeight(.semibold).lineLimit(1)
                    Text(hint ?? tool.descriptor.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(isSelected ? AnyShapeStyle(Theme.onAccent.opacity(0.85)) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if index < 9 {
                    Text("\(index + 1)")
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? AnyShapeStyle(Theme.onAccent.opacity(0.85)) : AnyShapeStyle(.secondary))
                }
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
            .padding(.horizontal, 10)
            .frame(minHeight: 50)
            .background(isSelected ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
