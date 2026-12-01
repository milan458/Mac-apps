import AVFoundation
import Foundation
import FitCore

/// When a photo, video or recording was taken, for the tools that sort or re-date files.
enum MediaDates {
    /// EXIF date taken for images; the QuickTime creation date for video and audio. Nil when
    /// the file doesn't say (screenshots, messaged photos, most downloads).
    static func captured(_ url: URL) async -> Date? {
        switch FileKind.of(url) {
        case .image:
            return ImageIOSupport.captureDate(url)
        case .video, .audio:
            let asset = AVURLAsset(url: url)
            guard let item = try? await asset.load(.creationDate) else { return nil }
            return try? await item.load(.dateValue)
        case .pdf, .other:
            return nil
        }
    }

    /// The file's own created and modified dates.
    static func fileDates(_ url: URL) -> (created: Date?, modified: Date?) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.creationDate] as? Date, attrs?[.modificationDate] as? Date)
    }

    /// "12 May 2024 at 14:30:15" in the Mac's time zone, with a fixed format so reports read the same everywhere.
    static func format(_ date: Date?) -> String {
        guard let date else { return "none" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMM yyyy 'at' HH:mm:ss"
        return f.string(from: date)
    }
}
