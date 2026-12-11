import Foundation

/// UUIDs for UUID Generator: random (version 4) and time-ordered (version 7, RFC 9562), written
/// in the styles people paste into code and spreadsheets. Plain Foundation, so tested on Linux.
public enum UUIDMaker {
    public enum Version: String, Sendable, CaseIterable {
        case v4, v7
    }

    /// The most one run makes.
    public static let maxCount = 100_000
    /// Typed into the app ("Make UUIDs"): an empty request file; the options say how many.
    public static let typedExtension = "uuidrequest"

    /// A random UUID (version 4, variant 10xx).
    public static func v4<G: RandomNumberGenerator>(using generator: inout G) -> UUID {
        var b = randomBytes(16, using: &generator)
        b[6] = (b[6] & 0x0F) | 0x40
        b[8] = (b[8] & 0x3F) | 0x80
        return uuid(b)
    }

    /// A time-ordered UUID (version 7): the first 48 bits are Unix time in milliseconds, so UUIDs
    /// made later sort after earlier ones; the other 74 free bits are random.
    public static func v7<G: RandomNumberGenerator>(milliseconds: UInt64, using generator: inout G) -> UUID {
        var b = randomBytes(16, using: &generator)
        let ms = milliseconds & 0xFFFF_FFFF_FFFF
        for i in 0..<6 { b[i] = UInt8((ms >> (8 * UInt64(5 - i))) & 0xFF) }
        b[6] = (b[6] & 0x0F) | 0x70
        b[8] = (b[8] & 0x3F) | 0x80
        return uuid(b)
    }

    /// `count` UUIDs. Version 7 ones made in the same millisecond are put in order, so the whole
    /// list sorts the same way it was made.
    public static func make<G: RandomNumberGenerator>(_ count: Int, version: Version, now: Date = Date(),
                                                      using generator: inout G) -> [UUID] {
        guard count > 0 else { return [] }
        switch version {
        case .v4:
            return (0..<count).map { _ in v4(using: &generator) }
        case .v7:
            let ms = UInt64(max(0, (now.timeIntervalSince1970 * 1000).rounded(.down)))
            return (0..<count).map { _ in v7(milliseconds: ms, using: &generator) }
                .sorted { bytes($0).lexicographicallyPrecedes(bytes($1)) }
        }
    }

    public static func make(_ count: Int, version: Version, now: Date = Date()) -> [UUID] {
        var g = SystemRandomNumberGenerator()
        return make(count, version: version, now: now, using: &g)
    }

    /// "550e8400-e29b-41d4-a716-446655440000" in the chosen style.
    public static func format(_ id: UUID, uppercase: Bool, hyphens: Bool, braces: Bool = false) -> String {
        var s = id.uuidString
        s = uppercase ? s.uppercased() : s.lowercased()
        if !hyphens { s = s.replacingOccurrences(of: "-", with: "") }
        if braces { s = "{" + s + "}" }
        return s
    }

    /// 4 for random UUIDs, 7 for time-ordered ones.
    public static func version(of id: UUID) -> Int { Int(bytes(id)[6] >> 4) }

    /// True for the RFC 9562 variant (the top bits of byte 8 are 10).
    public static func isRFCVariant(_ id: UUID) -> Bool { bytes(id)[8] & 0xC0 == 0x80 }

    /// When a version 7 UUID was made.
    public static func date(ofV7 id: UUID) -> Date? {
        let b = bytes(id)
        guard b[6] >> 4 == 7 else { return nil }
        var ms: UInt64 = 0
        for i in 0..<6 { ms = (ms << 8) | UInt64(b[i]) }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    public static func bytes(_ id: UUID) -> [UInt8] {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15]
    }

    static func uuid(_ b: [UInt8]) -> UUID {
        UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    static func randomBytes<G: RandomNumberGenerator>(_ n: Int, using generator: inout G) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(n)
        while out.count < n {
            var word = generator.next()
            for _ in 0..<8 where out.count < n {
                out.append(UInt8(word & 0xFF))
                word >>= 8
            }
        }
        return out
    }
}
