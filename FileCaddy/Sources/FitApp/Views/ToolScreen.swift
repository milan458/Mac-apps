import FitCore
import FitTools
import SwiftUI

/// The screen for one tool: the file (and its progress or result) large in the centre, the list
/// underneath, and the settings with the Run button on the right.
struct ToolScreen: View {
    @Environment(AppModel.self) private var model
    let workspace: ToolWorkspace
    @State private var dismissedSessions: Set<UUID> = []
    @State private var selected: URL?
    @State private var targeted = false

    private var descriptor: ToolDescriptor { workspace.descriptor }
    private var isCombine: Bool { descriptor.mode == .combine }

    private var session: JobSession? {
        guard let s = model.jobs.latest(for: workspace.id), !dismissedSessions.contains(s.id) else { return nil }
        return s
    }

    /// The session takes the stage while it runs, and afterwards until new files are added.
    private var stageSession: JobSession? {
        guard let session else { return nil }
        return session.isRunning || workspace.files.isEmpty ? session : nil
    }

    /// Drag to reorder only matters for tools that combine files in order (Merge PDFs, Images to PDF).
    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard isCombine else { return nil }
        let w = workspace
        return { from, to in w.move(fromOffsets: from, toOffset: to) }
    }

    var body: some View {
        Workbench {
            VStack(alignment: .leading, spacing: 12) {
                if !model.canRun(workspace) { LockedBanner() }
                if let notice = workspace.rejectedNotice {
                    RejectedNotice(text: notice) { workspace.rejectedNotice = nil }
                }
                stage
                    .frame(minHeight: 240, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous))
                if descriptor.acceptsLinks { WebAddressField(workspace: workspace, copy: .init(descriptor)) }
                if descriptor.id == "scan-document" { ContinuityCameraField(workspace: workspace) }
                if workspace.id == "qr-code-maker" { QRCodeEntryField(workspace: workspace) }
                if workspace.id == "colour-picker" { ColourEntryField(workspace: workspace) }
                if workspace.id == "placeholder-maker" { PlaceholderEntryField(workspace: workspace) }
                if workspace.id == "timestamp-converter" { TimestampEntryField(workspace: workspace) }
                if workspace.id == "find-large-files" { LargeFilesFolderField(workspace: workspace) }
                if workspace.id == "jwt-decoder" { JWTEntryField(workspace: workspace) }
                if workspace.id == "url-encode" || workspace.id == "regex-tester" { TypedTextEntryField(workspace: workspace) }
                if let copy = TypedEntryField.copy(for: workspace.id) { TypedEntryField(workspace: workspace, copy: copy) }
                lists
            }
        } side: {
            settings
        }
        .navigationTitle(descriptor.name)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            // A link dragged from a browser arrives as a web address: make it a link file.
            let links = descriptor.acceptsLinks
                ? urls.filter { !$0.isFileURL }.compactMap { try? WebLinks.makeLinkFile(for: $0.absoluteString) } : []
            // Find Large Files looks at the folders themselves.
            workspace.add(descriptor.id == "find-large-files" ? urls.filter(\.isFileURL) : FileIntake.expand(urls) + links)
            return true
        } isTargeted: { targeted = $0 }
    }

    // MARK: Stage

    private var previewURL: URL? {
        if let selected, workspace.files.contains(selected) { return selected }
        return workspace.files.first
    }

    @ViewBuilder
    private var stage: some View {
        ZStack(alignment: .topLeading) {
            if let stageSession {
                JobStage(session: stageSession) { dismissedSessions.insert(stageSession.id) }
            } else if workspace.files.isEmpty {
                ZStack {
                    StageDrop(title: "Drop \(acceptedText) here", detail: descriptor.summary, targeted: targeted, onChoose: addFiles)
                }
            } else {
                switch workspace.id {
                case "trim", "video-to-gif":
                    TimeRangeEditor(workspace: workspace).padding(.top, 60).padding([.horizontal, .bottom], 16)
                        .background(Color.black.opacity(0.34))
                        .environment(\.colorScheme, .dark)
                case "make-clips":
                    ClipsEditor(workspace: workspace).padding(.top, 60).padding([.horizontal, .bottom], 16)
                        .background(Color.black.opacity(0.34))
                        .environment(\.colorScheme, .dark)
                case "resize-crop-video":
                    CropEditor(workspace: workspace).padding(.top, 60).padding([.horizontal, .bottom], 16)
                        .background(Color.black.opacity(0.34))
                        .environment(\.colorScheme, .dark)
                default:
                    StageBackground(url: previewURL)
                }
            }
            if targeted && !workspace.files.isEmpty {
                RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous).strokeBorder(Theme.stageGreen, lineWidth: 3)
            }
            titlePill.padding(14)
        }
    }

    private var titlePill: some View {
        HStack(spacing: 8) {
            Button { model.route = .tools } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                    Text(descriptor.name).font(.system(size: 14, weight: .semibold))
                }
                .padding(.leading, 11)
                .padding(.trailing, 14)
                .frame(height: 34)
                .stageGlass(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Back to all tools")
            .accessibilityLabel("Back to all tools. Current tool: \(descriptor.name)")
            Spacer()
            let favourite = model.preferences.isFavourite(workspace.id)
            Button { model.preferences.toggleFavourite(workspace.id) } label: {
                Image(systemName: favourite ? "star.fill" : "star")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .stageGlass(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(favourite ? "Remove from Favourites" : "Add to Favourites")
            .accessibilityLabel(favourite ? "Remove from Favourites" : "Add to Favourites")
        }
        .foregroundStyle(.white)
    }

    private var acceptedText: String {
        if descriptor.acceptsLinks { return descriptor.categories.contains(.video) ? "video links" : "links or web pages" }
        if descriptor.id == "text-to-speech" { return "documents" }
        if descriptor.id == "make-audiobook" { return "audio or documents" }
        switch descriptor.id {
        case "qr-code-maker": return "a list of links or text"
        case "convert-fonts": return "fonts"
        case "add-subtitle-track": return "a video and its subtitles"
        case "live-photo-to-video": return "Live Photos (photo and movie)"
        case "find-large-files": return "a folder"
        case "jwt-decoder": return "text files with tokens"
        case "compress-gif": return "GIFs"
        case "placeholder-maker": return "a list of image sizes"
        case "timestamp-converter": return "a text list or a CSV"
        case "edit-gif": return "GIFs or animated WebPs"
        case "compare-documents": return "two versions of a document"
        case "clean-up-text": return "text files"
        case "icon-maker": return "an image or an .ico"
        case "email-to-pdf": return "emails (.eml or .msg)"
        case "translate-documents": return "Word files, PDFs or text"
        case "merge-word-documents": return "Word documents"
        case "open-winmail-dat": return "winmail.dat files"
        case "open-sqlite": return "SQLite databases"
        case "url-encode": return "text files or links"
        case "regex-tester": return "text files"
        case "photos-to-video": return "photos and a song"
        case "barcode-maker": return "a list of codes"
        case "uuid-generator": return "a list to give UUIDs"
        case "base64": return "any file, or Base64 text"
        case "word-counter": return "documents or PDFs"
        case "powerpoint-to-pdf": return "PowerPoint files"
        case "excel-to-pdf": return "spreadsheets or CSVs"
        default: break
        }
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

    // MARK: Lists

    @ViewBuilder
    private var lists: some View {
        if let session {
            JobList(session: session) { dismissedSessions.insert(session.id) }
        }
        if !workspace.files.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(session?.isRunning == true ? "Next up" : (isCombine ? "Files, in order" : "Files"))
                        .font(.system(size: 15, weight: .semibold))
                    if isCombine && workspace.files.count > 1 { Text("Drag to reorder").foregroundStyle(.quiet) }
                    Spacer()
                    Text(FileSummary.describe(workspace.files)).foregroundStyle(.quiet).monospacedDigit()
                    Button("Remove All") { workspace.removeAll() }.buttonStyle(LinkButtonStyle())
                }
                .padding(.horizontal, 6)
                List(selection: $selected) {
                    ForEach(workspace.files, id: \.self) { url in
                        FileRow(url: url) { workspace.remove(url) }
                            .listRowSeparator(.hidden)
                            .tag(url)
                    }
                    .onMove(perform: moveAction)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: CGFloat(min(workspace.files.count, session == nil ? 4 : 2)) * 52 + 8)
                .padding(.vertical, 4)
                .pane()
            }
        }
        if !workspace.files.isEmpty || session != nil {
            AddMoreStrip(text: addMoreText, targeted: targeted, onChoose: addFiles)
        }
    }

    private var addMoreText: String {
        if workspace.files.isEmpty { return session?.isRunning == true ? "Drop more files to line them up next" : "Drop more files to start again" }
        return isCombine ? "Drop more files to add them at the end" : "Drop more files to add them"
    }

    private func addFiles() {
        let urls = OpenPanel.chooseFiles()
        guard !urls.isEmpty else { return }
        workspace.add(workspace.id == "find-large-files" ? urls : FileIntake.expand(urls))
    }

    // MARK: Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Settings").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("Reset") { workspace.resetOptions() }
                    .buttonStyle(LinkButtonStyle())
                    .help("Go back to the default settings for \(descriptor.name)")
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 12)
            ScrollView {
                ToolOptionsPanel(workspace: workspace)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
            }
            Divider().padding(.horizontal, 18)
            VStack(alignment: .leading, spacing: 10) {
                if descriptor.changesOriginals {
                    Label("Changes the original files", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.quiet)
                        .help("This tool renames, re-dates or moves the files themselves. Turn on Preview only to see the changes first.")
                } else if session?.isRunning == true {
                    Text("Changes apply to the next batch.").foregroundStyle(.quiet)
                }
                Button(runTitle) {
                    // Batch Print asks for the printer and its settings once, before the run.
                    if descriptor.id == "batch-print", model.canRun(workspace), !PrintSetup.ask(workspace) { return }
                    model.run(workspace)
                }
                    .buttonStyle(PrimaryButtonStyle(large: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(workspace.files.isEmpty)
                    .help("Run (⌘Return)")
            }
            .padding(18)
        }
    }

    /// With no files there's nothing to run, so the button says what's missing.
    private var runTitle: String {
        guard !workspace.files.isEmpty else {
            if workspace.id == "qr-code-maker" { return "Add a code to start" }
            if workspace.id == "colour-picker" { return "Add a picture or colour to start" }
            if workspace.id == "placeholder-maker" { return "Add placeholders to start" }
            if workspace.id == "timestamp-converter" { return "Add a timestamp to start" }
            if workspace.id == "jwt-decoder" { return "Paste a token to start" }
            if workspace.id == "url-encode" || workspace.id == "regex-tester" { return "Add text to start" }
            if workspace.id == "qr-code-maker" || workspace.id == "barcode-maker" { return "Add a code to start" }
            if workspace.id == "uuid-generator" { return "Click Make UUIDs to start" }
            return descriptor.acceptsLinks ? "Add a link to start" : "Add files to start"
        }
        return RunLabel.text(for: descriptor, files: workspace.files)
    }
}

