import FitCore
import SwiftUI

/// The short labels on a tool: "Most used", "New", "On-device AI", "Private".
enum ToolBadge: String {
    case mostUsed = "Most used", new = "New", ai = "On-device AI", privacy = "Private"

    var color: Color {
        switch self {
        case .mostUsed: Color(hex: 0xE5484D)
        case .new: Color(hex: 0x16A34A)
        case .ai: Color(hex: 0x6D28D9)
        case .privacy: Color(hex: 0x0F766E)
        }
    }
}

/// The jobs on the Tools screen's filter chips.
enum ToolJob: String, CaseIterable, Identifiable {
    case smaller = "Make it smaller", convert = "Convert", cut = "Cut and trim", fit = "Make it fit",
         privacy = "Privacy", subtitles = "Subtitles", pages = "Pages", ai = "On-device AI"
    var id: String { rawValue }
}

/// What each tool is for, in plain words, for the Home and Tools screens.
enum ToolCatalog {
    struct Entry {
        let job: String
        let formats: String
        var badge: ToolBadge?
        var jobs: Set<ToolJob> = []
    }

    static func entry(_ id: String) -> Entry { entries[id] ?? Entry(job: ToolNames.name(for: id), formats: "") }
    static func job(_ id: String) -> String { entry(id).job }
    static func formats(_ id: String) -> String { entry(id).formats }
    static func badge(_ id: String) -> ToolBadge? { entry(id).badge }

    /// The order "Most used" falls back to before this Mac has run anything.
    static let popularity = ["compress-video", "heic-to-jpg", "compress-pdf", "trim", "extract-text", "transcribe", "merge-pdfs",
                             "remove-background", "convert-video", "convert-images", "screen-recording-to-mp4", "compress-images",
                             "video-to-gif", "resize-images", "pdf-to-images", "images-to-pdf", "sign-pdf", "extract-audio"]

    static func popularityRank(_ id: String) -> Int { popularity.firstIndex(of: id) ?? popularity.count + 1 }

    /// The newest tools first. Tools that shipped together keep their registry order.
    static let newest = ["pdf-to-word", "barcode-maker", "word-counter", "powerpoint-to-pdf", "excel-to-pdf", "base64", "uuid-generator",
                         "word-to-pdf", "edit-pdf", "vocal-remover", "bpm-key-finder", "signature-maker", "colour-picker", "placeholder-maker",
                         "timestamp-converter", "remove-video-background", "record-screen", "image-to-svg", "edit-gif", "icon-maker", "compare-documents",
                         "clean-up-text", "pdf-to-excel", "passport-photo", "enhance-photos", "pdf-to-powerpoint", "pdf-to-epub", "split-image",
                         "jwt-decoder", "reverse-media", "audiogram", "photos-to-video", "audio-eq", "change-pitch", "url-encode", "regex-tester",
                         "blur-background", "make-pdf-fillable", "email-to-pdf", "translate-documents", "merge-word-documents", "open-winmail-dat",
                         "open-sqlite", "remove-object", "convert-fonts", "add-subtitle-track", "watermark-video", "beautify-images", "side-by-side-video",
                         "live-photo-to-video", "find-large-files", "burn-subtitles", "merge-videos", "change-speed", "replace-audio", "gif-to-video",
                         "fix-audio-sync", "loop-video", "extract-subtitles", "translate-subtitles", "edit-audio-tags", "ringtone-maker",
                         "text-to-speech", "make-audiobook", "scan-document", "clean-up-scans", "combine-odd-even", "change-page-size", "pdf-booklet",
                         "batch-print", "blur-faces", "redact-image", "upscale-image", "compress-gif", "qr-code-maker", "scan-codes", "convert-documents",
                         "markdown-to-pdf", "convert-to-markdown", "compress-office", "convert-iwork", "epub-to-pdf", "convert-spreadsheets",
                         "split-csv", "clean-up-csv", "convert-data-formats", "convert-contacts", "json-formatter", "open-large-csv", "clean-up-audio",
                         "normalise-loudness", "split-audio", "remove-silences", "zip-unzip", "find-duplicate-files", "watched-folders", "optimise-copied-images",
                         "make-clips", "download-video", "snip-screen", "web-clipper", "fix-file-dates", "compress-audio", "redact-pdf", "merge-csv",
                         "organize-files", "split-join-files", "file-checksums", "batch-rename", "fill-flatten-forms", "add-page-numbers",
                         "crop-pdf", "grayscale-pdf", "web-to-pdf", "extract-pdf-images"]

