import FitCore
import SwiftUI

/// The website's tool icons (site/build.mjs: ICON_OBJ, ICON_COLORS, ACT_PATH, ACTION), drawn natively:
/// a squircle in the colour of the kind of file, a white object for that kind, a highlight across the
/// top, and a round badge at the bottom right holding what the tool does.
struct ToolArt: View {
    let toolID: String
    var size: CGFloat = 48

    var body: some View {
        let category = KindStyle.category(forTool: toolID)
        ToolArtCanvas(category: category, action: ToolArtData.action(for: toolID))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The kind's squircle and object with no action badge: for category tabs and section headers.
struct CategoryArt: View {
    let category: ToolCategory
    var size: CGFloat = 22

    var body: some View {
        ToolArtCanvas(category: category, action: nil)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct ToolArtCanvas: View {
    let category: ToolCategory
    let action: String?

    var body: some View {
        let shapes = ToolArtData.object(category)
        let actionGlyph = action.map(ToolArtData.actionPath)
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 100
            let colors = ToolArtData.colors(category)
            let square = CGRect(x: 4 * s, y: 4 * s, width: 92 * s, height: 92 * s)
            let radius = 25 * s
            // Shadow, body, top highlight.
            ctx.fill(Path(roundedRect: square.offsetBy(dx: 0, dy: 2 * s), cornerRadius: radius, style: .continuous),
                     with: .color(.black.opacity(0.16)))
            let body = Path(roundedRect: square, cornerRadius: radius, style: .continuous)
            ctx.fill(body, with: .linearGradient(Gradient(colors: [colors.top, colors.bottom]),
                                                 startPoint: CGPoint(x: 0, y: square.minY), endPoint: CGPoint(x: 0, y: square.maxY)))
            ctx.fill(body, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.45), location: 0), .init(color: .white.opacity(0), location: 0.5)]),
                                                 startPoint: CGPoint(x: 0, y: square.minY), endPoint: CGPoint(x: 0, y: square.maxY)))
            // The object for the kind of file, nudged up and left to leave room for the badge.
            let place = CGAffineTransform(scaleX: s, y: s).translatedBy(x: actionGlyph == nil ? 4 : -4, y: actionGlyph == nil ? -1 : -3)
            ctx.fill(shapes.object.applying(CGAffineTransform(translationX: 1.5, y: 3).concatenating(place)), with: .color(.black.opacity(0.15)))
            ctx.fill(shapes.object.applying(place), with: .color(.white))
            ctx.fill(shapes.detail.applying(place), with: .color(colors.bottom.opacity(0.85)))
            guard let actionGlyph else { return }
            // The action badge.
            let badge = CGRect(x: 52 * s, y: 52 * s, width: 38 * s, height: 38 * s)
            ctx.fill(Path(ellipseIn: badge.offsetBy(dx: 0, dy: 2 * s)), with: .color(.black.opacity(0.2)))
            ctx.fill(Path(ellipseIn: badge), with: .linearGradient(Gradient(colors: [colors.badgeTop, colors.badgeBottom]),
                                                                   startPoint: badge.origin, endPoint: CGPoint(x: badge.maxX, y: badge.maxY)))
            ctx.stroke(Path(ellipseIn: badge), with: .color(.white), lineWidth: 3 * s)
            let glyph = actionGlyph
                .applying(CGAffineTransform(scaleX: 0.9 * s, y: 0.9 * s).concatenating(CGAffineTransform(translationX: 60.2 * s, y: 60.2 * s)))
            ctx.stroke(glyph, with: .color(.white), style: StrokeStyle(lineWidth: 2.6 * 0.9 * s, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Paths and colours copied from the website, so the app and the site show the same icon for a tool.
enum ToolArtData {
    struct Colors {
        let top: Color, bottom: Color, badgeTop: Color, badgeBottom: Color
    }

    static func colors(_ category: ToolCategory) -> Colors {
        let hex: (UInt32, UInt32, UInt32, UInt32)
        switch category {
        case .video: hex = (0xFFA074, 0xE8452A, 0xFF7A59, 0x8E2410)
        case .audio: hex = (0xFFD666, 0xF08A00, 0xFFAE3D, 0x8A4500)
        case .images: hex = (0x7CD0FF, 0x1F7FE0, 0x4DA8FF, 0x0B3F86)
        case .pdf: hex = (0xCDB0FF, 0x7C3AED, 0xA378FF, 0x3D158C)
        case .files: hex = (0x6FEAD6, 0x0F9488, 0x3BCBB6, 0x0A4E47)
        }
        return Colors(top: Color(hex: hex.0), bottom: Color(hex: hex.1), badgeTop: Color(hex: hex.2), badgeBottom: Color(hex: hex.3))
    }

    private static let objects: [ToolCategory: (String, String)] = [
        .video: ("M22 30h48a7 7 0 0 1 7 7v28a7 7 0 0 1-7 7H22a7 7 0 0 1-7-7V37a7 7 0 0 1 7-7z",
                 "M20 34h5v4h-5zM31 34h5v4h-5zM42 34h5v4h-5zM53 34h5v4h-5zM64 34h5v4h-5zM20 64h5v4h-5zM31 64h5v4h-5zM42 64h5v4h-5zM40 44l12 7-12 7z"),
        .audio: ("M22 26h48a7 7 0 0 1 7 7v36a7 7 0 0 1-7 7H22a7 7 0 0 1-7-7V33a7 7 0 0 1 7-7z",
                 "M23 47h4v10h-4zM31 41h4v22h-4zM39 35h4v34h-4zM47 43h4v18h-4zM55 38h4v28h-4zM63 46h4v12h-4z"),
        .images: ("M24 24h44a7 7 0 0 1 7 7v42a7 7 0 0 1-7 7H24a7 7 0 0 1-7-7V31a7 7 0 0 1 7-7z",
                  "M22 70l15-17 11 11 8-8 15 14zM58 36a6 6 0 1 1 0 .1z"),
        .pdf: ("M29 16h28l17 17v47a6 6 0 0 1-6 6H29a6 6 0 0 1-6-6V22a6 6 0 0 1 6-6z",
               "M57 16v13a4 4 0 0 0 4 4h13zM30 44h30v4H30zM30 53h30v4H30zM30 62h20v4H30z"),
        .files: ("M15 33a6 6 0 0 1 6-6h18l7 7h29a6 6 0 0 1 6 6v32a6 6 0 0 1-6 6H21a6 6 0 0 1-6-6z", "M15 43h66v4H15z"),
    ]

    static let actionPaths: [String: String] = [
        "compress": "M4 4l5 5M9 4v5H4M20 20l-5-5M15 20v-5h5", "convert": "M4 8h14l-3-3M20 16H6l3 3",
        "trim": "M6 9a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM6 21a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8.5 7.5L20 18M8.5 16.5L20 6",
        "crop": "M6 2v16h16M2 6h16v16", "loop": "M17 2l3 3-3 3M4 11V9a4 4 0 0 1 4-4h12M7 22l-3-3 3-3M20 13v2a4 4 0 0 1-4 4H4",
        "record": "M12 12m-8 0a8 8 0 1 0 16 0a8 8 0 1 0-16 0M12 12m-3.5 0a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0-7 0",
        "split": "M12 3v18M6 8l-4 4 4 4M18 8l4 4-4 4", "rotate": "M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5",
        "grid": "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z", "info": "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M12 16v-5M12 8h.01",
        "cc": "M3 5h18v14H3zM7 12h4M13 12h4M7 15h10", "clock": "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M12 7v5l3 2",
        "extract": "M12 15V3M7 8l5-5 5 5M5 14v6h14v-6", "text": "M4 6h16M4 10h16M4 14h11M4 18h7",
        "merge": "M6 3v4a6 6 0 0 0 6 6 6 6 0 0 1 6 6v2M18 3v4a6 6 0 0 1-6 6", "wand": "M4 20L14 10M15 4v3M19 8h-3M18.5 4.5l-2 2M11 4l1 2M20 12l-2-1",
        "letter": "M5 19L12 4l7 15M8 13h8", "tagoff": "M3 3l18 18M7 3h6l8 8-4 4M3 7v6l8 8 3-3", "drop": "M12 3l6 7a7 7 0 1 1-12 0z",
        "combine": "M3 4h8v16H3zM13 4h8v7h-8zM13 13h8v7h-8z", "sign": "M3 21h18M15 4l5 5L9 20H4v-5z",
        "lock": "M5 11h14v10H5zM8 11V7a4 4 0 0 1 8 0v4", "search": "M10.5 10.5m-6.5 0a6.5 6.5 0 1 0 13 0a6.5 6.5 0 1 0-13 0M21 21l-5.5-5.5",
        "redact": "M4 7h16M4 12h10M4 17h13", "check": "M4 12l5 5L20 6", "hash": "M4 9h16M4 15h16M10 3L8 21M16 3l-2 18",
        "half": "M12 3a9 9 0 1 0 0 18zM12 3a9 9 0 0 1 0 18", "globe": "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18",
        "rename": "M4 20h4L19 9l-4-4L4 16zM13 7l4 4", "shield": "M12 2l8 3v6c0 5-3.5 9-8 11-4.5-2-8-6-8-11V5zM9 12l2 2 4-4",
        "cal": "M3 5h18v16H3zM3 10h18M8 3v4M16 3v4", "tree": "M4 4h6v5H4zM14 15h6v5h-6zM14 4h6v5h-6zM7 9v8.5h7M10 6.5h4",
        "table": "M3 4h18v16H3zM3 10h18M3 15h18M10 4v16", "pages": "M8 3h12v14H8zM4 7v14h12", "plus": "M12 5v14M5 12h14",
        "speed": "M12 13l4-4M4 17a9 9 0 1 1 16 0", "sound": "M4 9v6h4l5 4V5L8 9zM17 9a4 4 0 0 1 0 6",
        "phone": "M8 2h8a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zM10 18h4",
        "snip": "M3 8V3h5M16 3h5v5M21 16v5h-5M8 21H3v-5", "clip": "M20 11l-8 8a5 5 0 0 1-7-7l8.5-8.5a3.5 3.5 0 0 1 5 5L10 17a2 2 0 0 1-3-3l7.5-7.5",
        "download": "M12 3v12M7 10l5 5 5-5M5 21h14",
        "play": "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M10 8.5v7l6-3.5z", "audiosync": "M3 9v6h3l4 4V5L6 9zM14 12h7M18 9l3 3-3 3",
        "ccout": "M3 3h18v11H3zM7 8.5h4M13 8.5h4M12 17v5M9 19l3 3 3-3",
        "translate": "M3 5h8M7 3v2M4.5 5c.5 3 2.5 5.5 6 7M9.5 5c-.5 3-2.5 5.5-6 7M13 21l4-10 4 10M14.5 17.5h5",
        "tag": "M3 3h8l10 10-8 8L3 11zM7.5 7.5h.01", "bell": "M6 16v-5a6 6 0 0 1 12 0v5l2 2H4zM10 21h4",
        "speak": "M3 9v6h4l5 4V5L7 9zM15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13",
        "book": "M4 4h6a2 2 0 0 1 2 2v14a2 2 0 0 0-2-2H4zM20 4h-6a2 2 0 0 0-2 2v14a2 2 0 0 1 2-2h6z",
        "scan": "M3 8V3h5M16 3h5v5M21 16v5h-5M8 21H3v-5M3 12h18", "sparkle": "M12 3l2 6 6 2-6 2-2 6-2-6-6-2 6-2zM19 3v4M17 5h4",
        "interleave": "M4 3h7v8H4zM13 13h7v8h-7zM15 4h3a2 2 0 0 1 2 2v3l-2-2M9 20H6a2 2 0 0 1-2-2v-3l2 2",
        "resize": "M3 9h12v12H3zM14 3h7v7M21 3l-8 8", "booklet": "M12 6c-2-2-5-2-9-2v15c4 0 7 0 9 2 2-2 5-2 9-2V4c-4 0-7 0-9 2zM12 6v15",
        "print": "M6 9V3h12v6M6 18H3V9h18v9h-3M6 14h12v7H6z",
        "face": "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M9 10h.01M15 10h.01M8.5 15a4 4 0 0 0 7 0",
        "upscale": "M14 10l6-6M15 4h5v5M10 14l-6 6M4 15v5h5", "qr": "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2h-2zM18 18h2v2h-2z",
        "codescan": "M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3M7 12h10",
        "markdown": "M3 6h18v12H3zM6 15V9l2.5 3L11 9v6M16 9v6M13.5 12.5L16 15l2.5-2.5",
        "slides": "M3 4h18v12H3zM12 16v4M8 20h8",
        "tidy": "M10 3l2 5 5 2-5 2-2 5-2-5-5-2 5-2zM18 14l1 2 2 1-2 1-1 2-1-2-2-1 2-1z",
        "code": "M8 7l-5 5 5 5M16 7l5 5-5 5M14 4l-4 16",
        "braces": "M8 4H7a2 2 0 0 0-2 2v4l-2 2 2 2v4a2 2 0 0 0 2 2h1M16 4h1a2 2 0 0 1 2 2v4l2 2-2 2v4a2 2 0 0 1-2 2h-1",
        "person": "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0",
        "wave": "M3 11v2M7 8v8M11 4v16M15 7v10M19 10v4", "level": "M3 5h18M6 9v10M10 9v10M14 9v10M18 9v10",
        "close": "M3 12h6M15 12h6M6 9l3 3-3 3M18 9l-3 3 3 3M12 5v14",
        "archive": "M3 4h18v5H3zM5 9v11h14V9M10 13h4",
        "dupes": "M8 8h12v12H8zM4 16V4h12M11 14l2 2 4-4",
        "eye": "M2 12C4.5 7.5 8 5 12 5C16 5 19.5 7.5 22 12C19.5 16.5 16 19 12 19C8 19 4.5 16.5 2 12zM12 12m-3 0a3 3 0 1 0 6 0a3 3 0 1 0-6 0",
        "clipboard": "M9 3h6v3H9zM7 4.5H5V21h14V4.5h-2M9 13l3 3 3-3M12 9v7",
        "vector": "M4 18c4-10 12-2 16-12M4 18m-2 0a2 2 0 1 0 4 0a2 2 0 1 0-4 0M20 6m-2 0a2 2 0 1 0 4 0a2 2 0 1 0-4 0",
        "compare": "M3 4h7v16H3zM14 4h7v16h-7zM5 8h3M5 12h3M16 8h3M16 12h3",
        "appicon": "M6 3h12a3 3 0 0 1 3 3v12a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3zM12 8l4 8H8z",
        "textcase": "M3 17L7 7l4 10M4.5 13.5h5M17 11a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM20 11v6",
        // Next 50: week 4
        "passport": "M5 3h14v18H5zM12 12a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM8 18a4 4 0 0 1 8 0",
        "key": "M8 15a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM11 11h10M18 11v3M15 11v2",
        "fillable": "M5 3h14v18H5zM8 8h8M8 12h8M8 16h3M14 16l1.5 1.5L18 15",
        "mail": "M3 6h18v12H3zM3 6l9 7 9-7",
        "database": "M4 6C4 4.3 7.6 3 12 3C16.4 3 20 4.3 20 6C20 7.7 16.4 9 12 9C7.6 9 4 7.7 4 6zM4 6v12C4 19.7 7.6 21 12 21C16.4 21 20 19.7 20 18V6M4 12C4 13.7 7.6 15 12 15C16.4 15 20 13.7 20 12",
        "blurbg": "M12 13a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM6 21a6 6 0 0 1 12 0M3 4h.01M3 9h.01M3 14h.01M21 4h.01M21 9h.01M21 14h.01",
        // Next 50: week 5
        "rewind": "M11 6L4 12l7 6zM20 6l-7 6 7 6z", "eq": "M6 4v16M12 4v16M18 4v16M3.5 8h5M9.5 15h5M15.5 10h5",
        "note": "M9 18V5l11-2v13M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0zM20 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0z",
        "percent": "M19 5L5 19M7 9a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM17 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4z",
        "regex": "M5 18h.01M15 4v9M11 6l8 5M19 6l-8 5", "audiogram": "M3 4h18v16H3zM7 10v4M10 8v8M13 9v6M16 11v2",
        "slideshow": "M3 7h14v12H3zM7 4h14v12M6 16l3.5-4 2.5 3 1.5-2 2.5 3",
        // Next 50: week 1
        "barcode": "M4 5v14M7 5v14M9.5 5v14M13 5v14M15 5v14M18 5v14M20 5v14",
        "toword": "M5 3h9l5 5v13H5zM14 3v5h5M8 12l1.5 6 2.5-4.5 2.5 4.5 1.5-6",
        "count": "M4 7h4M6 5v14M4 19h4M11 9h3a2 2 0 0 1 0 4h-2a2 2 0 0 0 0 4h3M18 9h2v10M17 19h4",
        "base64": "M7 8l-4 4 4 4M17 8l4 4-4 4M10 17h4M12 7v10",
        "uuid": "M4 9h16M4 15h16M10 3L8 21M16 3l-2 18M2 3h3M19 21h3",
    ]

    /// What each tool does, by tool id (the site keys this by tool name). Anything unlisted gets "plus".
    static let actions: [String: String] = [
        "compress-video": "compress", "convert-video": "convert", "trim": "trim", "resize-crop-video": "crop", "video-to-gif": "loop",
        "screen-recording-to-mp4": "record", "split-video": "split", "rotate-flip-video": "rotate", "extract-frames": "grid", "media-info": "info",
        "convert-subtitles": "cc", "shift-subtitles": "clock", "download-video": "download", "extract-audio": "extract", "convert-audio": "convert", "transcribe": "text",
        "compress-audio": "compress", "merge-audio": "merge", "compress-images": "compress", "convert-images": "convert", "heic-to-jpg": "convert",
        "resize-images": "crop", "remove-background": "wand", "extract-text": "letter", "remove-metadata": "tagoff", "images-to-gif": "loop",
        "watermark": "drop", "crop-images": "crop", "rotate-flip-images": "rotate", "combine-images": "combine", "compress-pdf": "compress",
        "merge-pdfs": "merge", "split-pdf": "split", "organize-pages": "pages", "images-to-pdf": "convert", "pdf-to-images": "extract",
        "sign-pdf": "sign", "pdf-password": "lock", "make-searchable": "search", "redact-pdf": "redact", "fill-flatten-forms": "check",
        "add-page-numbers": "hash", "crop-pdf": "crop", "grayscale-pdf": "half", "web-to-pdf": "globe", "extract-pdf-images": "extract",
        "batch-rename": "rename", "file-checksums": "shield", "split-join-files": "split", "fix-file-dates": "cal",
        "organize-files": "tree", "merge-csv": "table", "make-clips": "phone", "snip-screen": "snip", "web-clipper": "clip",
        "burn-subtitles": "cc", "merge-videos": "merge", "change-speed": "speed", "replace-audio": "sound",
        "gif-to-video": "play", "fix-audio-sync": "audiosync", "loop-video": "loop", "extract-subtitles": "ccout", "translate-subtitles": "translate",
        "edit-audio-tags": "tag", "ringtone-maker": "bell", "text-to-speech": "speak", "make-audiobook": "book",
        "scan-document": "scan", "clean-up-scans": "sparkle", "combine-odd-even": "interleave", "change-page-size": "resize",
        "pdf-booklet": "booklet", "batch-print": "print",
        "blur-faces": "face", "redact-image": "redact", "upscale-image": "upscale", "compress-gif": "compress", "qr-code-maker": "qr",
        "scan-codes": "codescan",
        "convert-documents": "convert", "markdown-to-pdf": "markdown", "convert-to-markdown": "markdown", "compress-office": "compress",
        "convert-iwork": "slides", "epub-to-pdf": "book",
        "convert-spreadsheets": "convert", "split-csv": "split", "clean-up-csv": "tidy", "convert-data-formats": "code",
        "open-large-csv": "search", "convert-contacts": "person", "json-formatter": "braces",
        "clean-up-audio": "wave", "normalise-loudness": "level", "split-audio": "split", "remove-silences": "close",
        "zip-unzip": "archive", "find-duplicate-files": "dupes", "watched-folders": "eye", "optimise-copied-images": "clipboard",
        // Next 50: week 2
        "edit-pdf": "rename", "vocal-remover": "speak", "bpm-key-finder": "speed", "signature-maker": "sign", "colour-picker": "drop",
        "placeholder-maker": "text", "timestamp-converter": "clock",
        // Next 50: week 3
        "remove-video-background": "person", "record-screen": "record", "image-to-svg": "vector", "edit-gif": "loop",
        "icon-maker": "appicon", "compare-documents": "compare", "clean-up-text": "textcase",
        "remove-object": "sparkle", "convert-fonts": "convert", "add-subtitle-track": "cc", "watermark-video": "drop",
        "beautify-images": "crop", "side-by-side-video": "combine", "live-photo-to-video": "play", "find-large-files": "search",
        // Next 50: week 4
        "passport-photo": "passport", "enhance-photos": "sparkle", "split-image": "grid", "pdf-to-excel": "table",
        "pdf-to-powerpoint": "slides", "pdf-to-epub": "book", "jwt-decoder": "key",
        // Next 50: week 6
        "blur-background": "blurbg", "make-pdf-fillable": "fillable", "email-to-pdf": "mail", "translate-documents": "translate",
        "merge-word-documents": "merge", "open-winmail-dat": "mail", "open-sqlite": "database",
        // Next 50: week 5
        "reverse-media": "rewind", "audiogram": "audiogram", "photos-to-video": "slideshow", "audio-eq": "eq", "change-pitch": "note",
        "url-encode": "percent", "regex-tester": "regex",
        // Next 50: week 1
        "pdf-to-word": "toword", "word-to-pdf": "convert", "barcode-maker": "barcode", "word-counter": "count",
        "powerpoint-to-pdf": "slides", "excel-to-pdf": "table", "base64": "base64", "uuid-generator": "uuid",
    ]

    static func action(for toolID: String) -> String { actions[toolID] ?? "plus" }

    @MainActor private static var cache: [String: Path] = [:]

    @MainActor static func object(_ category: ToolCategory) -> (object: Path, detail: Path) {
        let pair = objects[category] ?? objects[.files]!
        return (path(pair.0), path(pair.1))
    }

    @MainActor static func actionPath(_ action: String) -> Path { path(actionPaths[action] ?? actionPaths["plus"]!) }

    @MainActor static func path(_ d: String) -> Path {
        if let p = cache[d] { return p }
        let p = SVGPath.parse(d)
        cache[d] = p
        return p
    }
}

/// A small SVG path-data reader: M L H V C A Z, absolute and relative, with implicit repeats.
/// Enough for the website's icon paths; arcs become cubic curves.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        var tokens = Tokens(d)
        var current = CGPoint.zero
        var start = CGPoint.zero
        var command: Character = "M"
        while let next = tokens.peekCommand() ?? (tokens.hasNumber ? command : nil) {
            if tokens.peekCommand() != nil { tokens.skipCommand() }
            command = next
            let relative = command.isLowercase
            func point() -> CGPoint? {
                guard let x = tokens.number(), let y = tokens.number() else { return nil }
                return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }
            switch command.uppercased().first! {
            case "M":
                guard let p = point() else { return path }
                path.move(to: p)
                current = p
                start = p
                command = relative ? "l" : "L" // further pairs are lines
            case "L":
                guard let p = point() else { return path }
                path.addLine(to: p)
                current = p
            case "H":
                guard let x = tokens.number() else { return path }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
            case "V":
                guard let y = tokens.number() else { return path }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
            case "C":
                guard let c1 = point(), let c2 = point(), let p = point() else { return path }
                path.addCurve(to: p, control1: c1, control2: c2)
                current = p
            case "A":
                guard let rx = tokens.number(), let ry = tokens.number(), tokens.number() != nil,
                      let large = tokens.flag(), let sweep = tokens.flag(), let p = point() else { return path }
                addArc(&path, from: current, to: p, radius: (rx + ry) / 2, large: large, sweep: sweep)
                current = p
            case "Z":
                path.closeSubpath()
                current = start
            default:
                return path
            }
        }
        return path
    }

    /// An SVG arc (circular, no rotation) as cubic curves.
    private static func addArc(_ path: inout Path, from p1: CGPoint, to p2: CGPoint, radius: CGFloat, large: Bool, sweep: Bool) {
        guard radius > 0, p1 != p2 else { path.addLine(to: p2); return }
        var r = radius
        let x1 = (p1.x - p2.x) / 2, y1 = (p1.y - p2.y) / 2
        let lambda = (x1 * x1 + y1 * y1) / (r * r)
        if lambda > 1 { r *= lambda.squareRoot() }
        let sign: CGFloat = large != sweep ? 1 : -1
        let num = max(0, r * r * r * r - r * r * y1 * y1 - r * r * x1 * x1)
        let den = r * r * y1 * y1 + r * r * x1 * x1
        let coef = sign * (num / den).squareRoot()
        let cxp = coef * y1, cyp = -coef * x1
        let cx = cxp + (p1.x + p2.x) / 2, cy = cyp + (p1.y + p2.y) / 2
        let a1 = atan2((y1 - cyp) / r, (x1 - cxp) / r)
        let a2 = atan2((-y1 - cyp) / r, (-x1 - cxp) / r)
        var delta = a2 - a1
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }
        let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / CGFloat(segments)
        let k = 4.0 / 3.0 * tan(step / 4)
        var a = a1
        for _ in 0..<segments {
            let b = a + step
            let s0 = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
            let e = CGPoint(x: cx + r * cos(b), y: cy + r * sin(b))
            let c1 = CGPoint(x: s0.x - k * r * sin(a), y: s0.y + k * r * cos(a))
            let c2 = CGPoint(x: e.x + k * r * sin(b), y: e.y - k * r * cos(b))
            path.addCurve(to: e, control1: c1, control2: c2)
            a = b
        }
    }

