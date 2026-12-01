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

        // Launch batch A
        case "screen-recording-to-mp4":
            return [
                OptionField("quality", "Quality", .choice([
                    .init("small", "Small"),
                    .init("balanced", "Balanced"),
                    .init("sharp", "Sharp"),
                ]), help: "Small is up to 1080p at 15 fps, Balanced up to 1440p at 30 fps, Sharp keeps the full resolution."),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.video),
                            help: "Each recording comes out under this size."),
                OptionField("keepAudio", "Keep audio", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
            ]
        case "split-video":
            return [
                OptionField("mode", "Split", .choice([
                    .init("duration", "By length"),
                    .init("count", "Into equal parts"),
                    .init("size", "By size"),
                ]), help: "Nothing is re-encoded, so cuts land on the nearest keyframe."),
                OptionField("partLength", "Each part", .text(placeholder: "e.g. 10:00 or 90", optional: false),
                            visibleWhen: .init("mode", in: ["duration"])),
                OptionField("parts", "Number of parts", .integer(range: 2...100, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["count"])),
                OptionField("maxPartSize", "Each part under", .sizeTarget(SizeTargets.video),
                            visibleWhen: .init("mode", in: ["size"])),
            ]
        case "rotate-flip-video":
            return [
                OptionField("rotate", "Rotate", .choice([
                    .init("none", "None"),
                    .init("left", "Left 90°"),
                    .init("right", "Right 90°"),
                    .init("180", "180°"),
                ]), help: "Rotating is lossless and takes seconds."),
                OptionField("flip", "Flip", .choice([
                    .init("none", "None"),
                    .init("horizontal", "Left to right"),
                    .init("vertical", "Top to bottom"),
                ]), help: "Flipping re-encodes the video."),
            ]
        case "extract-frames":
            return [
                OptionField("mode", "Save", .choice([
                    .init("interval", "Every few seconds"),
                    .init("count", "A number of frames"),
                    .init("times", "At chosen times"),
                ])),
                OptionField("every", "Every", .integer(range: 1...3600, unit: "seconds", optional: false),
                            visibleWhen: .init("mode", in: ["interval"])),
                OptionField("count", "Frames", .integer(range: 1...1000, unit: nil, optional: false),
                            help: "Spread evenly through the video.", visibleWhen: .init("mode", in: ["count"])),
                OptionField("times", "Times", .text(placeholder: "e.g. 0:12, 1:03", optional: false),
                            visibleWhen: .init("mode", in: ["times"])),
                OptionField("format", "Save as", .choice([
                    .init("jpeg", "JPG"),
                    .init("png", "PNG"),
                ])),
                OptionField("maxWidth", "Width at most", .integer(range: 16...8000, unit: "px", optional: true),
                            help: "Empty keeps the video's own size.", advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg"])),
            ]
        case "media-info":
            return [
                OptionField("saveReport", "Save the report as a text file", .toggle,
                            help: "The report is always shown in the results. The file itself is never changed."),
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

        // Launch batch A
        case "images-to-gif":
            return [
                OptionField("frameDelay", "Each image shows for", .slider(range: 0.05...3, step: 0.05, lowLabel: "Faster", highLabel: "Slower"),
                            help: "In seconds. Images play in the order you added them."),
                OptionField("maxWidth", "Width at most", .integer(range: 16...4000, unit: "px", optional: false)),
                OptionField("loop", "Loop forever", .toggle, help: "Off plays it once."),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.gif),
                            help: "Makes the GIF smaller, then uses fewer colours, until it fits."),
                OptionField("outputName", "File name", .text(placeholder: "Named after the first image", optional: false), advanced: true),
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
