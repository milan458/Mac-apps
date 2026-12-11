import Foundation

// The plain rules behind Burn in Subtitles, Merge Videos, Change Speed and Replace Audio, kept
// here so they are tested on every platform.

/// Files added together with a video that belong to it: its subtitles (Burn in Subtitles) or its
/// new soundtrack (Replace Audio).
public enum CompanionFiles {
    /// The file among `candidates` meant for `video`: the one with the same name ("talk.mov" and
    /// "talk.srt", or "talk.en.srt"), else the only candidate there is.
    public static func match(for video: URL, among candidates: [URL]) -> URL? {
        let base = video.deletingPathExtension().lastPathComponent.lowercased()
        if let same = candidates.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == base }) {
            return same
        }
        let prefixed = candidates.filter { $0.deletingPathExtension().lastPathComponent.lowercased().hasPrefix(base + ".") }
        if prefixed.count == 1 { return prefixed[0] }
        return candidates.count == 1 ? candidates[0] : nil
    }
}

extension CaptionLayout {
    /// Subtitle cues as burned-in captions, shown the way players show them: a whole cue at a time,
    /// its own line breaks kept, lines longer than `lineLength` characters wrapped, tags removed.
    /// Each line is one entry in `words`, so `CaptionChunk.lines` gives the lines as they are.
    public static func subtitleChunks(_ cues: [SubtitleCue], lineLength: Int = 42) -> [CaptionChunk] {
        var out: [CaptionChunk] = []
        for cue in cues.sorted(by: { $0.start < $1.start }) where cue.end > cue.start {
            let cleaned = SubtitleText.decodeEntities(SubtitleText.removeTags(SubtitleText.removeBraceTags(cue.text), keeping: []))
            var lines: [String] = []
            for raw in cleaned.split(whereSeparator: \.isNewline) {
                let line = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
                guard !line.isEmpty else { continue }
                lines += wrapLine(line, lineLength: lineLength)
            }
            guard !lines.isEmpty else { continue }
            let words = lines.map { TranscriptWord(text: $0, start: cue.start, duration: cue.end - cue.start) }
            out.append(CaptionChunk(start: cue.start, end: cue.end, words: words, lineWordCounts: Array(repeating: 1, count: lines.count)))
        }
        return out
    }

    /// A line split at spaces so no piece is longer than `lineLength` (a single long word stays whole).
    static func wrapLine(_ line: String, lineLength: Int) -> [String] {
        guard line.count > lineLength else { return [line] }
        let words = line.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [line] }
        // Balance the pieces: wrap at the shortest width that still gives the fewest lines.
        let fewest = wrap(words, lineLength: lineLength).count
        var width = max(1, (line.count + fewest - 1) / fewest)
        var counts = wrap(words, lineLength: width)
        while counts.count > fewest && width < lineLength {
            width += 1
            counts = wrap(words, lineLength: width)
        }
        var pieces: [String] = []
        var i = 0
        for n in counts {
            pieces.append(words[i..<i + n].joined(separator: " "))
            i += n
        }
        return pieces
    }

    /// Captions that show at some point during a video `duration` seconds long.
    public static func visible(_ chunks: [CaptionChunk], duration: Double) -> [CaptionChunk] {
        chunks.filter { $0.start < duration && $0.end > 0 }
    }
}

/// Change Speed: what the speed means for the result.
public enum SpeedChange {
    public static let range: ClosedRange<Double> = 0.25...4

    public static func validate(_ speed: Double) throws {
        guard speed.isFinite, range.contains(speed) else {
            throw ToolFailure("The speed has to be between 0.25× and 4×.", suggestion: "Use 2 for twice as fast, or 0.5 for half speed.")
        }
        guard abs(speed - 1) > 0.001 else {
            throw ToolFailure("A speed of 1× would leave the file as it is.", suggestion: "Choose a speed above 1 to speed up, or below 1 to slow down.")
        }
    }

    /// "2×", "0.5×", "1.25×".
    public static func label(_ speed: Double) -> String { trimmed(speed) + "×" }

    /// The name suffix: "talk-2x.mp4", "talk-0.5x.mp4".
    public static func suffix(_ speed: Double) -> String { "-" + trimmed(speed) + "x" }

    public static func newDuration(_ duration: Double, speed: Double) -> Double { duration / speed }

    /// Frames a second for the result: faster video keeps more of its frames (up to 60, or the
    /// source's own rate when that is higher); slower video keeps the source's rate.
    public static func frameRate(source: Double, speed: Double) -> Double {
        let fps = source > 1 ? source : 30
        guard speed > 1 else { return fps }
        return max(fps, min(fps * speed, 60))
    }

    static func trimmed(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(format: "%g", r)
    }
}

