import Foundation

/// Reading the subtitle and caption samples stored inside MP4 and MOV files (Extract Subtitles).
/// AVFoundation hands over each sample's bytes and times; this turns them into cues.
public enum EmbeddedSubtitles {
    /// A 3GPP timed text ('tx3g') or QuickTime text sample: a 16-bit big-endian length, then the text
    /// (UTF-8, or UTF-16 with a byte order mark). Style boxes after the text are ignored.
    /// Returns "" for an empty sample (which clears the screen) and nil for bytes that aren't one.
    public static func timedText(_ bytes: [UInt8]) -> String? {
        guard bytes.count >= 2 else { return bytes.isEmpty ? "" : nil }
        let length = Int(bytes[0]) << 8 | Int(bytes[1])
        guard length > 0 else { return "" }
        guard bytes.count >= 2 + length else { return nil }
        let body = Data(bytes[2..<(2 + length)])
        let text: String?
        if body.starts(with: [0xFE, 0xFF]) || body.starts(with: [0xFF, 0xFE]) {
            text = String(data: body, encoding: .utf16)
        } else {
            text = String(data: body, encoding: .utf8) ?? String(data: body, encoding: .macOSRoman)
        }
        return text.map(normalisedLines)
    }

    /// A WebVTT-in-MP4 ('wvtt') sample: 'vttc' boxes, each with its text in a 'payl' box, or a
    /// 'vtte' box for nothing on screen. Cues shown together are joined with a line break.
    public static func webVTTSample(_ bytes: [UInt8]) -> String {
        var texts: [String] = []
        for box in boxes(bytes, in: 0..<bytes.count) where box.type == "vttc" {
            for inner in boxes(bytes, in: box.payload) where inner.type == "payl" {
                texts.append(normalisedLines(String(decoding: bytes[inner.payload], as: UTF8.self)))
            }
        }
        return texts.joined(separator: "\n")
    }

    /// The byte pairs for the first caption field ('cdat' atoms) in a CEA-608 ('c608') sample.
    public static func captionPairs(_ bytes: [UInt8]) -> [(UInt8, UInt8)] {
        var pairs: [(UInt8, UInt8)] = []
        for box in boxes(bytes, in: 0..<bytes.count) where box.type == "cdat" {
            var i = box.payload.lowerBound
            while i + 1 < box.payload.upperBound {
                pairs.append((bytes[i], bytes[i + 1]))
                i += 2
            }
        }
        return pairs
    }

    struct Box {
        let type: String
        let payload: Range<Int>
    }

    static func boxes(_ bytes: [UInt8], in range: Range<Int>) -> [Box] {
        var out: [Box] = []
        var i = range.lowerBound
        while i + 8 <= range.upperBound {
            let size = Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            guard size >= 8, i + size <= range.upperBound else { break }
            out.append(Box(type: String(decoding: bytes[(i + 4)..<(i + 8)], as: UTF8.self), payload: (i + 8)..<(i + size)))
            i += size
        }
        return out
    }

    static func normalisedLines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Cleans cues read from samples: trims them, drops empty ones, joins repeats that run on from
    /// each other, and folds a moment-long cue into the next one when the next only adds to it
    /// (roll-up captions show each line growing).
    public static func tidy(_ cues: [SubtitleCue]) -> [SubtitleCue] {
        var out: [SubtitleCue] = []
        for var cue in cues {
            cue.text = cue.text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            guard !cue.text.isEmpty, cue.end > cue.start else { continue }
            if var last = out.last, cue.start - last.end < 0.05 {
                if last.text == cue.text {
                    last.end = max(last.end, cue.end)
                    out[out.count - 1] = last
                    continue
                }
                if last.end - last.start < 0.2, cue.text.contains(last.text) {
                    cue.start = last.start
                    out[out.count - 1] = cue
                    continue
                }
            }
            out.append(cue)
        }
        return out
    }
}

/// Turns CEA-608 closed caption byte pairs (the captions on US TV and many iTunes and DVD rips)
/// into cues for one caption channel. Handles pop-on, roll-up and paint-on captions, the special
/// and accented characters, and the doubled control codes broadcasters send.
public struct CEA608Decoder {
    private enum Mode { case popOn, rollUp(Int), paintOn, text }

