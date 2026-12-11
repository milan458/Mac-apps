import Foundation

/// A JSON Web Token taken apart: its header and payload decoded from base64url, the claims
/// explained with readable dates, and whether it has expired. Checking an HMAC signature needs
/// CryptoKit, so the tool does that (`signingInput`, `signature`, `hmacBits`); this works on Linux too.
/// Same rules as the website's /jwt-decoder/ page.
public struct JWTToken: Sendable, Equatable {
    /// The token's parts as written (three for a signed token, five for an encrypted one).
    public let parts: [String]
    public let header: DataNode
    /// nil when the payload isn't JSON (it's then shown as text) or the token is encrypted.
    public let payload: DataNode?
    public let payloadText: String
    public let signature: Data

    public var isEncrypted: Bool { parts.count == 5 }
    public var algorithm: String { header.jwtMember("alg")?.cellText ?? "" }
    public var isUnsigned: Bool { algorithm.lowercased() == "none" }
    /// What was signed: the first two parts with the dot between them.
    public var signingInput: Data { Data("\(parts[0]).\(parts[1])".utf8) }
    /// 256, 384 or 512 for HS256, HS384 and HS512; nil for other algorithms.
    public var hmacBits: Int? {
        switch algorithm.uppercased() {
        case "HS256": return 256
        case "HS384": return 384
        case "HS512": return 512
        default: return nil
        }
    }

    // MARK: Reading

