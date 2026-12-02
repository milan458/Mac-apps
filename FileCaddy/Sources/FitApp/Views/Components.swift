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

/// Small green "Free" capsule for tools in the free-forever tier.
struct FreeBadge: View {
    var body: some View {
        Text("Free")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.green)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.green.opacity(0.15), in: Capsule())
            .accessibilityLabel("Free tool")
    }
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
        case "convert-subtitles": return "captions.bubble"
        case "shift-subtitles": return "clock.arrow.2.circlepath"
        case "compress-images": return "photo"
        case "convert-images", "heic-to-jpg": return "photo.on.rectangle"
        case "resize-images": return "arrow.up.left.and.arrow.down.right"
        case "remove-background": return "person.crop.rectangle"
        case "extract-text": return "text.viewfinder"
        case "remove-metadata": return "location.slash"
        // Launch batch C
        case "watermark": return "c.circle"
        case "crop-images": return "crop"
        case "rotate-flip-images": return "rotate.right"
        case "combine-images": return "rectangle.split.2x2"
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
        case "extract-pdf-images": return "photo.artframe"
        // Launch batch E
        case "batch-rename": return "character.cursor.ibeam"
        case "file-checksums": return "number.square"
        case "split-join-files": return "square.split.2x1"
        case "fix-file-dates": return "calendar.badge.clock"
        case "organize-files": return "folder.badge.gearshape"
        case "merge-csv": return "tablecells"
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
    @State private var image: NSImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(.quaternary)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: ToolIcon.symbol(for: FileKind.of(url)))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 5))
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
        return "\(countText(urls)) · \(ByteSize.format(total))"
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
        if let s = ToolRegistry.shortcuts.first(where: { $0.id == id }) { return s.name }
        return ToolRegistry.tool(id: id)?.descriptor.name ?? id
    }

    static func isFree(_ id: String) -> Bool {
        ToolRegistry.tool(id: id)?.descriptor.isFree ?? false
    }

    /// The tool a shortcut id opens.
    static func toolID(for id: String) -> String {
        ToolRegistry.shortcuts.first(where: { $0.id == id })?.toolID ?? id
    }
}

// MARK: - Theme: white and green, glass

/// Brand colours. The accent follows the chosen theme (Settings › Themes), not the system accent,
/// so the app keeps its look whatever accent colour the user picked in System Settings.
enum Theme {
    /// Buttons, selection, links. Dark enough for white text on it in light mode.
    static var accent: Color { ThemeStore.shared.theme.accent }
    /// The theme's gradient (lighter top, deeper bottom) for primary buttons, chart highlights and icons.
    static var accentGradient: LinearGradient { ThemeStore.shared.theme.gradient }
    /// Very light tint of the accent for selected rows and soft fills.
    static var mint: Color { ThemeStore.shared.theme.tint }
/// The window ground behind the glass: near-white with a hint of green (near-black at night).
    static let ground = Color.dynamic(light: 0xFFFFFF, dark: 0x1C1D1F)
    /// Card surfaces on the ground.
    static let card = Color.dynamic(light: 0xFFFFFF, dark: 0x26282B)
    /// Hairline borders around cards.
    static let hairline = Color.primary.opacity(0.09)
}

/// The soft white-and-mint field the glass panels float on. Glass needs something behind it.
struct GlassBackdrop: View {
    var body: some View {
        ZStack {
            Theme.ground
            Circle()
                .fill(Theme.mint.opacity(0.9))
                .frame(width: 520, height: 520)
                .blur(radius: 120)
                .offset(x: 260, y: -260)
            Circle()
                .fill(Theme.accent.opacity(0.12))
                .frame(width: 420, height: 420)
                .blur(radius: 140)
                .offset(x: -300, y: 320)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// A frosted glass panel: translucent material, a bright top edge like light catching glass,
/// a soft shadow. On macOS 26, when built with Xcode 26, it uses Apple's Liquid Glass instead.
struct GlassCard: ViewModifier {
    var radius: CGFloat = 16
    var tint: Color? = nil

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(tint.map { Glass.regular.tint($0.opacity(0.25)) } ?? .regular, in: shape)
        } else {
            fallback(content, shape)
        }
        #else
        fallback(content, shape)
        #endif
    }

    private func fallback(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content
            .background((tint ?? .clear).opacity(0.10), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(0.07), radius: 18, x: 0, y: 8)
    }
}

extension View {
    /// Frosted glass panel (see GlassCard).
    func glassCard(radius: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(GlassCard(radius: radius, tint: tint))
    }
}