/// Replace Audio: where the new sound goes under a video of a given length.
public enum AudioBed {
    /// One copy of the new audio, from its start, placed `at` seconds into the video.
    public struct Piece: Sendable, Equatable {
        public var at: Double
        public var length: Double

        public init(at: Double, length: Double) {
            self.at = at
            self.length = length
        }
    }

    /// Shortest sound worth repeating: anything shorter would be thousands of copies.
    public static let shortestLoop = 0.5

    /// The audio laid from the start of the video: once (stopping early if the audio is shorter),
    /// or repeated until the video ends. Always cut at the video's end.
    public static func pieces(audio: Double, video: Double, loop: Bool) -> [Piece] {
        guard audio > 0.01, video > 0.01 else { return [] }
        guard loop, audio >= shortestLoop else { return [Piece(at: 0, length: min(audio, video))] }
        var out: [Piece] = []
        var at = 0.0
        while at < video - 0.01 {
            out.append(Piece(at: at, length: min(audio, video - at)))
            at += audio
        }
        return out
    }

    /// Seconds of fade at the end of the new sound when it's cut off: 2 s, or a quarter of a short video.
    public static func fadeOut(video: Double) -> Double { min(2, video / 4) }
}

/// Merge Videos: where each clip sits inside the result's frame.
public enum FrameFit {
    public struct Placement: Sendable, Equatable {
        public var scale: Double
        public var x: Double
        public var y: Double

        public init(scale: Double, x: Double, y: Double) {
            self.scale = scale
            self.x = x
            self.y = y
        }
    }

    /// Scales a `width`×`height` picture to sit in the middle of the frame: all of it showing with
    /// bars (`fill` false), or filling the frame with the edges cut off (`fill` true).
    public static func place(width: Double, height: Double, inWidth W: Double, height H: Double, fill: Bool) -> Placement {
        guard width > 0, height > 0, W > 0, H > 0 else { return Placement(scale: 1, x: 0, y: 0) }
        let scale = fill ? max(W / width, H / height) : min(W / width, H / height)
        return Placement(scale: scale, x: (W - width * scale) / 2, y: (H - height * scale) / 2)
    }
}

/// Repeating a clip (Loop Video).
public enum LoopPlan {
    /// The lengths of the pieces to put one after another: whole copies of the clip, then the part
    /// of one more copy needed to reach `target`. With `times`, that many whole copies.
    /// Returns nil when there's nothing sensible to make.
    public static func pieces(clipLength: Double, times: Int? = nil, target: Double? = nil) -> [Double]? {
        guard clipLength > 0.01, clipLength.isFinite else { return nil }
        if let target {
            guard target > clipLength + 0.01, target.isFinite else { return nil }
            let whole = Int((target / clipLength).rounded(.down))
            var out = Array(repeating: clipLength, count: whole)
            let rest = target - Double(whole) * clipLength
            if rest > 0.05 { out.append(rest) }
            return out
        }
        guard let times, times >= 2 else { return nil }
        return Array(repeating: clipLength, count: times)
    }
}

/// Moving a video's sound against its picture (Fix Audio Sync).
public enum AudioSyncPlan {
    public struct Placement: Sendable, Equatable {
        /// Where in the original sound to start reading.
        public var sourceStart: Double
        /// Where in the result that sound begins (silence before it).
        public var outputStart: Double
        /// How much sound is used.
        public var duration: Double

        public init(sourceStart: Double, outputStart: Double, duration: Double) {
            self.sourceStart = sourceStart
            self.outputStart = outputStart
            self.duration = duration
        }
    }

    /// `offset` > 0 makes the sound play later (it was early), < 0 earlier. The result keeps the
    /// picture's length: sound pushed past the end is cut off, and the gap left at one end is silent.
    public static func placement(offset: Double, audioLength: Double, videoLength: Double) -> Placement? {
        guard audioLength > 0, videoLength > 0, offset.isFinite else { return nil }
        if offset >= 0 {
            let duration = min(audioLength, videoLength - offset)
            guard duration > 0.01 else { return nil }
            return Placement(sourceStart: 0, outputStart: offset, duration: duration)
        }
        let skip = -offset
        let duration = min(audioLength - skip, videoLength)
        guard duration > 0.01 else { return nil }
        return Placement(sourceStart: skip, outputStart: 0, duration: duration)
    }

    /// "0.2 s earlier", "1.5 s later", "250 ms later".
    public static func describe(_ offset: Double) -> String {
        let amount = abs(offset)
        let text: String
        if amount < 1 {
            text = "\(Int((amount * 1000).rounded())) ms"
        } else {
            text = String(format: "%g s", (amount * 1000).rounded() / 1000)
        }
        return "\(text) \(offset > 0 ? "later" : "earlier")"
    }
}
