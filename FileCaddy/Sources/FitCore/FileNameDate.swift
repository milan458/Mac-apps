import Foundation

/// Finds the date written in a file name, as phones, cameras, WhatsApp and screenshots write it:
/// `IMG_20240512_143015`, `PXL_20240512_143015123`, `VID-20240512-WA0001`,
/// `2024-05-12 14.30.15`, `WhatsApp Image 2024-05-12 at 14.30.15`,
/// `Screenshot 2024-05-12 at 2.30.15 PM`, `Scan 2024_05_12`. Used by Fix File & Photo Dates.
public enum FileNameDate {
    // Year, month and day with the same separator (or none), not inside a longer number,
    // then optionally a time after a space, underscore, T, dash or " at ".
    static let pattern = #"(?<![0-9])((?:19|20)[0-9]{2})([-_.]?)(0[1-9]|1[0-2])\2(0[1-9]|[12][0-9]|3[01])(?![0-9])(?:(?:[ _T-]|\s+at\s+)([0-9]{1,2})[.:_-]?([0-9]{2})(?:[.:_-]?([0-9]{2}))?(?:\s?([AaPp][Mm]))?)?"#

    /// The first date in `name`, in `timeZone` (names carry local time). A date with no time
    /// is taken as noon, so it shows on the same day in nearby time zones. Nil when there is
    /// no date or it isn't a real one (31 February).
    public static func date(in name: String, timeZone: TimeZone = .current) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = name as NSString
        for match in regex.matches(in: name, range: NSRange(location: 0, length: ns.length)) {
            func group(_ i: Int) -> String? {
                let r = match.range(at: i)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            guard let year = group(1).flatMap(Int.init), let month = group(3).flatMap(Int.init),
                  let day = group(4).flatMap(Int.init) else { continue }
            var hour = 12, minute = 0, second = 0
            if let h = group(5).flatMap(Int.init), let m = group(6).flatMap(Int.init) {
                var h24 = h
                if let ampm = group(8)?.lowercased() {
                    if h >= 1 && h <= 12 {
                        h24 = ampm == "pm" ? (h % 12) + 12 : h % 12
                    } else {
                        h24 = -1
                    }
                }
                let s = group(7).flatMap(Int.init) ?? 0
                if (0...23).contains(h24) && (0...59).contains(m) && (0...59).contains(s) {
                    hour = h24
                    minute = m
                    second = s
                }
            }
            if let d = make(year: year, month: month, day: day, hour: hour, minute: minute, second: second, timeZone: timeZone) {
                return d
            }
        }
        return nil
    }

    /// A date someone typed: "2024-05-12", "2024-05-12 14:30" or "2024-05-12 14:30:15".
    public static func typed(_ text: String, timeZone: TimeZone = .current) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let first = t.first, first.isNumber else { return nil }
        return date(in: t, timeZone: timeZone)
    }

    static func make(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int, timeZone: TimeZone) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let date = cal.date(from: comps) else { return nil }
        // Reject dates that rolled over (31 February becomes 3 March).
        let back = cal.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        return date
    }
}