    private struct Screen {
        static let rowCount = 15, columnCount = 32
        var rows = Array(repeating: Array(repeating: Character(" "), count: columnCount), count: rowCount)

        mutating func put(_ ch: Character, row: Int, column: Int) {
            guard rows.indices.contains(row), (0..<Self.columnCount).contains(column) else { return }
            rows[row][column] = ch
        }

        mutating func clear() { self = Screen() }

        mutating func clearRow(_ row: Int, from column: Int = 0) {
            guard rows.indices.contains(row) else { return }
            for c in max(0, column)..<Self.columnCount { rows[row][c] = " " }
        }

        var text: String {
            rows.map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    private let channel: Int
    private var mode: Mode = .popOn
    private var shown = Screen()
    private var loading = Screen()
    private var row = 14
    private var column = 0
    private var activeChannel = 1
    private var lastControl: (UInt8, UInt8)?
    private var now = 0.0
    /// When the text being typed straight onto the screen (roll-up, paint-on) began.
    private var typingSince: Double?
    private var states: [(time: Double, text: String)] = []

    /// `channel` 1 is CC1, the main captions; 2 is CC2 (often a second language).
    public init(channel: Int = 1) {
        self.channel = channel
    }

    /// One byte pair, with or without its parity bits, at `time` seconds.
    public mutating func feed(_ first: UInt8, _ second: UInt8, at time: Double) {
        now = time
        let b1 = first & 0x7F, b2 = second & 0x7F
        if b1 == 0 && b2 == 0 { return }
        if (0x10...0x1F).contains(b1) {
            // Control codes are sent twice in a row so one survives a bad signal; act on one.
            if let last = lastControl, last == (b1, b2) {
                lastControl = nil
                return
            }
            lastControl = (b1, b2)
            activeChannel = b1 & 0x08 != 0 ? 2 : 1
            guard activeChannel == channel else { return }
            control(b1 & 0xF7, b2)
            return
        }
        lastControl = nil
        guard activeChannel == channel, b1 >= 0x20 else { return }
        put(Self.basic(b1))
        if b2 >= 0x20 { put(Self.basic(b2)) }
    }

    /// The cues, with the last one ending at `end` (the end of the video).
    public mutating func finish(at end: Double) -> [SubtitleCue] {
        commitTyping()
        var cues: [SubtitleCue] = []
        for (i, state) in states.enumerated() where !state.text.isEmpty {
            let stop = i + 1 < states.count ? states[i + 1].time : max(end, state.time + 1)
            cues.append(SubtitleCue(start: state.time, end: stop, text: state.text))
        }
        return EmbeddedSubtitles.tidy(cues)
    }

    // MARK: Codes

    private mutating func control(_ b1: UInt8, _ b2: UInt8) {
        switch (b1, b2) {
        case (0x14...0x15, 0x20...0x2F):
            command(b2)
        case (0x17, 0x21...0x23):
            column = min(Screen.columnCount - 1, column + Int(b2 - 0x20))
        case (0x11, 0x20...0x2F):
            put(" ") // mid-row style change, shown as a space
        case (0x11, 0x30...0x3F):
            put(Self.special[Int(b2 - 0x30)])
        case (0x12, 0x20...0x3F), (0x13, 0x20...0x3F):
            // Accented letters follow a plain fallback letter, which they replace.
            column = max(0, column - 1)
            put(b1 == 0x12 ? Self.extendedA[Int(b2 - 0x20)] : Self.extendedB[Int(b2 - 0x20)])
        case (0x10...0x17, 0x40...0x7F):
            preamble(b1, b2)
        default:
            break
        }
    }

    private mutating func preamble(_ b1: UInt8, _ b2: UInt8) {
        let rows: [UInt8: (Int, Int)] = [0x10: (11, 11), 0x11: (1, 2), 0x12: (3, 4), 0x13: (12, 13),
                                         0x14: (14, 15), 0x15: (5, 6), 0x16: (7, 8), 0x17: (9, 10)]
        guard let pair = rows[b1] else { return }
        let target = (b2 & 0x20 != 0 ? pair.1 : pair.0) - 1
        column = b2 & 0x10 != 0 ? Int((b2 & 0x0E) >> 1) * 4 : 0
        if case .rollUp = mode {
            // Roll-up text keeps scrolling at its base row; only the indent matters here.
            return
        }
        row = target
    }

    private mutating func command(_ code: UInt8) {
        switch code {
        case 0x20: // resume caption loading
            commitTyping()
            mode = .popOn
        case 0x21: // backspace
            column = max(0, column - 1)
            let r = row, c = column
            edit { $0.put(" ", row: r, column: c) }
        case 0x24: // delete to end of row
            let r = row, c = column
            edit { $0.clearRow(r, from: c) }
        case 0x25...0x27: // roll-up, 2 to 4 rows
            commitTyping()
            if case .rollUp = mode {} else {
                shown.clear()
                loading.clear()
                record(now, "")
                row = 14
            }
            mode = .rollUp(Int(code) - 0x23)
            column = 0
        case 0x29: // resume direct captioning (paint-on)
            commitTyping()
            mode = .paintOn
        case 0x2A, 0x2B: // text mode: not captions
            commitTyping()
            mode = .text
        case 0x2C: // erase displayed memory
            commitTyping()
            shown.clear()
            record(now, "")
        case 0x2D: // carriage return
            guard case .rollUp(let n) = mode else { return }
            commitTyping()
            let top = max(0, row - n + 1)
            for r in 0..<Screen.rowCount where r < top { shown.clearRow(r) }
            for r in top..<row { shown.rows[r] = shown.rows[r + 1] }
            shown.clearRow(row)
            column = 0
            record(now, shown.text)
        case 0x2E: // erase non-displayed memory
            loading.clear()
        case 0x2F: // end of caption: show what was loaded
            commitTyping()
            swap(&shown, &loading)
            mode = .popOn
            record(now, shown.text)
        default:
            break
        }
    }

    private mutating func edit(_ change: (inout Screen) -> Void) {
        switch mode {
        case .popOn: change(&loading)
        case .rollUp, .paintOn:
            change(&shown)
            if typingSince == nil { typingSince = now }
        case .text: break
        }
    }

    private mutating func put(_ ch: Character) {
        guard !Self.isText(mode) else { return }
        let r = row, c = column
        edit { $0.put(ch, row: r, column: c) }
        column = min(Screen.columnCount - 1, column + 1)
    }

    private static func isText(_ mode: Mode) -> Bool {
        if case .text = mode { return true }
        return false
    }

    /// Text typed straight onto the screen is recorded once its line is finished, from when it began.
    private mutating func commitTyping() {
        guard let since = typingSince else { return }
        typingSince = nil
        record(since, shown.text)
    }

    private mutating func record(_ time: Double, _ text: String) {
        let t = max(time, states.last?.time ?? time)
        if states.last?.text == text { return }
        if let last = states.last, last.time == t {
            states[states.count - 1] = (t, text)
        } else {
            states.append((t, text))
        }
    }

    // MARK: Characters

    static func basic(_ b: UInt8) -> Character {
        switch b {
        case 0x2A: return "á"
        case 0x5C: return "é"
        case 0x5E: return "í"
        case 0x5F: return "ó"
        case 0x60: return "ú"
        case 0x7B: return "ç"
        case 0x7C: return "÷"
        case 0x7D: return "Ñ"
        case 0x7E: return "ñ"
        case 0x7F: return "█"
        default: return Character(Unicode.Scalar(b))
        }
    }

    static let special: [Character] = Array("®°½¿™¢£♪à èâêîôû")
    static let extendedA: [Character] = Array("ÁÉÓÚÜü‘¡*'—©℠•“”ÀÂÇÈÊËëÎÏïÔÙùÛ«»")
    static let extendedB: [Character] = Array("ÃãÍÌìÒòÕõ{}\\^_|~ÄäÖöß¥¤¦ÅåØø┌┐└┘")
}
