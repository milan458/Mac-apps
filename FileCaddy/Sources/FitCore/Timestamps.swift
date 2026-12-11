import Foundation

/// The unit of a numeric timestamp.
public enum TimestampUnit: String, Codable, Sendable, CaseIterable {
    /// Chosen from the number of digits, as log tools do.
    case auto
    case seconds, milliseconds, microseconds, nanoseconds

    public var title: String {
        switch self {
        case .auto: return "automatic"
        case .seconds: return "seconds"
        case .milliseconds: return "milliseconds"
        case .microseconds: return "microseconds"
        case .nanoseconds: return "nanoseconds"
        }
    }
}

/// The ways Timestamp Converter writes a moment.
public enum TimestampFormat: String, Codable, Sendable, CaseIterable {
    /// Numbers become ISO 8601 dates; dates become Unix seconds.
    case auto
    case unixSeconds, unixMilliseconds
    /// ISO 8601 in the chosen time zone, with its offset: 2026-12-04T15:30:00+01:00.
    case iso
    /// ISO 8601 in UTC: 2026-12-04T14:30:00Z.
    case isoUTC
    /// Email-style: Fri, 04 Dec 2026 15:30:00 +0100.
    case rfc2822
    /// For people: Friday 4 December 2026, 15:30:00.
    case readable

    public var title: String {
        switch self {
        case .auto: return "converted"
        case .unixSeconds: return "Unix seconds"
        case .unixMilliseconds: return "Unix milliseconds"
        case .iso: return "ISO 8601"
        case .isoUTC: return "ISO 8601 UTC"
        case .rfc2822: return "RFC 2822"
        case .readable: return "date and time"
        }
    }
}

/// A moment read from text, and how it was read.
public struct ParsedTimestamp: Sendable, Equatable {
    public enum Source: Sendable, Equatable {
        /// A number, in this unit.
        case number(TimestampUnit)
        /// A written date; `zoneGiven` when it said its own time zone or offset.
        case date(zoneGiven: Bool)
        case now
    }

    public var date: Date
    public var source: Source

    public var isNumber: Bool {
        if case .number = source { return true }
        return false
    }
}

/// Unix timestamps ⇄ ISO 8601, RFC 2822 and readable dates, in any time zone. The same rules as the
/// website's /unix-timestamp-converter/: the unit is guessed from the number of digits, and
/// microseconds and nanoseconds are divided as whole numbers so they keep their precision.
/// Written by hand rather than with DateFormatter so the results are identical on every platform.
public enum Timestamps {
    // MARK: Reading

    /// Seconds below 10^11 (up to the year 5138), then milliseconds, microseconds, nanoseconds.
    public static func guessUnit(_ magnitude: Double) -> TimestampUnit {
        if magnitude < 1e11 { return .seconds }
        if magnitude < 1e14 { return .milliseconds }
        if magnitude < 1e17 { return .microseconds }
        return .nanoseconds
    }

    /// Reads a Unix timestamp ("1767225600", "1,767,225,600,000"), an ISO 8601 date
    /// ("2026-12-04T14:30:00Z", "2026-12-04 14:30", "2026-12-04"), an RFC 2822 date
    /// ("Fri, 04 Dec 2026 14:30:00 +0000") or "now". Dates without a zone are read in `timeZone`.
    public static func parse(_ text: String, unit: TimestampUnit = .auto, timeZone: TimeZone, now: Date = Date()) -> ParsedTimestamp? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !raw.isEmpty else { return nil }
        if raw.lowercased() == "now" { return ParsedTimestamp(date: now, source: .now) }

