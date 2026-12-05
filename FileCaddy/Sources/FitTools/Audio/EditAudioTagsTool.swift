import Foundation
import FitCore

/// Show and change the title, artist, album, track number, year and cover art of MP3 and M4A
/// files. The audio itself is copied untouched: only the tags change.
public struct EditAudioTagsTool: FileTool {
    public struct Options: ToolOptions {
        /// Each field: empty keeps what every file has; anything else replaces it in all files.
        public var title: String = ""
        public var artist: String = ""
        public var album: String = ""
        public var albumArtist: String = ""
        public var year: String = ""
        /// "3", or "3/12" for track 3 of 12.
        public var track: String = ""
        public var genre: String = ""
        public var comment: String = ""
        /// A JPEG, PNG or other image to use as the cover.
        public var artwork: String = ""
        public var removeArtwork: Bool = false
        /// Title each file after its name ("03 - Song.mp3" → "Song").
        public var titleFromFileName: Bool = false
        /// Track number from the number at the start of each file name.
        public var trackFromFileName: Bool = false
        /// Use cover.jpg, folder.jpg or front.jpg from the file's folder as its cover.
        public var coverFromFolder: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var names = Options(); names.titleFromFileName = true; names.trackFromFileName = true
            var folder = Options(); folder.coverFromFolder = true
            var strip = Options(); strip.removeArtwork = true
            return [
                ToolPreset("Show tags", detail: "List each file's tags without changing anything", Options()),
                ToolPreset("Titles from file names", detail: "Title and track number from names like “03 - Song”", names),
                ToolPreset("Cover from folder", detail: "Add the folder's cover.jpg to every file", folder),
                ToolPreset("Remove cover art", detail: "Drop embedded pictures", strip),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "edit-audio-tags",
        name: "Edit Audio Tags",
        summary: "See and change the title, artist, album, track number, year and cover art of MP3 and M4A files.",
        categories: [.audio],
        accepts: [.audio],
        keywords: ["id3", "metadata", "tag editor", "mp3tag", "album art", "cover art", "artist", "track number", "music tags", "m4a"],
        pickerRank: 45
    )

    static let editable: Set<String> = ["mp3", "m4a", "m4b"]

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.editable.contains(ext) else {
            throw ToolSkip("Only MP3 and M4A tags can be edited; convert it to M4A first.")
        }
        let data: Data
        do { data = try Data(contentsOf: input) } catch { throw ToolFailure.unreadable(input) }
        let isMP3 = ext == "mp3"

        // Current tags.
        var mp4: MP4File?
        let before: AudioTags
        if isMP3 {
            before = ID3Tag.tags(ofMP3: data)
        } else {
            do { mp4 = try MP4File(data: data) } catch let failure as ToolFailure {
                throw failure
            } catch {
                throw ToolFailure("Couldn't read the tags of “\(input.lastPathComponent)”.", suggestion: "Check it plays in Music or QuickTime Player.")
            }
            before = mp4!.tags
        }

        let changes = try Self.changes(from: o, for: input, scratch: job.scratchFile(ext: "jpg"))
        if changes.isEmpty {
            return ToolProduct(notes: ["Nothing changed: fill in a field to change it in every file."],
                               text: "\(input.lastPathComponent)\n\(before.summary)", detail: isMP3 ? "MP3 tags" : "M4A tags")
        }
        try Task.checkCancellation()

        let output = job.output(for: input, suffix: "-tagged")
        let after: AudioTags
        if isMP3 {
            let result = try ID3Tag.rewrite(mp3: data, changes: changes)
            try result.data.write(to: output)
            after = result.tags
        } else {
            var file = mp4!
            file.apply(changes)
            try file.write(to: output)
            after = try MP4File(contentsOf: output).tags
        }
        // The result must still play.
        let check = try await MediaSource.load(output)
        guard !check.audioTracks.isEmpty, check.duration > 0 else {
            throw ToolFailure("The re-tagged copy of “\(input.lastPathComponent)” didn't play back, so it wasn't saved.",
                              suggestion: "Please send us this file's name and where it came from.")
        }
        let expected = changes.applied(to: before)
        guard after.title == expected.title, after.artist == expected.artist, after.album == expected.album else {
            throw ToolFailure("The new tags didn't read back correctly, so “\(input.lastPathComponent)” wasn't saved.",
                              suggestion: "Please send us this message.")
        }
        let names = changes.changedNames
        let changed = names.count <= 1 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        return ToolProduct(file: output, notes: ["Changed \(changed)."], detail: isMP3 ? "MP3 · audio untouched" : "M4A · audio untouched")
    }

