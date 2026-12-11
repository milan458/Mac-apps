import AppKit
import FitCore
import FitTools
import QuickLookThumbnailing
import SwiftUI

/// Web addresses used by the app. Placeholders until the product name and domain are chosen.
public enum Links {
    /// The website forwards /buy/<plan>/ to the current checkout, so prices and the payment
    /// provider can change without an app update. /buy/ is the 1-Mac licence.
    public static let buy = URL(string: "https://filecaddy.app/buy/")!
    public static func buy(plan: LicensePlan) -> URL { URL(string: "https://filecaddy.app/buy/\(plan.rawValue)/")! }
    public static let pricing = URL(string: "https://filecaddy.app/pricing/")!
    public static let support = URL(string: "https://filecaddy.app/support/")!
    public static let privacy = URL(string: "https://filecaddy.app/privacy/")!
}

/// The licences on sale; the raw value is the website's /buy/<plan>/ path.
public enum LicensePlan: String, CaseIterable, Identifiable, Sendable {
    case oneMac = "1-mac", threeMacs = "3-macs", fiveMacs = "5-macs"
    public var id: String { rawValue }
    public var title: String { switch self { case .oneMac: "1 Mac"; case .threeMacs: "3 Macs"; case .fiveMacs: "5 Macs" } }
    public var price: String { switch self { case .oneMac: "$19"; case .threeMacs: "$29"; case .fiveMacs: "$39" } }
}

/// Green "−98%" badge (secondary when the size didn't drop).
struct SavingsBadge: View {
    let before: Int64
    let after: Int64

