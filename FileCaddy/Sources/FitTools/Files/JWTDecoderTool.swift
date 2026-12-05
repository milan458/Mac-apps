import CryptoKit
import Foundation
import FitCore

/// JWT Decoder: shows what's inside a JSON Web Token (the login tokens apps and APIs pass around):
/// its header and claims with readable dates, whether it has expired, and, given the secret,
/// whether an HS256, HS384 or HS512 signature is genuine (CryptoKit HMAC). Takes tokens pasted in
/// the app, or any text file that has tokens in it (a log, a .env file, an API response).
/// Decoding is `JWTToken` in FitCore, the same rules as the website's /jwt-decoder/ page.
/// Nothing is sent anywhere.
public struct JWTDecoderTool: FileTool {
    public struct Options: ToolOptions {
        /// For HS256/384/512 tokens: the shared secret, to check the signature. Never saved in the result.
        public var secret: String = ""
        /// The secret is written in base64 (some services hand it out that way).
        public var secretIsBase64: Bool = false
        /// "txt" for a readable report, "json" for the decoded header and payload.
        public var saveAs: String = "txt"
        /// Show times in UTC instead of this Mac's time zone.
        public var utcTimes: Bool = false

        public init() {}

        public static var presets: [ToolPreset<JWTDecoderTool.Options>] {
            var json = Options(); json.saveAs = "json"
            var utc = Options(); utc.utcTimes = true
            return [
                ToolPreset("Readable report", detail: "Claims, dates and expiry", Options()),
                ToolPreset("JSON", detail: "Header and payload, decoded", json),
                ToolPreset("Times in UTC", detail: "For servers and logs", utc),
            ]
        }
    }

    /// Typed or pasted tokens are saved with this extension (see the app's token field).
    public static let typedExtension = "jwt"
    static let extensions: Set<String> = ["jwt", "txt", "text", "log", "json", "env", "md", "csv", "har", "http", "yaml", "yml", "xml", "html", "cookie"]

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "jwt-decoder",
        name: "JWT Decoder",
        summary: "See what's inside a login token (JWT): its claims, readable dates, whether it has expired, and check its signature.",
        categories: [.files],
        accepts: [.other],
        keywords: ["jwt", "jwt decoder", "json web token", "token", "bearer", "decode", "claims", "exp", "oauth", "id token",
                   "access token", "hs256", "developer"],
        pickerRank: 80
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let input = job.input
        let ext = input.pathExtension.lowercased()
        guard Self.extensions.contains(ext) || ext.isEmpty else {
            throw ToolSkip("“\(input.lastPathComponent)” isn't text. JWT Decoder reads pasted tokens and text files.")
        }
        let format = o.saveAs.lowercased()
        guard ["txt", "json"].contains(format) else {
            throw ToolFailure("“\(o.saveAs)” isn't a format JWT Decoder saves.", suggestion: "Use txt or json.")
        }
        guard let data = try? Data(contentsOf: input) else { throw ToolFailure.unreadable(input) }
        guard data.count <= 20_000_000, let text = CSV.decode(data)?.text else {
            throw ToolFailure("“\(input.lastPathComponent)” isn't a text file.", suggestion: "Paste the token in the app, or save it as plain text.")
        }

        var raw = JWTToken.tokens(in: text)
        if raw.isEmpty {
            // Not found by shape: decode the whole text, which explains what's wrong with it.
            // Only for a pasted token or a file that is one (a word or three, like "Bearer eyJ…"); other
            // text without tokens is skipped.
            let cleaned = JWTToken.clean(text)
            let words = text.split(whereSeparator: { $0.isWhitespace })
            let last = words.last.map(String.init) ?? ""
            let tokenLike = words.count <= 3 && last.count >= 10 && (last.hasPrefix("eyJ") || last.filter { $0 == "." }.count >= 2)
            guard ext == Self.typedExtension || (tokenLike && cleaned.count < 20_000) else {
                throw ToolSkip("No JSON Web Tokens in “\(input.lastPathComponent)”. A token is three parts separated by dots, starting with eyJ.")
            }
            raw = [cleaned]
        }
        let tokens: [JWTToken]
        if raw.count == 1 {
            tokens = [try JWTToken.parse(raw[0])]
        } else {
            tokens = raw.compactMap { try? JWTToken.parse($0) }
            guard !tokens.isEmpty else { throw ToolFailure("The tokens in “\(input.lastPathComponent)” couldn't be decoded.") }
        }

