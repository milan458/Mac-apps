import Foundation

/// Matching the two halves of Live Photos exported from Photos (Live Photo to Video): the still
/// (HEIC or JPG) and the movie (MOV) carry the same content identifier. When an identifier can't
/// be read, files with the same name ("IMG_1234.HEIC" and "IMG_1234.MOV") are paired instead.
public enum LivePhotoPairs {
    public struct Part: Equatable, Sendable {
        public var url: URL
        /// `com.apple.quicktime.content.identifier` in the movie; the Apple maker note's asset
        /// identifier in the photo.
        public var identifier: String?

        public init(url: URL, identifier: String?) {
            self.url = url
            self.identifier = identifier
        }
    }

    public struct Pair: Equatable, Sendable {
        public var movie: URL
        public var photo: URL?
        /// Paired by identifier (true) or only by name.
        public var matchedByIdentifier: Bool
    }

    /// One pair per movie, in the movies' order; photos with no movie are returned apart.
    public static func pair(movies: [Part], photos: [Part]) -> (pairs: [Pair], lonePhotos: [URL]) {
        var unused = photos
        var pairs: [Pair] = []
        for movie in movies {
            if let id = movie.identifier?.lowercased(), !id.isEmpty,
               let i = unused.firstIndex(where: { $0.identifier?.lowercased() == id }) {
                pairs.append(Pair(movie: movie.url, photo: unused[i].url, matchedByIdentifier: true))
                unused.remove(at: i)
            } else {
                pairs.append(Pair(movie: movie.url, photo: nil, matchedByIdentifier: false))
            }
        }
        // Then by name, for what's left.
        for k in pairs.indices where pairs[k].photo == nil {
            let base = baseName(pairs[k].movie)
            if let i = unused.firstIndex(where: { baseName($0.url) == base }) {
                pairs[k].photo = unused[i].url
                unused.remove(at: i)
            }
        }
        return (pairs, unused.map(\.url))
    }

    /// "IMG_1234" for "IMG_1234.MOV", "IMG_1234.HEIC" and "IMG_1234 (1).mov".
    static func baseName(_ url: URL) -> String {
        var b = url.deletingPathExtension().lastPathComponent.lowercased()
        if let r = b.range(of: #" \(\d+\)$"#, options: .regularExpression) { b.removeSubrange(r) }
        return b
    }

    /// Frame times for a boomerang: forwards, then backwards without repeating the turning frames.
    public static func boomerangFrames(count: Int) -> [Int] {
        guard count > 1 else { return count == 1 ? [0] : [] }
        return Array(0..<count) + Array((1..<(count - 1)).reversed())
    }
}

/// Where the picture goes in Frame & Beautify Images: the canvas size and the picture's rectangle
/// (pixels from the top-left), with room for padding, a border and a shadow.
public enum BeautifyLayout {
    public struct Result: Equatable, Sendable {
        public var canvasWidth: Int
        public var canvasHeight: Int
        /// The picture itself.
        public var image: VideoLayout.Rect
        /// The picture with its border (equal to `image` without one).
        public var framed: VideoLayout.Rect
    }

    /// `padding`, `border` and `bottomBorder` are shares of the picture's shorter side.
    /// `bottomBorder` (a Polaroid's deeper bottom edge) replaces `border` at the bottom when larger.
    public static func layout(width: Int, height: Int, padding: Double, border: Double, bottomBorder: Double = 0) -> Result {
        let short = Double(min(width, height))
        let b = (max(0, border) * short).rounded()
        let bb = max(b, (max(0, bottomBorder) * short).rounded())
        let pad = (max(0, padding) * short).rounded()
        let framedW = Double(width) + 2 * b, framedH = Double(height) + b + bb
        let canvasW = Int(framedW + 2 * pad), canvasH = Int(framedH + 2 * pad)
        let framed = VideoLayout.Rect(x: pad, y: pad, width: framedW, height: framedH)
        let image = VideoLayout.Rect(x: pad + b, y: pad + b, width: Double(width), height: Double(height))
        return Result(canvasWidth: canvasW, canvasHeight: canvasH, image: image, framed: framed)
    }
}