/// One file waiting to run.
struct FileRow: View {
    let url: URL
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            FileThumbnail(url: url, size: CGSize(width: 54, height: 36))
            Text(url.lastPathComponent)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(ByteSize.format(ByteSize.of(url)))
                .monospacedDigit()
                .foregroundStyle(.quiet)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.quiet)
            .help("Remove")
            .accessibilityLabel("Remove \(url.lastPathComponent)")
        }
        .padding(.vertical, 2)
    }
}

/// Under the lists: a slim drop target, so adding more works the same way as adding the first ones.
private struct AddMoreStrip: View {
    let text: String
    let targeted: Bool
    let onChoose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: onChoose) {
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(text)
                Spacer(minLength: 0)
                Text("Choose Files…").foregroundStyle(Theme.accent).fontWeight(.medium)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(targeted ? Theme.mint : .clear, in: shape)
            .overlay(shape.strokeBorder(targeted ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.32)),
                                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

/// Tools that take links (`ToolDescriptor.acceptsLinks`): type or paste an address. It becomes a
/// link file in a temporary folder and joins the list like a dropped .webloc; results go to Downloads.
private struct WebAddressField: View {
    /// The words around the field, per kind of tool.
    struct Copy {
        let placeholder: String
        let button: String
        let caption: String

        init(_ tool: ToolDescriptor) {
            if tool.categories.contains(.video) {
                placeholder = "Paste a video link, like https://www.youtube.com/watch?v=…"
                button = "Add Video"
                caption = "Or drop links from your browser. Videos are saved to Downloads. Only download videos you have the right to save."
            } else {
                placeholder = "Paste a web address, like https://example.com/page"
                button = "Add Page"
                caption = "Or drop links dragged from Safari's address bar, or saved .html pages. PDFs of typed addresses are saved to Downloads."
            }
        }
    }

    let workspace: ToolWorkspace
    let copy: Copy
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "link").foregroundStyle(.quiet).accessibilityHidden(true)
                TextField("Web address", text: $text, prompt: Text(copy.placeholder))
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(add)
                    .onChange(of: text) { error = nil }
                Button(copy.button, action: add)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text(copy.caption)
                    .font(.caption).foregroundStyle(.quiet)
            }
        }
        .padding(14)
        .pane()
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
                + Text("Every tool needs a licence: $19 once, no subscription, 7-day refund."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Buy for $19") { openURL(Links.buy) }
                .buttonStyle(PrimaryButtonStyle())
                .fixedSize()
            Button("I Have a Key") { model.showingPurchase = true }
                .buttonStyle(LinkButtonStyle())
                .fixedSize()
        }
        .padding(12)
        .pane()
    }
}