        let now = Date()
        let zone = o.utcTimes ? TimeZone(identifier: "UTC")! : TimeZone.current
        var sections: [String] = []
        var jsonParts: [String] = []
        var notes: [String] = []
        for (i, token) in tokens.enumerated() {
            let check = try Self.verification(of: token, secret: o.secret, base64: o.secretIsBase64)
            var report = token.report(now: now, timeZone: zone, verification: check?.text)
            if tokens.count > 1 { report = "Token \(i + 1) of \(tokens.count)\n\n" + report }
            sections.append(report)
            jsonParts.append(token.json(now: now))
            if tokens.count == 1 {
                notes.append(token.summary(now: now))
                if let check { notes.append(check.text) }
            }
        }
        if tokens.count > 1 {
            let expired = tokens.filter { if case .expired = $0.status(now: now) { return true } else { return false } }.count
            notes.append("\(tokens.count) tokens decoded" + (expired > 0 ? ", \(expired) expired." : "."))
        }

        let body: String
        if format == "json" {
            body = tokens.count == 1 ? jsonParts[0] : "[\n" + jsonParts.map { $0.trimmingCharacters(in: .newlines) }.joined(separator: ",\n") + "\n]\n"
        } else {
            body = sections.joined(separator: "\n" + String(repeating: "─", count: 40) + "\n\n")
        }
        let out = job.output(for: input, suffix: "-decoded", ext: format)
        do { try Data(body.utf8).write(to: out) } catch { throw ToolFailure("Couldn't save the decoded token.", suggestion: "Check your disk has free space.") }
        let detail = tokens.count == 1 ? (tokens[0].algorithm.isEmpty ? "JWT" : "JWT · \(tokens[0].algorithm)") : "\(tokens.count) JWTs"
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: sections.joined(separator: "\n"), detail: detail)
    }

    /// The signature check's sentence, or nil when no secret was given.
    static func verification(of token: JWTToken, secret: String, base64: Bool) throws -> (valid: Bool?, text: String)? {
        guard !secret.isEmpty, !token.isEncrypted else { return nil }
        guard let bits = token.hmacBits else {
            if token.isUnsigned { return (false, "There's no signature to check: the token isn't signed.") }
            return (nil, "\(token.algorithm.isEmpty ? "This" : token.algorithm) signatures are checked with the issuer's public key, not a secret, so this one wasn't checked.")
        }
        let keyData: Data
        if base64 {
            let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let d = JWTToken.base64URLDecode(trimmed.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")) else {
                throw ToolFailure("The secret isn't valid base64.", suggestion: "Turn off “Secret is base64” if it's plain text.")
            }
            keyData = d
        } else {
            keyData = Data(secret.utf8)
        }
        let key = SymmetricKey(data: keyData)
        let input = token.signingInput
        let ok: Bool
        switch bits {
        case 384: ok = HMAC<SHA384>.isValidAuthenticationCode(token.signature, authenticating: input, using: key)
        case 512: ok = HMAC<SHA512>.isValidAuthenticationCode(token.signature, authenticating: input, using: key)
        default: ok = HMAC<SHA256>.isValidAuthenticationCode(token.signature, authenticating: input, using: key)
        }
        return ok ? (true, "Signature verified: this secret signed the token, and it hasn't been changed.")
            : (false, "Invalid signature: this secret didn't sign the token, or the token was changed.")
    }
}
