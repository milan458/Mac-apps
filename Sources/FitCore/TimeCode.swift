import Foundation

/// Times typed by people ("90", "1:30", "01:02:03.5", "1m30s") and times shown to them.
public enum TimeCode {
    public static func parse(_ text: String) -> Double? {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !s.isEmpty else { return nil }
        if s.contains(":") {
            let parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count <= 3, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
            var total = 0.0
            for (i, part) in parts.enumerated() {
                guard let v = Double(part), v >= 0 else { return nil }
                if i < parts.count - 1 && (part.contains(".") || (i > 0 && v >= 60)) { return nil }
                if i == parts.count - 1 && parts.count > 1 && v >= 60 { return nil }
                total = total * 60 + v
            }
            return total
        }
        if s.hasSuffix("s") || s.contains("m") || s.contains("h") {
            var total = 0.0, number = ""
            for ch in s {
                if ch.isNumber || ch == "." { number.append(ch); continue }
                guard let v = Double(number) else { return nil }
                switch ch {
                case "h": total += v * 3600
                case "m": total += v * 60
                case "s": total += v
                default: return nil
                }
                number = ""
            }
            if !number.isEmpty { return nil }
            return total
        }
        guard let v = Double(s), v >= 0 else { return nil }
        return v
    }

    /// "1:05", "1:02:03", "0:07.25" (fraction only when present).
    public static func format(_ seconds: Double) -> String {
        let s = max(0, seconds)
        let whole = Int(s)
        let frac = s - Double(whole)
        let h = whole / 3600, m = (whole % 3600) / 60, sec = whole % 60
        var out = h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
        if frac >= 0.005 {
            var f = String(format: "%.2f", frac)
            f.removeFirst() // "0.25" -> ".25"
            out += f
        }
        return out
    }
}

public struct SubtitleCue: Sendable, Equatable, Codable {
    public var start: Double
    public var end: Double
    public var text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

/// SRT and WebVTT writers for Transcribe (and Burn-in Subtitles later).
public enum Subtitles {
    public static func srt(_ cues: [SubtitleCue]) -> String {
        cues.enumerated().map { i, c in
            "\(i + 1)\n\(stamp(c.start, separator: ",")) --> \(stamp(c.end, separator: ","))\n\(c.text.trimmingCharacters(in: .whitespacesAndNewlines))\n"
        }.joined(separator: "\n")
    }

    public static func vtt(_ cues: [SubtitleCue]) -> String {
        "WEBVTT\n\n" + cues.map { c in
            "\(stamp(c.start, separator: ".")) --> \(stamp(c.end, separator: "."))\n\(c.text.trimmingCharacters(in: .whitespacesAndNewlines))\n"
        }.joined(separator: "\n")
    }

    public static func plainText(_ cues: [SubtitleCue]) -> String {
        cues.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// "01:02:03,450".
    public static func stamp(_ seconds: Double, separator: String) -> String {
        let totalMs = Int((max(0, seconds) * 1000).rounded())
        let h = totalMs / 3_600_000, m = (totalMs / 60_000) % 60, s = (totalMs / 1000) % 60, ms = totalMs % 1000
        return String(format: "%02d:%02d:%02d", h, m, s) + separator + String(format: "%03d", ms)
    }
}