    private static let entries: [String: Entry] = [
        // Video
        "compress-video": Entry(job: "Make a video smaller to send", formats: "MP4, MOV, M4V", badge: .mostUsed, jobs: [.smaller, .fit]),
        "convert-video": Entry(job: "Change a MOV into an MP4 that plays anywhere", formats: "MP4, MOV", jobs: [.convert]),
        "trim": Entry(job: "Cut a clip out of a long video", formats: "No re-encode", jobs: [.cut]),
        "make-clips": Entry(job: "Turn a long video into Shorts and Reels", formats: "9:16 with captions", badge: .new, jobs: [.cut, .subtitles]),
        "resize-crop-video": Entry(job: "Make it vertical for Reels", formats: "9:16, 1:1, 16:9, 4:5", jobs: [.cut, .smaller]),
        "video-to-gif": Entry(job: "Turn a clip into a GIF", formats: "Loops, sensible sizes", jobs: [.convert]),
        "screen-recording-to-mp4": Entry(job: "Fix a screen recording to share", formats: "MOV to MP4", jobs: [.smaller, .convert]),
        "split-video": Entry(job: "Cut a long video into parts", formats: "By length, count or size", jobs: [.cut, .fit]),
        "rotate-flip-video": Entry(job: "Turn a sideways video upright", formats: "MP4, MOV", jobs: [.cut]),
        "extract-frames": Entry(job: "Save stills from a video", formats: "JPG, PNG", jobs: [.convert]),
        "media-info": Entry(job: "See why a video is so big", formats: "Codec, bitrate, size", jobs: []),
        "convert-subtitles": Entry(job: "Change subtitles to SRT or VTT", formats: "SRT, VTT, TXT", jobs: [.convert, .subtitles]),
        "shift-subtitles": Entry(job: "Fix subtitles that are out of sync", formats: "SRT, VTT", jobs: [.subtitles]),
        "download-video": Entry(job: "Save a video from a link", formats: "YouTube, X, TikTok and more", badge: .new, jobs: [.convert]),
        "burn-subtitles": Entry(job: "Put subtitles into the picture for good", formats: "SRT, VTT to MP4", badge: .new, jobs: [.subtitles]),
        "merge-videos": Entry(job: "Join clips into one video", formats: "Any mix of sizes", badge: .new, jobs: []),
        "change-speed": Entry(job: "Speed up or slow down a video", formats: "0.25× to 4×, voices kept natural", badge: .new, jobs: []),
        "replace-audio": Entry(job: "Put music or new sound on a video", formats: "Replace, mix or remove", badge: .new, jobs: []),
        "gif-to-video": Entry(job: "Turn a GIF into a small MP4", formats: "GIF, animated WebP and PNG", badge: .new, jobs: [.convert, .smaller]),
        "fix-audio-sync": Entry(job: "Line up sound that's out of step", formats: "MP4, MOV · no re-encode", badge: .new, jobs: [.cut]),
        "loop-video": Entry(job: "Repeat a clip to make it longer", formats: "Times or length · no re-encode", badge: .new, jobs: [.cut]),
        "extract-subtitles": Entry(job: "Save the subtitles inside a video", formats: "MP4, MOV to SRT or VTT", badge: .new, jobs: [.subtitles, .convert]),
        "translate-subtitles": Entry(job: "Put subtitles into another language", formats: "SRT, VTT · on this Mac", badge: .new, jobs: [.subtitles, .ai]),
        // Next 50: week 3
        "remove-video-background": Entry(job: "Cut a person out of a video, or put them on a new background", formats: "Transparent, green screen, blur",
                                         badge: .new, jobs: [.ai]),
        "record-screen": Entry(job: "Record my screen or a window to a small MP4", formats: "With sound · fits email or Discord", badge: .new, jobs: [.fit]),
        // Next 50: week 5
        "reverse-media": Entry(job: "Play a clip or sound backwards", formats: "Reverse or boomerang · video and audio", badge: .new, jobs: [.cut]),
        "audiogram": Entry(job: "Turn a podcast clip into a video for social posts", formats: "9:16, 1:1, 16:9 · waveform and captions",
                           badge: .new, jobs: [.convert, .subtitles]),
        "photos-to-video": Entry(job: "Make a slideshow video from my photos, with music", formats: "MP4 · fades, slow zoom, music",
                                 badge: .new, jobs: [.convert]),
        // Audio
        "extract-audio": Entry(job: "Pull the sound out of a video", formats: "M4A, WAV, AIFF", jobs: [.convert]),
        "convert-audio": Entry(job: "Change audio to another format", formats: "M4A, WAV, AIFF, FLAC", jobs: [.convert]),
        "transcribe": Entry(job: "Turn speech into text", formats: "TXT, SRT, 50+ languages", badge: .ai, jobs: [.subtitles, .ai]),
        "compress-audio": Entry(job: "Make a podcast file smaller", formats: "M4A, AAC", badge: .new, jobs: [.smaller, .fit]),
        "merge-audio": Entry(job: "Join recordings into one file", formats: "Gaps or crossfades", jobs: []),
        "edit-audio-tags": Entry(job: "Fix song titles, artists and cover art", formats: "MP3, M4A", badge: .new, jobs: []),
        "ringtone-maker": Entry(job: "Turn a song into an iPhone ringtone", formats: "M4R, up to 40 seconds", badge: .new, jobs: [.cut]),
        "text-to-speech": Entry(job: "Hear a document read aloud", formats: "TXT, Word, EPUB, PDF to M4A", badge: .new, jobs: [.convert]),
        "make-audiobook": Entry(job: "Join MP3s into one audiobook with chapters", formats: "M4B with chapters", badge: .new, jobs: [.convert]),
        "clean-up-audio": Entry(job: "Take the hiss and hum out of a recording", formats: "Audio and video, on this Mac", badge: .new, jobs: [.ai]),
        "normalise-loudness": Entry(job: "Make every episode equally loud", formats: "Podcast, streaming, broadcast", badge: .new, jobs: [.fit]),
        "split-audio": Entry(job: "Cut a long recording into parts", formats: "By length, size or pauses", badge: .new, jobs: [.cut, .fit]),
        "remove-silences": Entry(job: "Cut the long pauses out", formats: "Audio and talking-head video", badge: .new, jobs: [.cut]),
        // Next 50: week 2
        "vocal-remover": Entry(job: "Get the music without the singing, or the vocals alone", formats: "Karaoke, vocals only or both", badge: .new, jobs: [.ai]),
        "bpm-key-finder": Entry(job: "Find a song's tempo and key", formats: "BPM, key and Camelot, to CSV", badge: .new, jobs: []),
        // Next 50: week 5
        "audio-eq": Entry(job: "Make music punchier, or speech clearer", formats: "Bass, treble, voice, small speakers", badge: .new, jobs: []),
        "change-pitch": Entry(job: "Change a song's key without changing its speed", formats: "±12 semitones · audio and video", badge: .new, jobs: []),
        // Images
        "compress-images": Entry(job: "Make photos smaller to send", formats: "JPG, PNG, HEIC", jobs: [.smaller, .fit]),
        "convert-images": Entry(job: "Change images to another format", formats: "JPG, PNG, HEIC, WebP, TIFF", jobs: [.convert]),
        "heic-to-jpg": Entry(job: "Turn iPhone photos into JPGs", formats: "HEIC to JPG, dates kept", badge: .mostUsed, jobs: [.convert]),
        "resize-images": Entry(job: "Make images a set size", formats: "Width, height or %", jobs: [.smaller]),
        "remove-background": Entry(job: "Cut out the background", formats: "Saved as PNG", badge: .ai, jobs: [.ai]),
        "extract-text": Entry(job: "Copy text out of a screenshot", formats: "Images and scans", badge: .ai, jobs: [.ai]),
        "snip-screen": Entry(job: "Grab part of the screen and mark it up", formats: "Copy, save or pin", badge: .new, jobs: [.privacy]),
        "optimise-copied-images": Entry(job: "Shrink pictures as you copy them", formats: "PNG, JPG, HEIC, TIFF", badge: .new, jobs: [.smaller]),
        "remove-metadata": Entry(job: "Strip location from photos", formats: "EXIF, GPS, camera", badge: .privacy, jobs: [.privacy]),
        "images-to-gif": Entry(job: "Turn photos into an animated GIF", formats: "Any image", jobs: [.convert]),
        "watermark": Entry(job: "Put your name on many photos", formats: "Text or logo", jobs: []),
        "crop-images": Entry(job: "Crop many images to one shape", formats: "Ratios, borders", jobs: [.cut]),
        "rotate-flip-images": Entry(job: "Fix photos that show sideways", formats: "Any image", jobs: []),
        "combine-images": Entry(job: "Put photos side by side", formats: "Row, stack or grid", jobs: []),
        "blur-faces": Entry(job: "Hide faces in photos before you share", formats: "Blur, pixelate or black out", badge: .new, jobs: [.privacy, .ai]),
        "redact-image": Entry(job: "Hide emails and numbers in a screenshot", formats: "Black boxes or pixelated", badge: .new, jobs: [.privacy]),
        "upscale-image": Entry(job: "Make a small picture bigger and sharper", formats: "2×, 3× or 4×", badge: .new, jobs: []),
        "compress-gif": Entry(job: "Make a GIF small enough to post", formats: "Fits emoji and upload limits", badge: .new, jobs: [.smaller, .fit]),
        "qr-code-maker": Entry(job: "Make a code for a link or Wi-Fi", formats: "PNG or SVG, from a list too", badge: .new, jobs: [.convert]),
        "scan-codes": Entry(job: "Read the codes in photos and PDFs", formats: "QR codes and barcodes to CSV", badge: .new, jobs: [.convert]),
        // Next 50: week 2
        "signature-maker": Entry(job: "Turn a photo of my signature into a clean transparent PNG", formats: "Form sizes like 140×60, under 20 KB", badge: .new, jobs: [.convert, .fit]),
        "colour-picker": Entry(job: "Get the exact colour from my screen or an image", formats: "Hex, RGB, HSL, CSS and palettes", badge: .new, jobs: [.convert]),
        // Next 50: week 3
        "image-to-svg": Entry(job: "Turn a logo or drawing into a scalable SVG", formats: "PNG, JPG to SVG", badge: .new, jobs: [.convert]),
        "edit-gif": Entry(job: "Crop, resize, speed up, reverse or split a GIF", formats: "GIF, animated WebP to GIF or PNGs", badge: .new, jobs: [.cut, .convert]),
        "icon-maker": Entry(job: "Make a favicon, .ico or Mac app icon from one image", formats: "ICO, ICNS, favicon set, iOS", badge: .new, jobs: [.convert]),
        // Next 50: week 4
        "passport-photo": Entry(job: "Make a passport or visa photo at the right size", formats: "US, UK, EU, India, Canada · print sheet", badge: .new, jobs: [.fit, .ai]),
        "enhance-photos": Entry(job: "Fix dull photos, or make them black and white", formats: "Auto, B&W, sepia, invert", badge: .new, jobs: []),
        "split-image": Entry(job: "Cut an image into tiles for an Instagram grid or a big print", formats: "3×3, 3×1, any grid · A4 poster", badge: .new, jobs: [.cut]),
        // Next 50: week 6
        "blur-background": Entry(job: "Blur the background of a photo like Portrait mode", formats: "Soft, strong or portrait", badge: .new, jobs: [.ai]),
        // Next 50: week 1
        "barcode-maker": Entry(job: "Make a barcode for a product, label or ticket", formats: "EAN, UPC, Code 128 · PNG, SVG, PDF",
                               badge: .new, jobs: [.convert]),
        // PDF
        "compress-pdf": Entry(job: "Make a PDF small enough to email", formats: "Fits upload limits", badge: .mostUsed, jobs: [.smaller, .fit]),
        "merge-pdfs": Entry(job: "Combine PDFs into one file", formats: "PDFs and images", jobs: [.pages]),
        "split-pdf": Entry(job: "Pull pages out of a PDF", formats: "Ranges or every page", jobs: [.pages, .cut]),
        "organize-pages": Entry(job: "Reorder, rotate or delete pages", formats: "Saved as a new PDF", jobs: [.pages]),
        "images-to-pdf": Entry(job: "Turn photos and scans into a PDF", formats: "JPG, PNG, HEIC", jobs: [.convert, .pages]),
        "pdf-to-images": Entry(job: "Save PDF pages as pictures", formats: "JPG, PNG, HEIC", jobs: [.convert]),
        "sign-pdf": Entry(job: "Sign a PDF without printing it", formats: "Saves a signed copy", jobs: [.pages]),
        "pdf-password": Entry(job: "Lock or unlock a PDF", formats: "Password", jobs: [.privacy]),
        "make-searchable": Entry(job: "Make a scanned PDF searchable", formats: "Text you can copy", badge: .ai, jobs: [.ai, .pages]),
        "redact-pdf": Entry(job: "Remove text from a PDF for good", formats: "Not just a black box", badge: .new, jobs: [.privacy]),
        "fill-flatten-forms": Entry(job: "Lock a filled form's answers", formats: "Flattened PDF", jobs: [.pages, .privacy]),
        "add-page-numbers": Entry(job: "Number a PDF's pages", formats: "Any position", jobs: [.pages]),
        "crop-pdf": Entry(job: "Trim a PDF's white margins", formats: "Auto or by amount", jobs: [.pages, .cut]),
        "grayscale-pdf": Entry(job: "Turn a colour PDF grey", formats: "Grey or black and white", jobs: [.smaller]),
        "web-to-pdf": Entry(job: "Save a web page as a PDF", formats: "Address, link or HTML", jobs: [.convert]),
        "extract-pdf-images": Entry(job: "Get the photos out of a PDF", formats: "Full resolution", jobs: [.convert]),
        "web-clipper": Entry(job: "Save an article without the ads", formats: "PDF, Markdown or image", badge: .new, jobs: [.convert]),
        "scan-document": Entry(job: "Turn photos of paper into a clean PDF", formats: "Photos or iPhone camera to PDF", badge: .new, jobs: [.convert, .pages]),
        "clean-up-scans": Entry(job: "Straighten and whiten scanned pages", formats: "PDF, JPG, PNG, TIFF", badge: .new, jobs: [.pages, .smaller]),
        "combine-odd-even": Entry(job: "Merge scanned fronts and backs in order", formats: "Two PDFs or one", badge: .new, jobs: [.pages]),
        "change-page-size": Entry(job: "Make every page A4 or Letter", formats: "A4, Letter, A3, A5, custom", badge: .new, jobs: [.pages, .fit]),
        "pdf-booklet": Entry(job: "Print a PDF as a folded booklet", formats: "Booklet, 2, 4, 6 or 9 per sheet", badge: .new, jobs: [.pages]),
        "batch-print": Entry(job: "Print a pile of files in one go", formats: "PDFs, pictures, Word, RTF, text", badge: .new, jobs: []),
        // Next 50: week 2
        "edit-pdf": Entry(job: "Type on a PDF, add a picture, or white out a mistake", formats: "Text, pictures, white-out, shapes", badge: .new, jobs: [.pages]),
        // Next 50: week 4
        "pdf-to-excel": Entry(job: "Get the tables out of a PDF into a spreadsheet", formats: "XLSX or CSV, scans too", badge: .new, jobs: [.convert]),
        "pdf-to-powerpoint": Entry(job: "Turn a PDF into slides I can present and edit", formats: "PPTX, one slide per page", badge: .new, jobs: [.convert]),
        "pdf-to-epub": Entry(job: "Read a PDF on an e-reader with text that reflows", formats: "EPUB with chapters and pictures", badge: .new, jobs: [.convert]),
        // Next 50: week 6
        "make-pdf-fillable": Entry(job: "Turn a flat form into one people can type into", formats: "Lines, boxes and tick boxes become fields", badge: .new, jobs: [.pages]),
        "email-to-pdf": Entry(job: "Save emails as PDFs for records or a case file", formats: "EML and Outlook MSG to PDF", badge: .new, jobs: [.convert]),
        // Next 50: week 1
        "pdf-to-word": Entry(job: "Turn a PDF into a Word file I can edit", formats: "PDF to DOCX, scans too", badge: .new, jobs: [.convert]),
        "powerpoint-to-pdf": Entry(job: "Turn slides into a PDF to send or print", formats: "PPTX, PPT · uses Keynote", badge: .new,
                                   jobs: [.convert]),
        "excel-to-pdf": Entry(job: "Turn a spreadsheet into a PDF that fits the page", formats: "XLSX, XLS, CSV", badge: .new,
                              jobs: [.convert, .fit]),
        // Files
        "batch-rename": Entry(job: "Rename many files at once", formats: "Preview first", jobs: []),
        "file-checksums": Entry(job: "Check a download isn't broken", formats: "MD5, SHA-1, SHA-256", jobs: [.privacy]),
        "split-join-files": Entry(job: "Split a big file to send it", formats: "Joined back, checked", jobs: [.fit, .cut]),
        "fix-file-dates": Entry(job: "Put photos back in the right order", formats: "Uses each photo's date", badge: .new, jobs: []),
        "organize-files": Entry(job: "Sort a messy folder", formats: "By kind, date or extension", jobs: []),
        "merge-csv": Entry(job: "Combine spreadsheets into one", formats: "CSV, matched by header", jobs: []),
        // Documents
        "convert-documents": Entry(job: "Change a Word file into PDF, RTF or text", formats: "DOCX, RTF, ODT, HTML, TXT, MD",
                                   badge: .new, jobs: [.convert]),
        "markdown-to-pdf": Entry(job: "Turn Markdown notes into a tidy PDF", formats: "MD to PDF, Word or HTML", badge: .new,
                                 jobs: [.convert, .pages]),
        "convert-to-markdown": Entry(job: "Turn documents into Markdown for notes or AI", formats: "Word, PDF, HTML, RTF to MD",
                                     badge: .new, jobs: [.convert]),
        "compress-office": Entry(job: "Make a slide deck small enough to email", formats: "PPTX, DOCX, XLSX", badge: .new,
                                 jobs: [.smaller, .fit]),
        "convert-iwork": Entry(job: "Make iWork files open in Office", formats: "Pages, Numbers, Keynote", badge: .new,
                               jobs: [.convert]),
        "epub-to-pdf": Entry(job: "Turn an ebook into a PDF to print", formats: "EPUB to PDF", badge: .new, jobs: [.convert, .pages]),
        // Batch: data
        "convert-spreadsheets": Entry(job: "Open a CSV in Excel without garbled text", formats: "CSV, TSV, XLSX, JSON", badge: .new, jobs: [.convert]),
        "split-csv": Entry(job: "Cut a huge spreadsheet into smaller ones", formats: "By rows, size or column", badge: .new, jobs: [.cut, .fit]),
        "clean-up-csv": Entry(job: "Tidy a messy spreadsheet export", formats: "Spaces, repeats, encoding", badge: .new, jobs: []),
        "convert-data-formats": Entry(job: "Turn JSON into YAML, XML and back", formats: "JSON, YAML, XML, plist, CSV", badge: .new, jobs: [.convert]),
        "open-large-csv": Entry(job: "Look inside a CSV too big for Excel", formats: "Millions of rows, searchable", badge: .new, jobs: []),
        "convert-contacts": Entry(job: "Move contacts between phone, Google and Outlook", formats: "vCard and CSV", badge: .new, jobs: [.convert]),
        "json-formatter": Entry(job: "Make JSON readable, or find its mistake", formats: "Pretty, minify, check", badge: .new, jobs: []),
        "zip-unzip": Entry(job: "Zip files with a password, or open a RAR", formats: "ZIP, 7z, RAR, tar", badge: .new, jobs: [.smaller, .privacy, .fit]),
        "find-duplicate-files": Entry(job: "Free up space taken by copies", formats: "Extras go to the Trash", badge: .new, jobs: [.smaller]),
        // Next 50: week 2
        "placeholder-maker": Entry(job: "Get dummy text or placeholder images for a mock-up", formats: "Lorem ipsum as text, Word or HTML", badge: .new, jobs: []),
        "timestamp-converter": Entry(job: "Turn a Unix timestamp into a date and back", formats: "Seconds, ms, ISO 8601, CSV columns", badge: .new, jobs: [.convert]),
        // Next 50: week 3
        "compare-documents": Entry(job: "See what changed between two versions", formats: "TXT, Word, PDF · HTML or PDF report", badge: .new, jobs: [.pages]),
        "clean-up-text": Entry(job: "Fix capitals, extra spaces and line breaks in text", formats: "TXT, MD, CSV · case converter", badge: .new, jobs: []),
        // Next 50: week 7
        "remove-object": Entry(job: "Erase a person or thing from a photo", formats: "Mark an area, or people", badge: .new, jobs: [.ai, .privacy]),
        "convert-fonts": Entry(job: "Turn web fonts into fonts I can install, and back", formats: "WOFF2, WOFF, TTF, OTF", badge: .new, jobs: [.convert]),
        "add-subtitle-track": Entry(job: "Add subtitles viewers can switch on and off", formats: "SRT, VTT into MP4, MOV", badge: .new, jobs: [.subtitles]),
        "watermark-video": Entry(job: "Put my logo or text on a video", formats: "Corner, centre or tiled", badge: .new, jobs: [.privacy]),
        "beautify-images": Entry(job: "Add a border, rounded corners or a backdrop to screenshots", formats: "Gradient, shadow, Polaroid", badge: .new, jobs: []),
        "side-by-side-video": Entry(job: "Put two videos next to each other", formats: "Side by side, grid, picture in picture", badge: .new, jobs: []),
        "live-photo-to-video": Entry(job: "Turn Live Photos into videos or GIFs to share", formats: "MP4, GIF, loop, boomerang", badge: .new, jobs: [.convert]),
        "find-large-files": Entry(job: "See what's filling my Mac", formats: "A report; nothing is deleted", badge: .new, jobs: [.smaller]),
        // Next 50: week 4
        "jwt-decoder": Entry(job: "See what's inside a login token", formats: "Claims, dates, expiry, HS256 check", badge: .new, jobs: [.privacy]),
        // Next 50: week 5
        "url-encode": Entry(job: "Read or make a link with %20s in it", formats: "Percent codes, HTML entities, query lists", badge: .new,
                            jobs: [.convert]),
        "regex-tester": Entry(job: "Check a regular expression against sample text", formats: "Matches, groups, positions, replace",
                              badge: .new, jobs: []),
        "watched-folders": Entry(job: "Run a tool on files dropped in a folder", formats: "Any tool, saved settings", badge: .new, jobs: []),
        // Next 50: week 6
        "translate-documents": Entry(job: "Read a Word file or PDF in my language", formats: "DOCX, PDF, RTF, TXT, MD · on this Mac", badge: .new, jobs: [.convert, .ai]),
        "merge-word-documents": Entry(job: "Combine several Word files into one", formats: "DOCX, pictures and styles kept", badge: .new, jobs: []),
        "open-winmail-dat": Entry(job: "Get the attachments out of a winmail.dat from Outlook", formats: "winmail.dat, ATT00001.dat", badge: .new, jobs: [.convert]),
        "open-sqlite": Entry(job: "Look inside a .db file and export its tables", formats: "SQLite to Excel, CSV or JSON", badge: .new, jobs: [.convert]),
        // Next 50: week 1
        "word-to-pdf": Entry(job: "Turn a Word file into a PDF", formats: "DOCX and DOC to PDF", badge: .new, jobs: [.convert]),
        "word-counter": Entry(job: "Count the words in my essay or document", formats: "Word, PDF, text · reading time", badge: .new,
                              jobs: []),
        "base64": Entry(job: "Turn a file or text into Base64 and back", formats: "B64, data URI", badge: .new, jobs: [.convert]),
        "uuid-generator": Entry(job: "Get UUIDs for code or a spreadsheet", formats: "v4 or v7 · text or CSV", badge: .new, jobs: []),
    ]
}