/// "2 files weren't added: …", dismissible.
private struct RejectedNotice: View {
    let text: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(.quiet)
            Text(text).font(.callout)
            Spacer()
            Button(action: onDismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .pane(radius: 12)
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
        case "clean-up-csv": return "Clean Up \(n) CSV File\(n == 1 ? "" : "s")"
        case "split-csv": return "Split \(n) CSV File\(n == 1 ? "" : "s")"
        case "json-formatter": return "Format \(n) JSON File\(n == 1 ? "" : "s")"
        case "convert-contacts": return "Convert \(n) Contact File\(n == 1 ? "" : "s")"
        case "web-clipper": return "Clip \(n) Page\(n == 1 ? "" : "s")"
        case "download-video": return "Download \(n) Video\(n == 1 ? "" : "s")"
        case "burn-subtitles", "replace-audio":
            let videos = files.filter { FileKind.of($0) == .video }.count
            let action = tool.id == "burn-subtitles" ? "Add Subtitles to" : "Change the Sound of"
            return videos == 0 ? "Add a Video" : "\(action) \(videos) Video\(videos == 1 ? "" : "s")"
        case "change-speed": return "Change Speed of \(n) \(FileSummary.noun(files))"
        case "edit-audio-tags": return "Tag \(n) \(FileSummary.noun(files))"
        case "ringtone-maker": return "Make \(n == 1 ? "Ringtone" : "\(n) Ringtones")"
        case "text-to-speech": return "Read \(n) Document\(n == 1 ? "" : "s") Aloud"
        case "make-audiobook": return "Make Audiobook from \(n) File\(n == 1 ? "" : "s")"
        case "scan-document": return "Scan \(n) \(FileSummary.noun(files))"
        case "clean-up-scans": return "Clean Up \(n) \(FileSummary.noun(files))"
        case "combine-odd-even": return "Combine Fronts and Backs"
        case "change-page-size": return "Resize \(n) \(FileSummary.noun(files))"
        case "pdf-booklet": return "Lay Out \(n) \(FileSummary.noun(files))"
        case "batch-print": return "Print \(n) \(FileSummary.noun(files))"
        case "blur-faces": return "Blur Faces in \(n) \(FileSummary.noun(files))"
        case "redact-image": return "Redact \(n) Image\(n == 1 ? "" : "s")"
        case "upscale-image": return "Upscale \(n) Image\(n == 1 ? "" : "s")"
        case "compress-gif": return "Compress \(n) GIF\(n == 1 ? "" : "s")"
        case "qr-code-maker":
            // A dropped list can hold many codes; typed ones are one each.
            guard files.allSatisfy(WebLinks.isTyped) else { return "Make QR Codes" }
            return n == 1 ? "Make QR Code" : "Make \(n) QR Codes"
        case "scan-codes": return "Scan \(n) \(FileSummary.noun(files))"
        case "edit-pdf": return "Edit \(n) PDF\(n == 1 ? "" : "s")"
        case "vocal-remover": return "Remove Vocals from \(n) \(FileSummary.noun(files))"
        case "bpm-key-finder": return "Find BPM and Key of \(n) \(FileSummary.noun(files))"
        case "signature-maker": return "Make \(n) Signature\(n == 1 ? "" : "s")"
        case "colour-picker":
            let pictures = files.filter { FileKind.of($0) == .image }.count
            if pictures == 0 { return n == 1 ? "Convert Colour" : "Convert \(n) Colours" }
            return "Get Colours from \(pictures) Picture\(pictures == 1 ? "" : "s")"
        case "placeholder-maker": return "Make Placeholders"
        case "timestamp-converter": return "Convert Timestamps"
        case "remove-object": return "Remove from \(n) Image\(n == 1 ? "" : "s")"
        case "convert-fonts": return "Convert \(n) Font\(n == 1 ? "" : "s")"
        case "add-subtitle-track":
            let videos = files.filter { FileKind.of($0) == .video }.count
            return videos == 0 ? "Add a Video" : "Add Subtitles to \(videos) Video\(videos == 1 ? "" : "s")"
        case "watermark-video": return "Watermark \(n) Video\(n == 1 ? "" : "s")"
        case "beautify-images": return "Frame \(n) Image\(n == 1 ? "" : "s")"
        case "side-by-side-video": return n < 2 ? "Add Another Video" : "Combine \(n) Videos"
        case "live-photo-to-video":
            let movies = files.filter { FileKind.of($0) == .video }.count
            return movies == 0 ? "Add the Live Photo's Movie" : "Convert \(movies) Live Photo\(movies == 1 ? "" : "s")"
        case "find-large-files": return "Find Large Files"
        case "passport-photo": return n == 1 ? "Make Passport Photo" : "Make \(n) Passport Photos"
        case "enhance-photos": return "Enhance \(n) Photo\(n == 1 ? "" : "s")"
        case "split-image": return "Split \(n) Image\(n == 1 ? "" : "s")"
        case "pdf-to-excel": return "Convert \(n) PDF\(n == 1 ? "" : "s") to Excel"
        case "pdf-to-powerpoint": return "Convert \(n) PDF\(n == 1 ? "" : "s") to PowerPoint"
        case "pdf-to-epub": return "Convert \(n) PDF\(n == 1 ? "" : "s") to EPUB"
        case "jwt-decoder": return n == 1 ? "Decode Token" : "Decode \(n) Tokens"
        case "barcode-maker":
            guard files.allSatisfy(WebLinks.isTyped) else { return "Make Barcodes" }
            return n == 1 ? "Make Barcode" : "Make \(n) Barcodes"
        case "uuid-generator": return "Make UUIDs"
        case "word-counter": return "Count Words in \(n) \(FileSummary.noun(files))"
        case "base64": return "Encode or Decode \(n) \(FileSummary.noun(files))"
        case "pdf-to-word": return "Convert \(n) PDF\(n == 1 ? "" : "s") to Word"
        case "powerpoint-to-pdf": return "Make PDF from \(n) Presentation\(n == 1 ? "" : "s")"
        case "excel-to-pdf": return "Make PDF from \(n) Spreadsheet\(n == 1 ? "" : "s")"
        case "markdown-to-pdf": return "Make PDF from \(n) \(FileSummary.noun(files))"
        case "epub-to-pdf": return "Make PDF from \(n) Book\(n == 1 ? "" : "s")"
        case "clean-up-audio": return "Clean Up \(n) \(FileSummary.noun(files))"
        case "normalise-loudness": return "Normalise \(n) \(FileSummary.noun(files))"
        case "remove-silences": return "Remove Pauses from \(n) \(FileSummary.noun(files))"
        // Next 50: week 3
        case "remove-video-background": return "Remove Background from \(n) Video\(n == 1 ? "" : "s")"
        case "image-to-svg": return "Make \(n == 1 ? "an SVG" : "\(n) SVGs")"
        case "edit-gif": return "Edit \(n) GIF\(n == 1 ? "" : "s")"
        case "icon-maker": return "Make Icons from \(n) \(FileSummary.noun(files))"
        case "compare-documents": return n == 2 ? "Compare the 2 Versions" : "Add 2 Files to Compare"
        case "clean-up-text": return "Clean Up \(n) Text File\(n == 1 ? "" : "s")"
        case "blur-background": return "Blur \(n) Background\(n == 1 ? "" : "s")"
        case "make-pdf-fillable": return "Make \(n) \(FileSummary.noun(files)) Fillable"
        case "email-to-pdf": return "Save \(n) Email\(n == 1 ? "" : "s") as PDF"
        case "translate-documents": return "Translate \(n) Document\(n == 1 ? "" : "s")"
        case "merge-word-documents": return "Merge \(n) Document\(n == 1 ? "" : "s")"
        case "open-winmail-dat": return "Open \(n) Winmail File\(n == 1 ? "" : "s")"
        case "open-sqlite": return "Export \(n) Database\(n == 1 ? "" : "s")"
        // Next 50: week 5
        case "reverse-media": return "Reverse \(n) \(FileSummary.noun(files))"
        case "audiogram": return "Make \(n == 1 ? "Audiogram" : "\(n) Audiograms")"
        case "photos-to-video":
            let photos = files.filter { FileKind.of($0) == .image }.count
            return photos == 0 ? "Add Photos" : "Make Video from \(photos) Photo\(photos == 1 ? "" : "s")"
        case "audio-eq": return "Apply EQ to \(n) \(FileSummary.noun(files))"
        case "change-pitch": return "Change Pitch of \(n) \(FileSummary.noun(files))"
        case "url-encode": return files.allSatisfy(WebLinks.isTyped) && n == 1 ? "Convert Text" : "Convert \(n) \(FileSummary.noun(files))"
        case "regex-tester": return files.allSatisfy(WebLinks.isTyped) && n == 1 ? "Test Pattern" : "Test Pattern on \(n) \(FileSummary.noun(files))"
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
