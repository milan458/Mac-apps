import Foundation

/// Broad kind of a file, decided by its extension so it works the same on every platform.
/// Tools declare which kinds they accept; the smart picker uses this to suggest tools.
public enum FileKind: String, Sendable, Codable, CaseIterable {
    case image, video, audio, pdf, other

    public static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "jpe", "png", "heic", "heif", "hif", "webp", "avif", "tif", "tiff",
        "gif", "bmp", "jp2", "ico", "icns", "psd", "tga", "dng", "cr2", "cr3", "nef", "arw",
        "orf", "raf", "rw2",
    ]
    public static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "qt", "avi", "mkv", "webm", "mts", "m2ts", "ts", "3gp", "3g2",
        "mpg", "mpeg", "wmv", "flv",
    ]
    public static let audioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "aifc", "flac", "caf", "ogg", "oga",
        "opus", "wma", "amr",
    ]

    public static func of(_ url: URL) -> FileKind {
        of(extension: url.pathExtension)
    }

    public static func of(extension ext: String) -> FileKind {
        let e = ext.lowercased()
        if e == "pdf" { return .pdf }
        if imageExtensions.contains(e) { return .image }
        if videoExtensions.contains(e) { return .video }
        if audioExtensions.contains(e) { return .audio }
        return .other
    }

    public var title: String {
        switch self {
        case .image: return "Image"
        case .video: return "Video"
        case .audio: return "Audio"
        case .pdf: return "PDF"
        case .other: return "File"
        }
    }
}