    /// Strips what usually comes with a pasted token: "Bearer ", "Authorization: Bearer ",
    /// quotes and line breaks.
    public static func clean(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["authorization:", "bearer"] where t.lowercased().hasPrefix(prefix) {
            t = String(t.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        if t.lowercased().hasPrefix("bearer") { t = String(t.dropFirst(6)) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'` "))
        return String(t.filter { !$0.isWhitespace })
    }

    /// Every token in a piece of text (a log, a .env file, a JSON response), in order, without repeats.
    public static func tokens(in text: String) -> [String] {
        let pattern = #"eyJ[A-Za-z0-9_-]{2,}\.[A-Za-z0-9_-]*(\.[A-Za-z0-9_-]*){1,3}"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let t = ns.substring(with: m.range)
            let dots = t.filter { $0 == "." }.count
            guard dots == 2 || dots == 4, seen.insert(t).inserted else { continue }
            out.append(t)
        }
        return out
    }

    public static func parse(_ raw: String) throws -> JWTToken {
        let t = clean(raw)
        guard !t.isEmpty else { throw ToolFailure("There's no token to decode.", suggestion: "Paste a token: three parts separated by dots, starting with eyJ.") }
        let parts = t.components(separatedBy: ".")
        if parts.count == 5 {
            guard let h = base64URLDecode(parts[0]), let header = try? JSONText.parse(h) else {
                throw ToolFailure("This doesn't look like a JWT.", suggestion: "Check that the whole token was copied.")
            }
            return JWTToken(parts: parts, header: header, payload: nil, payloadText: "", signature: Data())
        }
        guard parts.count == 3 else {
            throw ToolFailure("A JWT has three parts separated by dots; this has \(parts.count).",
                              suggestion: "Check that the whole token was copied.")
        }
        guard let h = base64URLDecode(parts[0]), let header = try? JSONText.parse(h), case .object = header else {
            throw ToolFailure("The first part (the header) isn't valid base64url JSON, so this isn't a JWT, or it was cut short.",
                              suggestion: "Check that the whole token was copied.")
        }
        guard let p = base64URLDecode(parts[1]) else {
            throw ToolFailure("The middle part (the payload) isn't valid base64url.", suggestion: "Check that the whole token was copied.")
        }
        guard let signature = parts[2].isEmpty ? Data() : base64URLDecode(parts[2]) else {
            throw ToolFailure("The last part (the signature) isn't valid base64url.", suggestion: "Check that the whole token was copied.")
        }
        let payload = try? JSONText.parse(p)
        return JWTToken(parts: parts, header: header, payload: payload,
                        payloadText: String(decoding: p, as: UTF8.self), signature: signature)
    }

    public static func base64URLDecode(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard b.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "=") }) else { return nil }
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }

    public static func base64URLEncode(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: Claims

    public struct Claim: Sendable, Equatable {
        public var key: String
        public var value: String
        /// What the claim means ("Expires", "Issuer: who made the token"), for the standard ones.
        public var meaning: String?
        /// For time claims (exp, iat, nbf…): the moment it names.
        public var date: Date?
    }

    static let meanings: [String: String] = [
        "iss": "Issuer: who made the token", "sub": "Subject: who the token is about", "aud": "Audience: who the token is for",
        "exp": "Expires", "nbf": "Not valid before", "iat": "Issued at", "jti": "Token ID", "azp": "Authorised party",
        "scope": "Scopes", "scp": "Scopes", "auth_time": "Signed in at", "nonce": "Nonce", "sid": "Session ID",
        "client_id": "Client ID", "email": "Email", "email_verified": "Email verified", "name": "Name", "roles": "Roles",
        "groups": "Groups", "tid": "Tenant ID", "updated_at": "Profile updated",
    ]
    static let headerMeanings: [String: String] = [
        "alg": "Signing algorithm", "typ": "Type", "kid": "Key ID", "cty": "Content type", "jku": "Key set URL",
        "x5t": "Certificate thumbprint", "enc": "Encryption",
    ]
    static let timeClaims: Set<String> = ["exp", "nbf", "iat", "auth_time", "updated_at"]

    public var claims: [Claim] { Self.claims(of: payload, meanings: Self.meanings) }
    public var headerClaims: [Claim] { Self.claims(of: header, meanings: Self.headerMeanings) }

    static func claims(of node: DataNode?, meanings: [String: String]) -> [Claim] {
        guard case .object(let members)? = node else { return [] }
        return members.map { m in
            var date: Date?
            if timeClaims.contains(m.key), case .number(let n) = m.value, let seconds = Double(n) { date = Date(timeIntervalSince1970: seconds) }
            let value: String
            if case .string(let s) = m.value { value = s } else { value = JSONText.format(m.value, indent: nil) }
            return Claim(key: m.key, value: value, meaning: meanings[m.key], date: date)
        }
    }

    public func date(_ claim: String) -> Date? { claims.first { $0.key == claim }?.date }

    // MARK: Status

    public enum Status: Sendable, Equatable {
        case encrypted
        case unsigned
        case expired(Date)
        case notYetValid(Date)
        case valid(expires: Date)
        case noExpiry
    }

    public func status(now: Date) -> Status {
        if isEncrypted { return .encrypted }
        if isUnsigned { return .unsigned }
        if let exp = date("exp"), exp < now { return .expired(exp) }
        if let nbf = date("nbf"), nbf > now { return .notYetValid(nbf) }
        if let exp = date("exp") { return .valid(expires: exp) }
        return .noExpiry
    }

    /// One plain sentence about the token, like the website's status line.
    public func summary(now: Date) -> String {
        let alg = algorithm.isEmpty ? "an unknown algorithm" : algorithm
        switch status(now: now) {
        case .encrypted:
            return "Encrypted token (JWE, \(header.jwtMember("enc")?.cellText ?? "unknown encryption")): only its header can be read without the key."
        case .unsigned:
            return "Unsigned token (alg: none). Anyone could have written it; never accept one like this."
        case .expired(let d): return "Expired \(Self.relative(d, now: now))."
        case .notYetValid(let d): return "Not valid yet: starts \(Self.relative(d, now: now))."
        case .valid(let d): return "Not expired: expires \(Self.relative(d, now: now)). Signed with \(alg)."
        case .noExpiry: return "Decoded. It has no expiry time (exp). Signed with \(alg)."
        }
    }

    /// "in 55 minutes", "3 days ago", "just now".
    public static func relative(_ date: Date, now: Date) -> String {
        let s = date.timeIntervalSince(now)
        let a = abs(s)
        if a < 45 { return "just now" }
        let units: [(Double, String)] = [(60, "minute"), (3600, "hour"), (86_400, "day"), (2_592_000, "month"), (31_536_000, "year")]
        var unit = units[0]
        for u in units where a >= u.0 * 0.95 { unit = u }
        let n = max(1, Int((a / unit.0).rounded()))
        let text = "\(n) \(unit.1)\(n == 1 ? "" : "s")"
        return s > 0 ? "in \(text)" : "\(text) ago"
    }

    // MARK: Reports

    /// A readable report: status, claims with dates, the header, and the decoded JSON.
    /// `verification` is the signature check's sentence, when one was made.
    public func report(now: Date, timeZone: TimeZone, verification: String? = nil) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm:ss zzz"
        var lines = [summary(now: now)]
        if let verification { lines.append(verification) }
        func add(_ title: String, _ list: [Claim]) {
            guard !list.isEmpty else { return }
            lines += ["", title]
            let width = min(list.map(\.key.count).max() ?? 0, 20)
            for c in list {
                var line = "  " + c.key.padding(toLength: max(width, c.key.count), withPad: " ", startingAt: 0) + "  " + c.value
                if let d = c.date { line += "  (\(f.string(from: d)), \(Self.relative(d, now: now)))" }
                if let m = c.meaning { line += "  · \(m)" }
                lines.append(line)
            }
        }
        add("Claims", claims)
        add("Header", headerClaims)
        lines += ["", "Header JSON", JSONText.format(header)]
        if let payload {
            lines += ["", "Payload JSON", JSONText.format(payload)]
        } else if !isEncrypted {
            lines += ["", "Payload (not JSON)", payloadText]
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The decoded token as JSON: header, payload, and the status at `now`.
    public func json(now: Date) -> String {
        var members = [DataMember("header", header)]
        if let payload { members.append(DataMember("payload", payload)) } else if !isEncrypted {
            members.append(DataMember("payload", .string(payloadText)))
        }
        members.append(DataMember("status", .string(summary(now: now))))
        if !signature.isEmpty { members.append(DataMember("signature", .string(parts[2]))) }
        return JSONText.format(.object(members)) + "\n"
    }
}

extension DataNode {
    /// An object's member by key.
    func jwtMember(_ key: String) -> DataNode? {
        guard case .object(let members) = self else { return nil }
        return members.first { $0.key == key }?.value
    }
}
