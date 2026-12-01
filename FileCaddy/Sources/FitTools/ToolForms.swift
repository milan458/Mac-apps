import FitCore
import Foundation

/// The options form of every tool: which option keys appear, how they're edited, and in what
/// words. Keys and values match each tool's `Options` struct in FitTools exactly
/// (ToolFormsTests checks this against the real defaults and decoders).
public enum ToolForms {
    public static func fields(for toolID: String) -> [OptionField] {
        switch toolID {
        // MARK: Video
        case "compress-video":
            return [
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.video),
                            help: "Each video comes out under this size. Long videos get a lower resolution to stay sharp."),
                OptionField("quality", "Strength", .choice(qualityLevels),
                            visibleWhen: nil),
                OptionField("stripMetadata", "Remove location and other metadata", .toggle),
                OptionField("removeAudio", "Remove audio", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
                OptionField("container", "File type", .choice(videoContainers), advanced: true),
                OptionField("maxShortSide", "Maximum height", .integer(range: 144...4320, unit: "px", optional: true),
                            help: "Shorter side of the frame, e.g. 1080 for 1080p. Empty keeps the original.", advanced: true),
                OptionField("maxFrameRate", "Maximum frame rate", .integer(range: 1...120, unit: "fps", optional: true),
                            help: "Empty keeps the original frame rate.", advanced: true),
            ]
        case "convert-video":
            return [
                OptionField("mode", "Convert", .choice([
                    .init("fast", "Fast (no re-encode)"),
                    .init("compatible", "Plays everywhere (H.264)"),
                    .init("hevc", "Smaller (HEVC)"),
                ]), help: "Fast only changes the container and keeps the quality exactly; it falls back to re-encoding when it has to."),
                OptionField("container", "File type", .choice(videoContainers)),
                OptionField("removeAudio", "Remove audio", .toggle),
                OptionField("stripMetadata", "Remove location and other metadata", .toggle, advanced: true),
            ]
        case "trim":
            return [
                OptionField("start", "Start at", .text(placeholder: "e.g. 0:05 (empty = beginning)", optional: false)),
                OptionField("end", "End at", .text(placeholder: "e.g. 1:30 (empty = end)", optional: false)),
                OptionField("trimStart", "Or cut from the start", .integer(range: 0...3600, unit: "seconds", optional: false),
                            help: "Handy for batches: removes the same amount from every file."),
                OptionField("trimEnd", "Or cut from the end", .integer(range: 0...3600, unit: "seconds", optional: false)),
                OptionField("precise", "Frame-exact cut (re-encodes, slower)", .toggle,
                            help: "Off: lossless, cuts at the nearest keyframe.", advanced: true),
            ]
        case "resize-crop-video":
            return [
                OptionField("aspect", "Shape", .choice([
                    .init("original", "Original"),
                    .init("9:16", "Vertical 9:16"),
                    .init("1:1", "Square 1:1"),
                    .init("16:9", "Widescreen 16:9"),
                    .init("4:5", "Portrait 4:5"),
                ]), help: "Other shapes are centre-cropped."),
                OptionField("maxShortSide", "Maximum height", .integer(range: 144...4320, unit: "px", optional: true),
                            help: "Shorter side of the frame: 1080, 720 or 480. Empty keeps the original."),
                OptionField("removeAudio", "Remove audio", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
                OptionField("container", "File type", .choice(videoContainers), advanced: true),
            ]
        case "video-to-gif":
            return [
                OptionField("width", "Width", .integer(range: 120...1600, unit: "px", optional: false)),
                OptionField("fps", "Smoothness", .integer(range: 5...30, unit: "frames a second", optional: false)),
                OptionField("start", "Start at", .text(placeholder: "e.g. 0:05 (empty = beginning)", optional: false)),
                OptionField("end", "End at", .text(placeholder: "e.g. 0:12 (empty = end)", optional: false)),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.gif)),
                OptionField("loop", "Loop forever", .toggle),
            ]
        // Launch batch B
        case "convert-subtitles":
            return [
                OptionField("format", "Save as", .choice([
                    .init("auto", "Switch SRT and VTT"),
                    .init("srt", "SRT"),
                    .init("vtt", "WebVTT"),
                    .init("txt", "Plain text"),
                ]), help: "SRT plays in most video players; WebVTT is for web video. Plain text keeps only the words."),
            ]
        case "shift-subtitles":
            return [
                OptionField("mode", "Fix", .choice([
                    .init("shift", "Move by a time"),
                    .init("sync", "Line up with the video"),
                    .init("frameRate", "Frame-rate drift"),
                ]), help: "Use frame-rate drift when subtitles start right but get further off as the video plays."),
                OptionField("offset", "Move by", .text(placeholder: "e.g. +1.5 s (later) or -2 s (earlier)", optional: false),
                            visibleWhen: .init("mode", in: ["shift"])),
                OptionField("fromCue", "Starting from subtitle", .integer(range: 1...100_000, unit: nil, optional: false),
                            help: "1 moves them all.", visibleWhen: .init("mode", in: ["shift"])),
                OptionField("firstCue", "First subtitle", .integer(range: 1...100_000, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("firstTime", "Should appear at", .text(placeholder: "e.g. 00:01:23,450", optional: false),
                            help: "The time it's spoken in the video, from your video player.",
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("lastCue", "Second subtitle", .integer(range: 0...100_000, unit: "(0 = the last one)", optional: false),
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("lastTime", "Should appear at", .text(placeholder: "Empty = only move", optional: false),
                            help: "With a second point, the subtitles are also stretched to fit both.",
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("frameRate", "Frame rates", .choice([
                    .init("25-23.976", "Made for 25 fps, video is 23.976"),
                    .init("23.976-25", "Made for 23.976 fps, video is 25"),
                    .init("25-24", "Made for 25 fps, video is 24"),
                    .init("24-25", "Made for 24 fps, video is 25"),
                    .init("24-23.976", "Made for 24 fps, video is 23.976"),
                    .init("23.976-24", "Made for 23.976 fps, video is 24"),
                    .init("30-29.97", "Made for 30 fps, video is 29.97"),
                    .init("29.97-30", "Made for 29.97 fps, video is 30"),
                ]), visibleWhen: .init("mode", in: ["frameRate"])),
            ]

        // MARK: Audio
        case "extract-audio":
            return [
                OptionField("format", "Save as", .choice([
                    .init("m4a", "M4A (small)"),
                    .init("wav", "WAV"),
                    .init("aiff", "AIFF"),
                ]), help: "M4A keeps the original sound without re-encoding when it can."),
            ]
        case "convert-audio":
            return [
                OptionField("format", "Save as", .choice([
                    .init("m4a", "M4A (AAC)"),
                    .init("wav", "WAV"),
                    .init("aiff", "AIFF"),
                    .init("flac", "FLAC"),
                    .init("alac", "Apple Lossless"),
                ])),
                OptionField("bitrate", "Quality", .integer(range: 64...320, unit: "kbps", optional: false),
                            help: "256 kbps sounds like the original for nearly everyone.",
                            visibleWhen: .init("format", in: ["m4a"])),
            ]
        // Launch batch B
        case "compress-audio":
            return [
                OptionField("profile", "Made for", .choice([
                    .init("voice", "Voice"),
                    .init("music", "Music"),
                    .init("smallest", "Smallest"),
                ]), help: "Voice suits memos, talks and podcasts. Smallest keeps speech clear but sounds flat."),
                OptionField("fitUnder", "Fit under", .sizeTarget([SizeTargets.email, SizeTargets.mb10, SizeTargets.mb5, SizeTargets.mb2]),
                            help: "Lowers the quality until each file fits."),
                OptionField("channels", "Channels", .choice([
                    .init("auto", "Automatic"),
                    .init("mono", "Mono"),
                    .init("stereo", "Stereo"),
                ]), advanced: true),
                OptionField("bitrate", "Quality", .integer(range: 16...320, unit: "kbps", optional: true),
                            help: "Empty uses the setting above.", advanced: true),
                OptionField("sampleRate", "Sample rate", .integer(range: 8_000...48_000, unit: "Hz", optional: true),
                            help: "Empty uses the setting above. Never higher than the original.", advanced: true),
            ]
        case "merge-audio":
            return [
                OptionField("transition", "Between files", .choice([
                    .init("none", "Nothing"),
                    .init("gap", "Silence"),
                    .init("crossfade", "Crossfade"),
                ])),
                OptionField("seconds", "Length", .slider(range: 0.5...10, step: 0.5, lowLabel: "0.5 s", highLabel: "10 s"),
                            visibleWhen: .init("transition", in: ["gap", "crossfade"])),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
            ]
        case "transcribe":
            return [
                OptionField("txt", "Save the text (.txt)", .toggle),
                OptionField("timestamps", "Start each line with its time", .toggle, visibleWhen: .init("txt", in: ["true"])),
                OptionField("srt", "Save subtitles (.srt)", .toggle),
                OptionField("vtt", "Save web subtitles (.vtt)", .toggle),
                OptionField("language", "Language", .text(placeholder: "This Mac's language, or e.g. en-US, fr-FR", optional: false),
                            help: "Add speech languages in System Settings › Keyboard › Dictation.", advanced: true),
            ]

        // MARK: Images
        case "compress-images":
            return [
                OptionField("level", "Strength", .choice(qualityLevels)),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.image),
                            help: "Lowers quality, then size, until each image fits."),
                OptionField("metadata", "Metadata", .choice(metadataPolicies),
                            help: "Location and camera details. Removing them also saves a little space."),
                OptionField("maxLongEdge", "Longest side at most", .integer(range: 0...20000, unit: "px (0 = keep)", optional: false),
                            advanced: true),
            ]
        case "convert-images":
            return [
                OptionField("format", "Save as", .choice(imageFormats)),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            visibleWhen: .init("format", in: ["jpeg", "heic", "webp"])),
                OptionField("background", "Fill transparent areas with", .color,
                            help: "JPG has no transparency.", visibleWhen: .init("format", in: ["jpeg"])),
                OptionField("maxLongEdge", "Longest side at most", .integer(range: 0...20000, unit: "px (0 = keep)", optional: false),
                            advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
                OptionField("suffix", "Add to file names", .text(placeholder: "e.g. -converted (empty = same name)", optional: false),
                            advanced: true),
            ]
        case "resize-images":
            return [
                OptionField("mode", "Resize by", .choice([
                    .init("longEdge", "Longest side"),
                    .init("percent", "Percentage"),
                    .init("fit", "Fit inside"),
                    .init("fill", "Fill and crop"),
                ])),
                OptionField("longEdge", "Longest side", .integer(range: 16...20000, unit: "px", optional: false),
                            visibleWhen: .init("mode", in: ["longEdge"])),
                OptionField("percent", "Scale to", .integer(range: 1...400, unit: "%", optional: false),
                            visibleWhen: .init("mode", in: ["percent"])),
                OptionField("width", "Width", .integer(range: 16...20000, unit: "px", optional: false),
                            visibleWhen: .init("mode", in: ["fit", "fill"])),
                OptionField("height", "Height", .integer(range: 16...20000, unit: "px", optional: false),
                            visibleWhen: .init("mode", in: ["fit", "fill"])),
                OptionField("allowUpscale", "Allow making images bigger", .toggle, advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "remove-background":
            return [
                OptionField("background", "Background", .choice([
                    .init("transparent", "Transparent"),
                    .init("white", "White"),
                    .init("black", "Black"),
                ])),
                OptionField("cropToSubject", "Crop to the subject", .toggle),
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG"),
                    .init("heic", "HEIC"),
                    .init("jpeg", "JPG"),
                ]), help: "Transparency needs PNG or HEIC.", advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg", "heic"])),
            ]
        case "extract-text":
            return [
                OptionField("pages", "PDF pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("fast", "Faster, less accurate", .toggle),
                OptionField("useEmbeddedText", "Use a PDF's own text when it has some", .toggle,
                            help: "Exact and much faster than reading the page image.", advanced: true),
            ]
        case "remove-metadata":
            return [
                OptionField("mode", "Remove", .choice([
                    .init("stripAll", "Everything"),
                    .init("stripLocation", "Location only"),
                ])),
                OptionField("pdfTitle", "New PDF title", .text(placeholder: "Leave empty to clear it", optional: false), advanced: true),
                OptionField("pdfAuthor", "New PDF author", .text(placeholder: "Leave empty to clear it", optional: false), advanced: true),
            ]

        // MARK: PDF
        case "compress-pdf":
            return [
                OptionField("level", "Strength", .choice([
                    .init("light", "Light"),
                    .init("medium", "Medium"),
                    .init("strong", "Strong"),
                ])),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.pdf)),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "merge-pdfs":
            return [
                OptionField("bookmarks", "Add a bookmark for each file", .toggle),
                OptionField("imagePageSize", "Image pages", .choice(pageSizes)),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
            ]
        case "split-pdf":
            return [
                OptionField("mode", "Split into", .choice([
                    .init("each", "One file per page"),
                    .init("ranges", "Page ranges"),
                    .init("every", "Every few pages"),
                ])),
                OptionField("ranges", "Pages", .text(placeholder: "e.g. 1-3, 7 (one file each)", optional: false),
                            visibleWhen: .init("mode", in: ["ranges"])),
                OptionField("every", "Pages per file", .integer(range: 1...1000, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["every"])),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "organize-pages":
            return [
                OptionField("order", "Page order", .text(placeholder: "all, or e.g. 3, 1-2", optional: false)),
                OptionField("delete", "Delete pages", .text(placeholder: "e.g. 1-3, 7", optional: false)),
                OptionField("rotate", "Rotate pages", .text(placeholder: "e.g. 1:90, 3:180", optional: false),
                            help: "Page, then degrees clockwise."),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "images-to-pdf":
            return [
                OptionField("pageSize", "Page size", .choice(pageSizes)),
                OptionField("margin", "Margin", .integer(range: 0...144, unit: "pt (72 = 1 inch)", optional: false),
                            visibleWhen: .init("pageSize", in: ["a4", "letter"])),
                OptionField("order", "Order", .choice([
                    .init("given", "As added"),
                    .init("name", "By name"),
                    .init("date", "By date"),
                ])),
                OptionField("compressImages", "Make the PDF smaller", .toggle),
                OptionField("quality", "Image quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("compressImages", in: ["true"])),
                OptionField("maxPixelSize", "Image size at most", .integer(range: 600...10000, unit: "px", optional: false),
                            advanced: true, visibleWhen: .init("compressImages", in: ["true"])),
                OptionField("outputName", "File name", .text(placeholder: "Images", optional: false), advanced: true),
            ]
        case "pdf-to-images":
            return [
                OptionField("format", "Save as", .choice([
                    .init("jpeg", "JPG"),
                    .init("png", "PNG"),
                    .init("heic", "HEIC"),
                ])),
                OptionField("dpi", "Resolution", .integer(range: 36...600, unit: "DPI (150 = screen, 300 = print)", optional: false)),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg", "heic"])),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "sign-pdf":
            return [
                OptionField("signatureImagePath", "Signature", .file(allowedExtensions: ["png", "jpg", "jpeg", "heic", "pdf"]),
                            help: "A picture of your signature; PNG with a transparent background looks best."),
                OptionField("page", "Page", .text(placeholder: "last, or a page number", optional: false)),
                OptionField("x", "From the left", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right")),
                OptionField("y", "From the top", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom")),
                OptionField("width", "Size", .slider(range: 0.05...1, step: 0.01, lowLabel: "Small", highLabel: "Large")),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "pdf-password":
            return [
                OptionField("action", "Action", .choice([
                    .init("add", "Add a password"),
                    .init("remove", "Remove the password"),
                ])),
                OptionField("password", "Password", .secret(placeholder: "Password")),
                OptionField("ownerPassword", "Separate password for editing", .secret(placeholder: "Optional"),
                            help: "Leave empty to use the same password.", advanced: true,
                            visibleWhen: .init("action", in: ["add"])),
            ]
        case "make-searchable":
            return [
                OptionField("skipPagesWithText", "Skip pages that already have text", .toggle),
                OptionField("languages", "Languages", .text(placeholder: "Automatic, or e.g. en-US, de-DE", optional: false),
                            advanced: true),
                OptionField("dpi", "Reading resolution", .integer(range: 150...600, unit: "DPI", optional: false),
                            help: "Higher reads small print better but takes longer.", advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        default:
            return []
        }
    }

    // MARK: Shared choices

    static let qualityLevels: [OptionField.Choice] = [
        .init("light", "Light"),
        .init("balanced", "Balanced"),
        .init("strong", "Strong"),
    ]

    static let videoCodecs: [OptionField.Choice] = [
        .init("h264", "H.264 (plays everywhere)"),
        .init("hevc", "HEVC (smaller)"),
    ]

    static let videoContainers: [OptionField.Choice] = [
        .init("mp4", "MP4"),
        .init("mov", "MOV"),
    ]

    static let metadataPolicies: [OptionField.Choice] = [
        .init("keep", "Keep"),
        .init("stripLocation", "Remove location"),
        .init("stripAll", "Remove all"),
    ]

    static let imageFormats: [OptionField.Choice] = [
        .init("jpeg", "JPG"),
        .init("png", "PNG"),
        .init("heic", "HEIC"),
        .init("webp", "WebP"),
        .init("tiff", "TIFF"),
    ]

    static let pageSizes: [OptionField.Choice] = [
        .init("fit", "Fit each image"),
        .init("a4", "A4"),
        .init("letter", "Letter"),
    ]
}
