import FitCore
import FitTools
import SwiftUI

/// The screen for one tool: its files, its options (ToolOptionsPanel), the latest results, and Run.
struct ToolScreen: View {
    @Environment(AppModel.self) private var model
    let workspace: ToolWorkspace
    @State private var dismissedSessions: Set<UUID> = []

    private var descriptor: ToolDescriptor { workspace.descriptor }
    private var isCombine: Bool { descriptor.mode == .combine }

    /// Drag to reorder only matters for tools that combine files in order (Merge PDFs, Images to PDF).
    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard isCombine else { return nil }
        let w = workspace
        return { from, to in w.move(fromOffsets: from, toOffset: to) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !model.canRun(workspace) {
                        LockedBanner()
                    }
                    if let session = model.jobs.latest(for: workspace.id), !dismissedSessions.contains(session.id) {
                        JobSessionView(session: session) {
                            dismissedSessions.insert(session.id)
                        }
                    }
                    if let notice = workspace.rejectedNotice {
                        RejectedNotice(text: notice) { workspace.rejectedNotice = nil }
                    }
                    if descriptor.id == "web-to-pdf" {
                        WebAddressField(workspace: workspace)
                    }
                    if workspace.files.isEmpty {
                        EmptyFilesArea(descriptor: descriptor) { addFiles() }
                    } else {
                        fileList
                    }
                    ToolOptionsPanel(workspace: workspace)
                        .padding(18)
                        .glassCard(radius: 18)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            Divider()
            runBar
        }
        .navigationTitle(descriptor.name)
        .navigationSubtitle(workspace.files.isEmpty ? descriptor.summary : FileSummary.countText(workspace.files))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.preferences.toggleFavourite(workspace.id)
                } label: {
                    Image(systemName: model.preferences.isFavourite(workspace.id) ? "star.fill" : "star")
                }
                .help(model.preferences.isFavourite(workspace.id) ? "Remove from Favourites" : "Add to Favourites")
                .accessibilityLabel(model.preferences.isFavourite(workspace.id) ? "Remove from Favourites" : "Add to Favourites")

                Button("Add Files…") { addFiles() }
            }
        }
    }

    // MARK: Files

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(isCombine ? "Files, in order" : "Files").font(.headline)
                if isCombine {
                    Text("Drag to reorder").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Remove All") { workspace.removeAll() }
                    .buttonStyle(.link)
                    .font(.caption)
                Button("Add Files…") { addFiles() }
                    .controlSize(.small)
            }
            List {
                ForEach(workspace.files, id: \.self) { url in
                    FileRow(url: url) { workspace.remove(url) }
                }
                .onMove(perform: moveAction)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            .scrollContentBackground(.hidden)
            .frame(height: CGFloat(min(workspace.files.count, 6)) * 40 + 10)
            AddMoreStrip(isCombine: isCombine) { addFiles() } onDrop: { urls in
                workspace.add(FileIntake.expand(urls))
            }
        }
    }

    private func addFiles() {
        let urls = OpenPanel.chooseFiles()
        guard !urls.isEmpty else { return }
        workspace.add(FileIntake.expand(urls))
    }

    // MARK: Run bar

    private var runBar: some View {
        HStack(spacing: 12) {
            Text(workspace.files.isEmpty ? "Drop files here or use Add Files…" : FileSummary.describe(workspace.files))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if descriptor.changesOriginals {
                Label("Changes the original files", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("This tool renames, re-dates or moves the files themselves. Turn on Preview only to see the changes first.")
            }
            Text("⌘↩").font(.caption).foregroundStyle(.secondary)
            Button(RunLabel.text(for: descriptor, files: workspace.files)) {
                model.run(workspace)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(workspace.files.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

/// One file waiting to run.
struct FileRow: View {
    let url: URL
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            FileThumbnail(url: url)
            Text(url.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(ByteSize.format(ByteSize.of(url)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Remove")
            .accessibilityLabel("Remove \(url.lastPathComponent)")
        }
        .padding(.vertical, 2)
    }
}

/// Shown instead of the file list when nothing has been added yet.
private struct EmptyFilesArea: View {
    let descriptor: ToolDescriptor
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.accent)
            Text("Drop \(acceptedText) here").font(.headline)
            Button("Choose Files…", action: onAdd)
        }
        .frame(maxWidth: .infinity, minHeight: 130)
        .glassCard(radius: 16)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        )
    }

    private var acceptedText: String {
        let words = descriptor.accepts.filter { $0 != .other }.map { kind -> String in
            switch kind {
            case .video: return "videos"
            case .image: return "images"
            case .pdf: return "PDFs"
            case .audio: return "audio"
            case .other: return "files"
            }
        }.sorted()
        switch words.count {
        case 0: return "files"
        case 1: return words[0]
        default: return words.dropLast().joined(separator: ", ") + " or " + words[words.count - 1]
        }
    }
}

/// Under a list that already has files: a slim drop target with "Choose Files…", so adding more
/// works the same way as adding the first ones.
private struct AddMoreStrip: View {
    let isCombine: Bool
    let onChoose: () -> Void
    let onDrop: ([URL]) -> Void
    @State private var targeted = false

    init(isCombine: Bool, onChoose: @escaping () -> Void, onDrop: @escaping ([URL]) -> Void) {
        self.isCombine = isCombine
        self.onChoose = onChoose
        self.onDrop = onDrop
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle")
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(isCombine ? "Drop more files here to add them at the end, or" : "Drop more files here, or")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Choose Files…", action: onChoose)
                .controlSize(.small)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(targeted ? Theme.accent.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Theme.accent.opacity(targeted ? 0.7 : 0.3), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
        )
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            onDrop(urls)
            return !urls.isEmpty
        } isTargeted: { targeted = $0 }
    }
}

/// Web Page to PDF: type or paste an address. It becomes a link file in a temporary folder and
/// joins the list like a dropped .webloc; its PDF is saved to Downloads.
private struct WebAddressField: View {
    let workspace: ToolWorkspace
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "link").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Web address", text: $text, prompt: Text("Paste a web address, like https://example.com/page"))
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(add)
                    .onChange(of: text) { error = nil }
                Button("Add Page", action: add)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("Or drop links dragged from Safari's address bar, or saved .html pages. PDFs of typed addresses are saved to Downloads.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .glassCard(radius: 14)
        .onAppear { if workspace.files.isEmpty { focused = true } }
    }

    private func add() {
        do {
            let file = try WebLinks.makeLinkFile(for: text)
            workspace.add([file])
            text = ""
        } catch {
            self.error = (error as? ToolFailure)?.description ?? error.localizedDescription
        }
    }
}