    private struct Tokens {
        let chars: [Character]
        var i = 0
        init(_ s: String) { chars = Array(s) }

        mutating func skipSpace() {
            while i < chars.count, chars[i] == " " || chars[i] == "," || chars[i] == "\n" { i += 1 }
        }

        mutating func peekCommand() -> Character? {
            skipSpace()
            guard i < chars.count, chars[i].isLetter, chars[i] != "e" else { return nil }
            return chars[i]
        }

        mutating func skipCommand() { i += 1 }

        var hasNumber: Bool {
            mutating get {
                skipSpace()
                guard i < chars.count else { return false }
                return chars[i].isNumber || chars[i] == "-" || chars[i] == "." || chars[i] == "+"
            }
        }

        /// Arc flags may be written without separators ("a1 1 0 011 1").
        mutating func flag() -> Bool? {
            skipSpace()
            guard i < chars.count, chars[i] == "0" || chars[i] == "1" else { return nil }
            defer { i += 1 }
            return chars[i] == "1"
        }

        mutating func number() -> CGFloat? {
            skipSpace()
            var s = ""
            var seenDot = false
            if i < chars.count, chars[i] == "-" || chars[i] == "+" { s.append(chars[i]); i += 1 }
            while i < chars.count {
                let c = chars[i]
                if c.isNumber { s.append(c) } else if c == ".", !seenDot { seenDot = true; s.append(c) } else { break }
                i += 1
            }
            return Double(s).map { CGFloat($0) }
        }
    }
}