    var body: some View {
        let shrank = after < before
        Text(ByteSize.percentChange(from: before, to: after))
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(shrank ? Color.green : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((shrank ? Color.green : Color.secondary).opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// "Skipped" / "Failed" pills.
struct StatusPill: View {
    let text: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// SF Symbols per tool and per file kind.
enum ToolIcon {
    static func symbol(for toolID: String) -> String {
        switch toolID {
        case "compress-video": return "video"
        case "convert-video": return "arrow.left.arrow.right"
        case "trim": return "scissors"
        case "resize-crop-video": return "crop"
        case "make-clips": return "rectangle.portrait.on.rectangle.portrait"
        case "video-to-gif": return "photo.stack"
        // Launch batch A
        case "screen-recording-to-mp4": return "record.circle"
        case "split-video": return "rectangle.split.3x1"
        case "rotate-flip-video": return "rotate.right"
        case "extract-frames": return "film.stack"
        case "media-info": return "info.circle"
        case "images-to-gif": return "play.rectangle.on.rectangle"
        case "extract-audio": return "waveform.badge.plus"
        case "convert-audio": return "waveform"
        // Launch batch B
        case "compress-audio": return "waveform.path"
        case "merge-audio": return "waveform.path.badge.plus"
        case "transcribe": return "text.bubble"
        case "edit-audio-tags": return "tag"
        case "ringtone-maker": return "bell"
        case "text-to-speech": return "speaker.wave.3"
        case "make-audiobook": return "book"
        case "clean-up-audio": return "waveform.badge.magnifyingglass"
        case "normalise-loudness": return "speaker.wave.2"
        case "split-audio": return "scissors"
        case "remove-silences": return "waveform.path.badge.minus"
        case "convert-subtitles": return "captions.bubble"
        case "shift-subtitles": return "clock.arrow.2.circlepath"
        case "download-video": return "arrow.down.circle"
        case "burn-subtitles": return "captions.bubble.fill"
        case "merge-videos": return "plus.rectangle.on.rectangle"
        case "change-speed": return "gauge.with.dots.needle.67percent"
        case "replace-audio": return "music.note"
        case "gif-to-video": return "play.rectangle"
        case "fix-audio-sync": return "speaker.wave.2"
        case "loop-video": return "repeat"
        case "extract-subtitles": return "text.below.photo"
        case "translate-subtitles": return "character.bubble"
        // Next 50: week 5
        case "reverse-media": return "backward"
        case "audiogram": return "waveform.circle"
        case "photos-to-video": return "rectangle.stack.badge.play"
        case "audio-eq": return "slider.vertical.3"
        case "change-pitch": return "tuningfork"
        case "url-encode": return "link"
        case "regex-tester": return "asterisk.circle"
        case "compress-images": return "photo"
        case "convert-images", "heic-to-jpg": return "photo.on.rectangle"
        case "resize-images": return "arrow.up.left.and.arrow.down.right"
        case "remove-background": return "person.crop.rectangle"
        case "extract-text": return "text.viewfinder"
        case "snip-screen": return "scissors"
        case "optimise-copied-images": return "doc.on.clipboard"
        case "remove-metadata": return "location.slash"
        // Launch batch C
        case "watermark": return "c.circle"
        case "crop-images": return "crop"
        case "rotate-flip-images": return "rotate.right"
        case "combine-images": return "rectangle.split.2x2"
        case "blur-faces": return "face.dashed"
        case "redact-image": return "eye.slash.circle"
        case "upscale-image": return "plus.magnifyingglass"
        case "compress-gif": return "arrow.down.right.and.arrow.up.left"
        case "qr-code-maker": return "qrcode"
        case "scan-codes": return "qrcode.viewfinder"
        // Next 50: week 4
        case "passport-photo": return "person.crop.square"
        case "enhance-photos": return "wand.and.stars"
        case "split-image": return "square.grid.3x3"
        // Next 50: week 6
        case "blur-background": return "camera.aperture"
        // Next 50: week 1
        case "barcode-maker": return "barcode"
        case "compress-pdf": return "doc.zipper"
        case "merge-pdfs": return "doc.on.doc"
        case "split-pdf": return "rectangle.split.2x1"
        case "organize-pages": return "square.grid.2x2"
        case "images-to-pdf": return "photo.on.rectangle.angled"
        case "pdf-to-images": return "doc.richtext"
        case "sign-pdf": return "signature"
        case "pdf-password": return "lock.doc"
        case "make-searchable": return "doc.text.magnifyingglass"
        // Launch batch D (PDF)
        case "redact-pdf": return "eye.slash"
        case "fill-flatten-forms": return "list.bullet.rectangle.portrait"
        case "add-page-numbers": return "number.square"
        case "crop-pdf": return "crop"
        case "grayscale-pdf": return "circle.lefthalf.filled"
        case "web-to-pdf": return "globe"
        case "web-clipper": return "newspaper"
        case "extract-pdf-images": return "photo.artframe"
        case "scan-document": return "doc.viewfinder"
        case "clean-up-scans": return "wand.and.stars"
        case "combine-odd-even": return "arrow.triangle.merge"
        case "change-page-size": return "arrow.up.left.and.arrow.down.right"
        case "pdf-booklet": return "book"
        case "batch-print": return "printer"
        // Next 50: week 4
        case "pdf-to-excel": return "tablecells"
        case "pdf-to-powerpoint": return "rectangle.stack"
        case "pdf-to-epub": return "book"
        // Next 50: week 6
        case "make-pdf-fillable": return "rectangle.and.pencil.and.ellipsis"
        case "email-to-pdf": return "envelope"
        // Next 50: week 1
        case "pdf-to-word": return "doc.richtext.fill"
        case "word-to-pdf": return "doc.badge.arrow.up"
        case "powerpoint-to-pdf": return "rectangle.on.rectangle.angled"
        case "excel-to-pdf": return "tablecells.fill"
        // Launch batch E
        case "batch-rename": return "character.cursor.ibeam"
        case "file-checksums": return "number.square"
        case "split-join-files": return "square.split.2x1"
        case "fix-file-dates": return "calendar.badge.clock"
        case "organize-files": return "folder.badge.gearshape"
        case "merge-csv": return "tablecells"
        // Documents
        case "convert-documents": return "doc.text"
        case "markdown-to-pdf": return "doc.plaintext"
        case "convert-to-markdown": return "text.alignleft"
        case "compress-office": return "arrow.down.right.and.arrow.up.left"
        case "convert-iwork": return "rectangle.on.rectangle"
        case "epub-to-pdf": return "book"
        // Batch: data
        case "convert-spreadsheets": return "tablecells.badge.ellipsis"
        case "split-csv": return "square.split.1x2"
        case "clean-up-csv": return "sparkles"
        case "convert-data-formats": return "chevron.left.forwardslash.chevron.right"
        case "open-large-csv": return "text.magnifyingglass"
        case "convert-contacts": return "person.crop.rectangle.stack"
        case "json-formatter": return "curlybraces"
        // Batch: files
        case "zip-unzip": return "archivebox"
        case "find-duplicate-files": return "square.on.square"
        // Next 50: week 7
        case "remove-object": return "eraser"
        case "convert-fonts": return "textformat"
        case "add-subtitle-track": return "captions.bubble"
        case "watermark-video": return "signature"
        case "beautify-images": return "photo.artframe"
        case "side-by-side-video": return "rectangle.split.2x1"
        case "live-photo-to-video": return "livephoto"
        case "find-large-files": return "externaldrive.badge.exclamationmark"
        // Next 50: week 4
        case "jwt-decoder": return "key"
        // Next 50: week 1
        case "word-counter": return "textformat.123"
        case "base64": return "chevron.left.slash.chevron.right"
        case "uuid-generator": return "number"
        case "watched-folders": return "eye"
        // Next 50: week 2
        case "edit-pdf": return "square.and.pencil"
        case "vocal-remover": return "music.mic"
        case "bpm-key-finder": return "metronome"
        case "signature-maker": return "scribble.variable"
        case "colour-picker": return "eyedropper"
        case "placeholder-maker": return "text.justify"
        case "timestamp-converter": return "clock"
        // Next 50: week 3
        case "remove-video-background": return "person.and.background.dotted"
        case "record-screen": return "rectangle.dashed.badge.record"
        case "image-to-svg": return "scribble.variable"
        case "edit-gif": return "play.square.stack"
        case "icon-maker": return "app.dashed"
        case "compare-documents": return "plus.forwardslash.minus"
        case "clean-up-text": return "textformat.abc"
        // Next 50: week 6
        case "translate-documents": return "character.book.closed"
        case "merge-word-documents": return "text.append"
        case "open-winmail-dat": return "paperclip"
        case "open-sqlite": return "cylinder.split.1x2"
        default: return "wrench.and.screwdriver"
        }
    }

    static func symbol(for category: ToolCategory) -> String {
        switch category {
        case .video: return "video"
        case .audio: return "waveform"
        case .images: return "photo"
        case .pdf: return "doc.richtext"
        case .files: return "folder"
        }
    }

    static func symbol(for kind: FileKind) -> String {
        switch kind {
        case .video: return "film"
        case .audio: return "waveform"
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .other: return "doc"
        }
    }
}

/// Finder-style thumbnail via QuickLook, with an SF Symbol while loading or when there is none.
struct FileThumbnail: View {
    let url: URL
    var size: CGSize = CGSize(width: 52, height: 32)
    /// Grows to the width it's given instead of staying `size` wide.
    var fills = false
    @State private var image: NSImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.field)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .allowsHitTesting(false)
            } else {
                Image(systemName: ToolIcon.symbol(for: FileKind.of(url)))
                    .foregroundStyle(.quiet)
            }
        }
        .frame(minWidth: fills ? 0 : size.width, maxWidth: fills ? .infinity : size.width, minHeight: size.height, maxHeight: size.height)
        .clipShape(RoundedRectangle(cornerRadius: size.height > 60 ? Theme.tileRadius : 6, style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: size, scale: displayScale,
                                                       representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                image = rep.nsImage
            }
        }
    }
}

/// Open panels for files and folders.
@MainActor
enum OpenPanel {
    static func chooseFiles(message: String = "Choose files or folders") -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = message
        panel.prompt = "Add"
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func chooseFolder(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = message
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// "3 videos · 501.7 MB", "1 PDF · 2.1 MB", "4 files · 80 MB".
enum FileSummary {
    static func describe(_ urls: [URL]) -> String {
        guard !urls.isEmpty else { return "No files" }
        let total = urls.reduce(Int64(0)) { $0 + ByteSize.of($1) }
        return "\(countText(urls)), \(ByteSize.format(total))"
    }

    static func countText(_ urls: [URL]) -> String {
        let kinds = Set(urls.map(FileKind.of))
        let n = urls.count
        guard kinds.count == 1, let kind = kinds.first else { return n == 1 ? "1 file" : "\(n) files" }
        switch kind {
        case .video: return n == 1 ? "1 video" : "\(n) videos"
        case .image: return n == 1 ? "1 image" : "\(n) images"
        case .pdf: return n == 1 ? "1 PDF" : "\(n) PDFs"
        case .audio: return n == 1 ? "1 audio file" : "\(n) audio files"
        case .other: return n == 1 ? "1 file" : "\(n) files"
        }
    }

    /// Capitalised noun for button labels: "Videos", "Images", "PDFs", "Files".
    static func noun(_ urls: [URL]) -> String {
        let kinds = Set(urls.map(FileKind.of))
        let one = urls.count == 1
        guard kinds.count == 1, let kind = kinds.first else { return one ? "File" : "Files" }
        switch kind {
        case .video: return one ? "Video" : "Videos"
        case .image: return one ? "Image" : "Images"
        case .pdf: return one ? "PDF" : "PDFs"
        case .audio: return one ? "Audio File" : "Audio Files"
        case .other: return one ? "File" : "Files"
        }
    }
}

/// Display name for a tool or shortcut id ("heic-to-jpg" → "HEIC to JPG").
enum ToolNames {
    static func name(for id: String) -> String {
        if let feature = AppFeatures.descriptor(id) { return feature.name }
        if let s = ToolRegistry.shortcuts.first(where: { $0.id == id }) { return s.name }
        return ToolRegistry.tool(id: id)?.descriptor.name ?? id
    }

    /// The tool a shortcut id opens.
    static func toolID(for id: String) -> String {
        ToolRegistry.shortcuts.first(where: { $0.id == id })?.toolID ?? id
    }
}

// MARK: - Theme

/// The app's colours and shapes. The accent follows the chosen theme (Settings › Themes), not the
/// system accent, so the app keeps its look whatever accent colour the user picked in System Settings.
enum Theme {
    /// Buttons, selection, links.
    static var accent: Color { ThemeStore.shared.theme.accent }
    /// Text and symbols on the accent: white on the deep light-mode accent, near-black on the bright dark-mode one.
    static let onAccent = Color.dynamic(light: 0xFFFFFF, dark: 0x08190F)
    /// The theme's gradient for chart highlights and icons.
    static var accentGradient: LinearGradient { ThemeStore.shared.theme.gradient }
    /// Very light tint of the accent for selected rows and soft fills.
    static var mint: Color { ThemeStore.shared.theme.tint }
    /// The window behind the panes.
    static var ground: Color { ThemeStore.shared.theme.ground }
    /// Panes and cards.
    static var card: Color { ThemeStore.shared.theme.panel }
    /// Tiles and rows inside a pane.
    static var field: Color { ThemeStore.shared.theme.field }
    /// Sunken tracks: search fields, segmented controls.
    static var well: Color { ThemeStore.shared.theme.well }
    static var stage: LinearGradient { ThemeStore.shared.theme.stage }
    /// The star of a favourite, on glass and on a white card.
    static let star = Color(hex: 0xFFD451)
    static let starOnCard = Color(hex: 0xC98A00)
    static let hairline = Color.primary.opacity(0.09)
    /// Bright green for progress and success on the dark stage panel.
    static let stageGreen = Color(hex: 0x4ADE80)

    static let paneRadius: CGFloat = 22
    static let tileRadius: CGFloat = 14
    static let gap: CGFloat = 10
}

/// Filled accent button. (The system prominent style always puts white text on the tint, which
/// can't be read on the bright dark-mode accents.)
struct PrimaryButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: large ? 15 : 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(isEnabled ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.quiet))
            .padding(.horizontal, large ? 18 : 13)
            .frame(maxWidth: large ? .infinity : nil, minHeight: large ? 44 : 28)
            .background(isEnabled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.field), in: Capsule())
            .glassRim(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

/// Buttons on the stage: bright green for the main one, translucent white for the rest.
struct StageButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(primary ? Color(hex: 0x08190F) : .white)
            .padding(.horizontal, 15)
            .frame(minHeight: 34)
            .background(primary ? Theme.stageGreen : Color.white.opacity(0.2), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(primary ? 0 : 0.3)))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

/// Text button in the accent colour.
struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.accent)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// Square icon button for pane headers.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.quiet)
            .frame(width: 28, height: 28)
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.05), in: Circle())
            .contentShape(Rectangle())
    }
}