    /// The options as changes for one file (file-name titles and folder covers differ per file).
    static func changes(from o: Options, for input: URL, scratch: URL) throws -> AudioTagChanges {
        func text(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        var c = AudioTagChanges()
        c.title = text(o.title)
        c.artist = text(o.artist)
        c.album = text(o.album)
        c.albumArtist = text(o.albumArtist)
        c.genre = text(o.genre)
        c.comment = text(o.comment)
        if let year = text(o.year) {
            guard year.range(of: #"^\d{4}(-\d{2}(-\d{2})?)?$"#, options: .regularExpression) != nil else {
                throw ToolFailure("“\(year)” isn't a year.", suggestion: "Use four digits, like 2024.")
            }
            c.year = year
        }
        if let track = text(o.track) {
            let parts = track.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count <= 2, let number = Int(parts[0]), number > 0, number < 1000 else {
                throw ToolFailure("“\(track)” isn't a track number.", suggestion: "Use a number like 3, or 3/12 for track 3 of 12.")
            }
            c.track = number
            if parts.count == 2 {
                guard let total = Int(parts[1]), total >= number, total < 1000 else {
                    throw ToolFailure("“\(track)” isn't a track number.", suggestion: "Use a number like 3, or 3/12 for track 3 of 12.")
                }
                c.trackTotal = total
            }
        }
        if o.titleFromFileName && c.title == nil {
            c.title = AudioTagChanges.title(fromFileName: input.lastPathComponent)
        }
        if o.trackFromFileName && c.track == nil {
            c.track = AudioTagChanges.trackNumber(fromFileName: input.lastPathComponent)
        }
        if let path = text(o.artwork) {
            c.artwork = try CoverArt.load(URL(fileURLWithPath: (path as NSString).expandingTildeInPath), scratch: scratch)
        } else if o.coverFromFolder {
            if let found = CoverArt.inFolder(of: input) {
                c.artwork = try CoverArt.load(found, scratch: scratch)
            }
        }
        c.removeArtwork = o.removeArtwork && c.artwork == nil
        return c
    }
}

/// Pictures for audio files: JPEG or PNG, no bigger than players handle well.
enum CoverArt {
    static let folderNames = ["cover", "folder", "front", "album", "albumart", "artwork"]
    static let longestSide = 1_400

    /// "cover.jpg", "Folder.png"… next to `file`.
    static func inFolder(of file: URL) -> URL? {
        let dir = file.deletingLastPathComponent()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return nil }
        for wanted in folderNames {
            if let name = names.first(where: {
                let base = ($0 as NSString).deletingPathExtension.lowercased()
                let ext = ($0 as NSString).pathExtension.lowercased()
                return base == wanted && ["jpg", "jpeg", "png"].contains(ext)
            }) {
                return dir.appendingPathComponent(name)
            }
        }
        return nil
    }

    /// The image as cover art: kept as it is when it's a JPEG or PNG of sensible size, otherwise
    /// converted to a JPEG no more than 1400 pixels on its longest side.
    static func load(_ url: URL, scratch: URL) throws -> AudioTags.Artwork {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolFailure("The cover image “\(url.lastPathComponent)” wasn't found.", suggestion: "Choose the image again.")
        }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
        if let art = AudioTags.Artwork.sniff(data), data.count <= 1_500_000,
           let size = ImageIOSupport.pixelSize(url), max(size.width, size.height) <= 3_000 {
            return art
        }
        let image = try ImageIOSupport.load(url, maxPixelSize: longestSide)
        try ImageIOSupport.write(image.image, to: scratch, format: .jpeg, quality: 0.85)
        defer { try? FileManager.default.removeItem(at: scratch) }
        guard let jpeg = try? Data(contentsOf: scratch), let art = AudioTags.Artwork.sniff(jpeg) else {
            throw ToolFailure("Couldn't use “\(url.lastPathComponent)” as cover art.", suggestion: "Use a JPEG or PNG image.")
        }
        return art
    }
}