/// Inline, non-modal note that FileCaddy isn't activated, so this tool won't run yet.
private struct LockedBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            (Text("FileCaddy isn't activated on this Mac. ").bold()
                + Text("Every tool needs a licence: $19 once, no subscription, 3-day refund."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Buy for $19") { openURL(Links.buy) }
                .buttonStyle(.borderedProminent)
            Button("I Have a Key") { model.showingPurchase = true }
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.35)))
    }
}

/// "2 files weren't added: …", dismissible.
private struct RejectedNotice: View {
    let text: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
            Text(text).font(.callout)
            Spacer()
            Button(action: onDismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
        }
        .padding(10)
        .glassCard(radius: 12)
    }
}

/// Button text that says what will happen: "Compress 3 Videos", "Merge 4 Files".
enum RunLabel {
    static func text(for tool: ToolDescriptor, files: [URL]) -> String {
        let n = files.count
        if n == 0 { return verb(for: tool) ?? "Run" }
        switch tool.id {
        case "merge-pdfs": return "Merge \(n) File\(n == 1 ? "" : "s")"
        case "images-to-pdf": return "Make PDF from \(n) Image\(n == 1 ? "" : "s")"
        case "extract-text": return "Extract Text from \(n) \(FileSummary.noun(files))"
        case "remove-background": return "Remove \(n == 1 ? "Background" : "\(n) Backgrounds")"
        case "make-searchable": return "Make \(n) \(FileSummary.noun(files)) Searchable"
        case "batch-rename": return "Rename \(n) \(FileSummary.noun(files))"
        case "file-checksums": return "Get Checksums of \(n) \(FileSummary.noun(files))"
        case "split-join-files": return "Split or Join \(n) \(FileSummary.noun(files))"
        case "fix-file-dates": return "Fix Dates of \(n) \(FileSummary.noun(files))"
        case "merge-csv": return "Merge \(n) CSV File\(n == 1 ? "" : "s")"
        default:
            guard let verb = verb(for: tool) else { return "Run on \(n) \(FileSummary.noun(files))" }
            return "\(verb) \(n) \(FileSummary.noun(files))"
        }
    }

    private static func verb(for tool: ToolDescriptor) -> String? {
        let known = ["Compress", "Convert", "Trim", "Resize", "Extract", "Remove", "Merge", "Split", "Organize", "Sign"]
        let first = tool.name.split(separator: " ").first.map(String.init) ?? ""
        return known.contains(first) ? first : nil
    }
}