/// Pill-shaped segmented control.
struct PillPicker<Value: Hashable>: View {
    let label: String
    let items: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.value) { item in
                let on = item.value == selection
                Button { selection = item.value } label: {
                    Text(item.title)
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.quiet))
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(on ? Color.dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, darkAlpha: 0.2) : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.well, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Distances every screen shares.
enum WorkbenchLayout {
    static let leading: CGFloat = 26
    static let trailing: CGFloat = 20
    static let bottom: CGFloat = 20
    static let sideWidth: CGFloat = 300
    /// Where a screen's own content starts, under the logo.
    static let top = Theme.gap + WindowButtons.rowHeight
}

/// A screen: the logo row, then its content.
struct ScreenColumn<Content: View, Accessory: View>: View {
    @ViewBuilder let content: Content
    /// Shown in the logo row, left of where the search field floats (Home's "saved this month").
    @ViewBuilder var accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TitleRow { accessory }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.leading, WorkbenchLayout.leading)
        .padding(.trailing, WorkbenchLayout.trailing)
        .padding(.bottom, WorkbenchLayout.bottom)
    }
}

extension ScreenColumn where Accessory == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
        self.accessory = EmptyView()
    }
}

/// The two-part layout every screen shares: a wide centre and a slightly darker side panel.
struct Workbench<Center: View, Side: View, Accessory: View>: View {
    @ViewBuilder let center: Center
    @ViewBuilder let side: Side
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 0) {
            ScreenColumn { VStack(spacing: 0) { center } } accessory: { accessory }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 0) { side }
                .frame(width: WorkbenchLayout.sideWidth)
                .frame(maxHeight: .infinity)
                .background(Color.black.opacity(0.16))
        }
    }
}