        let number = raw.filter { $0 != "," && $0 != "_" && $0 != " " }
        if number.range(of: #"^[-+]?\d+(\.\d+)?$"#, options: .regularExpression) != nil, let value = Double(number) {
            let chosen = unit == .auto ? guessUnit(abs(value)) : unit
            let seconds: Double
            let digits = number.hasPrefix("+") ? String(number.dropFirst()) : number
            if (chosen == .microseconds || chosen == .nanoseconds), !digits.contains("."), let whole = Int64(digits) {
                let perMillisecond: Int64 = chosen == .microseconds ? 1_000 : 1_000_000
                seconds = Double(whole / perMillisecond) / 1_000
            } else {
                switch chosen {
                case .milliseconds: seconds = value / 1_000
                case .microseconds: seconds = value / 1_000_000
                case .nanoseconds: seconds = value / 1_000_000_000
                default: seconds = value
                }
            }
            guard seconds.isFinite, abs(seconds) < 253_402_300_800 else { return nil } // before year 10000
            return ParsedTimestamp(date: Date(timeIntervalSince1970: seconds), source: .number(chosen))
        }
        if let parsed = parseISO(raw, timeZone: timeZone) { return parsed }
        if let parsed = parseRFC2822(raw) { return parsed }
        return nil
    }

    static let isoPattern = #"^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[Tt ]+(\d{1,2}):(\d{2})(?::(\d{2})(?:[.,](\d{1,9}))?)?)?\s*(Z|z|UTC|GMT|[+-]\d{2}(?::?\d{2})?)?$"#

    static func parseISO(_ text: String, timeZone: TimeZone) -> ParsedTimestamp? {
        guard let groups = match(isoPattern, in: text), groups.count == 9 else { return nil }
        func int(_ i: Int) -> Int? { groups[i].flatMap { Int($0) } }
        guard let year = int(1), let month = int(2), let day = int(3) else { return nil }
        let hour = int(4) ?? 0, minute = int(5) ?? 0, second = int(6) ?? 0
        var nanos = 0
        if let fraction = groups[7] {
            let padded = (fraction + "000000000").prefix(9)
            nanos = Int(padded) ?? 0
        }
        var zone = timeZone
        var zoneGiven = false
        if let z = groups[8] {
            zoneGiven = true
            guard let offset = offsetSeconds(z), let tz = TimeZone(secondsFromGMT: offset) else { return nil }
            zone = tz
        }
        guard let date = makeDate(year: year, month: month, day: day, hour: hour, minute: minute, second: second,
                                  nanosecond: nanos, timeZone: zone) else { return nil }
        return ParsedTimestamp(date: date, source: .date(zoneGiven: zoneGiven))
    }

    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    static let rfcPattern = #"^(?:[A-Za-z]{3},?\s*)?(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(GMT|UTC|UT|Z|[+-]\d{4}|[ECMP][SD]T)?$"#

    static func parseRFC2822(_ text: String) -> ParsedTimestamp? {
        guard let groups = match(rfcPattern, in: text), groups.count == 8 else { return nil }
        guard let day = groups[1].flatMap({ Int($0) }), let monthName = groups[2]?.lowercased(),
              let monthIndex = months.firstIndex(of: monthName), let year = groups[3].flatMap({ Int($0) }),
              let hour = groups[4].flatMap({ Int($0) }), let minute = groups[5].flatMap({ Int($0) }) else { return nil }
        let second = groups[6].flatMap { Int($0) } ?? 0
        var offset = 0
        if let z = groups[7] {
            let named: [String: Int] = ["EST": -5, "EDT": -4, "CST": -6, "CDT": -5, "MST": -7, "MDT": -6, "PST": -8, "PDT": -7]
            if let hours = named[z.uppercased()] {
                offset = hours * 3_600
            } else {
                guard let o = offsetSeconds(z) else { return nil }
                offset = o
            }
        }
        guard let tz = TimeZone(secondsFromGMT: offset),
              let date = makeDate(year: year, month: monthIndex + 1, day: day, hour: hour, minute: minute, second: second,
                                  nanosecond: 0, timeZone: tz) else { return nil }
        return ParsedTimestamp(date: date, source: .date(zoneGiven: groups[7] != nil))
    }

    /// A time zone as people type it: empty for `fallback` (this Mac's), "UTC", a name like
    /// "Europe/London", an abbreviation like "EST", or an offset like "+05:30". nil if unknown.
    public static func timeZone(named text: String, fallback: TimeZone = .current) -> TimeZone? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s.lowercased() == "local" { return fallback }
        if ["utc", "gmt", "z", "ut"].contains(s.lowercased()) { return TimeZone(secondsFromGMT: 0) }
        if let zone = TimeZone(identifier: s) { return zone }
        if let zone = TimeZone(identifier: s.replacingOccurrences(of: " ", with: "_")) { return zone }
        var offsetText = s.uppercased()
        for prefix in ["UTC", "GMT"] where offsetText.hasPrefix(prefix) { offsetText = String(offsetText.dropFirst(prefix.count)) }
        if offsetText.count == 2 || offsetText.count == 3, let hours = Int(offsetText), offsetText.first == "+" || offsetText.first == "-" {
            return TimeZone(secondsFromGMT: hours * 3_600)
        }
        if let seconds = offsetSeconds(offsetText) { return TimeZone(secondsFromGMT: seconds) }
        if s.count <= 5, let zone = TimeZone(abbreviation: s.uppercased()) { return zone }
        return nil
    }

    /// "Z", "UTC", "+01:00", "-0530", "+02" → seconds east of UTC.
    static func offsetSeconds(_ text: String) -> Int? {
        let z = text.uppercased()
        if ["Z", "UTC", "GMT", "UT"].contains(z) { return 0 }
        guard let sign = z.first, sign == "+" || sign == "-" else { return nil }
        let digits = z.dropFirst().filter(\.isNumber)
        guard digits.count == 2 || digits.count == 4 else { return nil }
        let h = Int(digits.prefix(2)) ?? 0
        let m = digits.count == 4 ? Int(digits.suffix(2)) ?? 0 : 0
        guard h <= 18, m < 60 else { return nil }
        return (sign == "-" ? -1 : 1) * (h * 3_600 + m * 60)
    }

    static func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int, nanosecond: Int,
                         timeZone: TimeZone) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day), (0...23).contains(hour), (0...59).contains(minute),
              (0...60).contains(second) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var c = DateComponents()
        c.year = year
        c.month = month
        c.day = day
        c.hour = hour
        c.minute = minute
        c.second = min(second, 59)
        guard let date = calendar.date(from: c) else { return nil }
        // Calendar rolls 31 February over into March; that's a typo, not a date.
        guard calendar.component(.day, from: date) == day else { return nil }
        return date.addingTimeInterval(Double(nanosecond) / 1e9 + (second == 60 ? 1 : 0))
    }

    /// The capture groups of `pattern` in `text` (index 0 is the whole match), nil if no match.
    static func match(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i -> String? in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    // MARK: Writing

    struct Parts {
        var year, month, day, hour, minute, second, weekday, millisecond: Int
        var offset: Int
    }

    static func parts(_ date: Date, timeZone: TimeZone) -> Parts {
        let totalMs = (date.timeIntervalSince1970 * 1_000).rounded()
        let wholeSeconds = (totalMs / 1_000).rounded(.down)
        let ms = Int(totalMs - wholeSeconds * 1_000)
        let whole = Date(timeIntervalSince1970: wholeSeconds)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: whole)
        return Parts(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1, hour: c.hour ?? 0, minute: c.minute ?? 0,
                     second: c.second ?? 0, weekday: c.weekday ?? 1, millisecond: ms,
                     offset: timeZone.secondsFromGMT(for: whole))
    }

    static func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }

    static func year(_ v: Int) -> String {
        let s = String(abs(v))
        return (v < 0 ? "-" : "") + String(repeating: "0", count: max(0, 4 - s.count)) + s
    }

    static func offsetText(_ seconds: Int, colon: Bool) -> String {
        let sign = seconds < 0 ? "-" : "+"
        let a = abs(seconds)
        return sign + two(a / 3_600) + (colon ? ":" : "") + two((a % 3_600) / 60)
    }

    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                             "November", "December"]

    public static func format(_ date: Date, _ format: TimestampFormat, timeZone: TimeZone) -> String {
        let t = date.timeIntervalSince1970
        switch format {
        case .unixSeconds, .auto:
            let ms = (t * 1_000).rounded()
            if ms.truncatingRemainder(dividingBy: 1_000) == 0 { return String(Int64(ms / 1_000)) }
            var s = String(format: "%.3f", ms / 1_000)
            while s.hasSuffix("0") { s.removeLast() }
            return s
        case .unixMilliseconds:
            return String(Int64((t * 1_000).rounded()))
        case .isoUTC, .iso:
            let zone = format == .isoUTC ? TimeZone(secondsFromGMT: 0)! : timeZone
            let p = parts(date, timeZone: zone)
            var s = "\(year(p.year))-\(two(p.month))-\(two(p.day))T\(two(p.hour)):\(two(p.minute)):\(two(p.second))"
            if p.millisecond != 0 { s += "." + String(format: "%03d", p.millisecond) }
            return s + (p.offset == 0 ? "Z" : offsetText(p.offset, colon: true))
        case .rfc2822:
            let p = parts(date, timeZone: timeZone)
            let wd = String(weekdayNames[(p.weekday - 1 + 7) % 7].prefix(3))
            let mo = String(monthNames[p.month - 1].prefix(3))
            return "\(wd), \(two(p.day)) \(mo) \(year(p.year)) \(two(p.hour)):\(two(p.minute)):\(two(p.second)) \(offsetText(p.offset, colon: false))"
        case .readable:
            let p = parts(date, timeZone: timeZone)
            return "\(weekdayNames[(p.weekday - 1 + 7) % 7]) \(p.day) \(monthNames[p.month - 1]) \(year(p.year)), "
                + "\(two(p.hour)):\(two(p.minute)):\(two(p.second)) (UTC\(p.offset == 0 ? "" : offsetText(p.offset, colon: true)))"
        }
    }

    /// "3 days ago", "in 2 hours", "just now".
    public static func relative(_ date: Date, now: Date) -> String {
        let diff = date.timeIntervalSince(now)
        let a = abs(diff)
        if a < 1 { return "just now" }
        let units: [(Double, String)] = [(31_557_600, "year"), (2_629_800, "month"), (86_400, "day"), (3_600, "hour"), (60, "minute"), (1, "second")]
        for (size, name) in units where a >= size {
            let n = Int((a / size).rounded(.down))
            let text = "\(n) \(name)\(n == 1 ? "" : "s")"
            return diff < 0 ? "\(text) ago" : "in \(text)"
        }
        return "just now"
    }

    /// How a value was read, for the report.
    public static func describe(_ parsed: ParsedTimestamp, input: String, timeZone: TimeZone) -> String {
        switch parsed.source {
        case .number(let unit):
            let digits = input.filter(\.isNumber).count
            return "Read as \(unit.title) (\(digits) digit\(digits == 1 ? "" : "s"))."
        case .date(let zoneGiven):
            return zoneGiven ? "Read with the time zone it gives." : "Read as \(timeZone.identifier) time."
        case .now:
            return "The time when this ran."
        }
    }

    /// One block of the report for each line of `lines` (blank lines skipped).
    public static func report(_ lines: [String], unit: TimestampUnit, timeZone: TimeZone, now: Date = Date())
        -> (text: String, converted: Int, unreadable: [String]) {
        var out: [String] = []
        var converted = 0
        var unreadable: [String] = []
        let zone = timeZone.identifier
        for line in lines {
            let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty { continue }
            out.append(value)
            guard let p = parse(value, unit: unit, timeZone: timeZone, now: now) else {
                out.append("  Not a timestamp or a date FileCaddy can read. Try 1767225600, 1767225600000 or 2026-12-04T14:30:00Z.")
                out.append("")
                unreadable.append(value)
                continue
            }
            converted += 1
            out.append("  " + describe(p, input: value, timeZone: timeZone))
            out.append("  Unix seconds:       \(format(p.date, .unixSeconds, timeZone: timeZone))")
            out.append("  Unix milliseconds:  \(format(p.date, .unixMilliseconds, timeZone: timeZone))")
            out.append("  ISO 8601 (UTC):     \(format(p.date, .isoUTC, timeZone: timeZone))")
            out.append("  ISO 8601 (\(zone)): \(format(p.date, .iso, timeZone: timeZone))")
            out.append("  RFC 2822:           \(format(p.date, .rfc2822, timeZone: timeZone))")
            out.append("  \(zone): \(format(p.date, .readable, timeZone: timeZone))")
            out.append("  Relative:           \(relative(p.date, now: now))")
            out.append("")
        }
        return (out.joined(separator: "\n"), converted, unreadable)
    }

    // MARK: CSV columns

    /// True when a value reads as a timestamp that's plausible in a spreadsheet: a date, or a number
    /// that lands between 1970 and 2100 (so IDs, prices and counts aren't mistaken for times).
    static func plausible(_ value: String, unit: TimestampUnit, timeZone: TimeZone) -> ParsedTimestamp? {
        guard let p = parse(value, unit: unit, timeZone: timeZone), p.source != .now else { return nil }
        if p.isNumber {
            let t = p.date.timeIntervalSince1970
            guard t >= 0, t < 4_102_444_800 else { return nil }
            if unit == .auto, value.filter(\.isNumber).count < 9 { return nil }
        }
        return p
    }

    /// The column `spec` names (a header, or a number counted from 1), or with `spec` empty the
    /// first column whose values are mostly timestamps or dates.
    public static func column(in table: CSV.Table, spec: String, unit: TimestampUnit, timeZone: TimeZone) throws -> Int {
        let s = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty {
            if let i = table.header.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(s) == .orderedSame }) {
                return i
            }
            if let n = Int(s), n >= 1, n <= max(table.header.count, table.rows.map(\.count).max() ?? 0) { return n - 1 }
            throw ToolFailure("This file has no column called “\(s)”.",
                              suggestion: table.header.isEmpty ? "Type the column's number instead." : "Its columns are: \(table.header.joined(separator: ", ")).")
        }
        let width = max(table.header.count, table.rows.prefix(200).map(\.count).max() ?? 0)
        for c in 0..<width {
            let values = table.rows.prefix(200).compactMap { c < $0.count ? $0[c] : nil }
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !values.isEmpty else { continue }
            let good = values.filter { plausible($0, unit: unit, timeZone: timeZone) != nil }.count
            if Double(good) >= Double(values.count) * 0.8 { return c }
        }
        throw ToolFailure("No column of timestamps or dates was found.",
                          suggestion: "Type the column's name or number in Column.")
    }

    /// Adds a converted copy of `column` right after it. `format` .auto writes numbers as ISO 8601
    /// in `timeZone` and dates as Unix seconds (whichever most of the column is). Cells that don't
    /// read as a time are left empty and counted.
    public static func convert(_ table: CSV.Table, column: Int, to format: TimestampFormat, unit: TimestampUnit,
                               timeZone: TimeZone) -> (table: CSV.Table, header: String, converted: Int, unreadable: Int) {
        var parsed: [ParsedTimestamp?] = []
        var numbers = 0, dates = 0
        for row in table.rows {
            let value = column < row.count ? row[column].trimmingCharacters(in: .whitespaces) : ""
            let p = value.isEmpty ? nil : parse(value, unit: unit, timeZone: timeZone)
            if let p { if p.isNumber { numbers += 1 } else { dates += 1 } }
            parsed.append(p)
        }
        let target: TimestampFormat = format == .auto ? (numbers >= dates ? .iso : .unixSeconds) : format
        let source = column < table.header.count ? table.header[column] : "Column \(column + 1)"
        let header = "\(source) (\(target.title))"
        var out = table
        if out.header.count < column + 1 { out.header += [String](repeating: "", count: column + 1 - out.header.count) }
        out.header.insert(header, at: column + 1)
        var converted = 0, unreadable = 0
        for (i, row) in table.rows.enumerated() {
            var r = row
            if r.count < column + 1 { r += [String](repeating: "", count: column + 1 - r.count) }
            let value = r[column].trimmingCharacters(in: .whitespaces)
            var cell = ""
            if let p = parsed[i] {
                cell = Self.format(p.date, target, timeZone: timeZone)
                converted += 1
            } else if !value.isEmpty {
                unreadable += 1
            }
            r.insert(cell, at: column + 1)
            out.rows[i] = r
        }
        return (out, header, converted, unreadable)
    }
}