extension Workbench where Accessory == EmptyView {
    init(@ViewBuilder center: () -> Center, @ViewBuilder side: () -> Side) {
        self.center = center()
        self.side = side()
        self.accessory = EmptyView()
    }
}

/// The big area in the centre of Home and tool screens: a picture of the file on a blurred copy
/// of itself, or the theme's deep gradient when there's nothing to show yet.
struct StageBackground: View {
    let url: URL?

    var body: some View {
        ZStack {
            StageLight()
            if let url { StageImage(url: url).id(url) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StageImage: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        GeometryReader { geo in
            if let image {
                ZStack {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 40, opaque: true)
                        .overlay(Color.black.opacity(0.35))
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            } else {
                Image(systemName: ToolIcon.symbol(for: FileKind.of(url)))
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .clipped()
        .task {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 1200, height: 900), scale: 1,
                                                       representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// The drop target: a sheet of glass floating on the stage.
struct StageDrop: View {
    let title: String
    let detail: String
    let targeted: Bool
    let onChoose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous)
        ViewThatFits(in: .vertical) {
            VStack(spacing: 10) {
                icon(72).padding(.bottom, 4)
                words(.center)
                chooseButton.padding(.top, 8)
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
            HStack(spacing: 18) {
                icon(60)
                VStack(alignment: .leading, spacing: 8) {
                    words(.leading)
                    chooseButton.padding(.top, 2)
                }
            }
            .padding(24)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [.white.opacity(targeted ? 0.36 : 0.22), .white.opacity(targeted ? 0.26 : 0.14)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.12), .white.opacity(0.3)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .contentShape(Rectangle())
        .overlay(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.9 : 0), lineWidth: 2.5))
    }

    private func icon(_ size: CGFloat) -> some View {
        Image(systemName: "tray.and.arrow.down").font(.system(size: size * 0.42, weight: .light))
            .frame(width: size, height: size)
            .background(.white.opacity(0.16), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.35)))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func words(_ alignment: TextAlignment) -> some View {
        Text(title).font(.system(size: 26, weight: .semibold)).multilineTextAlignment(alignment)
        Text(detail).font(.system(size: 14)).multilineTextAlignment(alignment).foregroundStyle(.white.opacity(0.92))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 400, alignment: alignment == .center ? .center : .leading)
    }

    private var chooseButton: some View {
        Button("Choose Files…", action: onChoose).buttonStyle(WhiteButtonStyle())
    }
}

/// White button for the stage's drop area.
struct WhiteButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color(hex: 0x12261C))
            .padding(.horizontal, 18)
            .frame(minHeight: 38)
            .background(.white, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Rectangle())
    }
}

/// A large rounded number with a small unit: "183.8 MB".
struct BigNumber: View {
    let text: String
    var size: CGFloat = 48

    var body: some View {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(parts.first ?? text)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
            if parts.count > 1 {
                Text(parts[1]).font(.system(size: max(13, size * 0.3), weight: .medium)).opacity(0.75)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

extension View {
    /// Grouped settings form on the app's own panel colour.
    func settingsForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .padding(.vertical, 8)
            .background(GlassBackdrop(dense: true))
    }
}

extension String {
    /// Tool notes as a sentence for people: "20 MB" lists and size changes without symbols between them.
    var plainText: String {
        replacingOccurrences(of: " · ", with: ", ")
            .replacingOccurrences(of: " → ", with: " to ")
            .replacingOccurrences(of: " (VideoToolbox)", with: "")
    }
}
