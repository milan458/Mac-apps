import Foundation

/// A destination with an upload limit ("Discord 20 MB"). Presets are named by destination, not codec.
public struct SizeTarget: Sendable, Hashable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let bytes: Int64
    public let detail: String

    public init(id: String, name: String, bytes: Int64, detail: String = "") {
        self.id = id
        self.name = name
        self.bytes = bytes
        self.detail = detail
    }

    /// Short label for menus: "Discord · 20 MB".
    public var label: String { "\(name) · \(ByteSize.format(bytes))" }

    /// Bytes to actually aim for: a little under the limit so container overhead and
    /// MB-vs-MiB differences never push a file over.
    public var budget: Int64 { SizeTargets.budget(for: bytes) }
}

public enum SizeTargets {
    public static let discord = SizeTarget(id: "discord", name: "Discord", bytes: 20 * ByteSize.mb, detail: "Free accounts")
    public static let discordNitroBasic = SizeTarget(id: "discord-nitro-basic", name: "Discord Nitro Basic", bytes: 50 * ByteSize.mb)
    public static let email = SizeTarget(id: "email", name: "Email", bytes: 25 * ByteSize.mb, detail: "Gmail and Outlook attachments")
    public static let whatsapp = SizeTarget(id: "whatsapp", name: "WhatsApp", bytes: 16 * ByteSize.mb, detail: "Videos sent as media")
    public static let imessage = SizeTarget(id: "imessage", name: "iMessage", bytes: 100 * ByteSize.mb)
    public static let claude = SizeTarget(id: "claude", name: "Claude upload", bytes: 30 * ByteSize.mb)
    public static let mb25 = SizeTarget(id: "25mb", name: "25 MB", bytes: 25 * ByteSize.mb)
    public static let mb10 = SizeTarget(id: "10mb", name: "10 MB", bytes: 10 * ByteSize.mb)
    public static let mb5 = SizeTarget(id: "5mb", name: "5 MB", bytes: 5 * ByteSize.mb)
    public static let mb2 = SizeTarget(id: "2mb", name: "2 MB", bytes: 2 * ByteSize.mb)
    public static let mb1 = SizeTarget(id: "1mb", name: "1 MB", bytes: 1 * ByteSize.mb)
    public static let kb500 = SizeTarget(id: "500kb", name: "500 KB", bytes: 500 * ByteSize.kb)
    public static let discordEmoji = SizeTarget(id: "discord-emoji", name: "Discord emoji", bytes: 256 * ByteSize.kb)
    public static let slackEmoji = SizeTarget(id: "slack-emoji", name: "Slack emoji", bytes: 128 * ByteSize.kb)

    public static let video: [SizeTarget] = [discord, mb25, discordNitroBasic, email, whatsapp, imessage]
    public static let pdf: [SizeTarget] = [mb25, mb10, mb5, mb2, claude, email]
    public static let image: [SizeTarget] = [mb5, mb2, mb1, kb500]
    public static let gif: [SizeTarget] = [discord, mb5, mb2]
    /// Compress GIF: chat apps' emoji limits as well as upload limits.
    public static let gifCompress: [SizeTarget] = [mb5, mb2, discordEmoji, slackEmoji]

    public static var all: [SizeTarget] {
        var seen = Set<String>()
        return (video + pdf + image + gif + gifCompress).filter { seen.insert($0.id).inserted }
    }

    public static func named(_ id: String) -> SizeTarget? {
        all.first { $0.id == id.lowercased() }
    }

    /// Accepts a preset id ("discord") or a size ("8MB", "8" = 8 MB).
    public static func resolve(_ text: String) -> SizeTarget? {
        if let t = named(text) { return t }
        guard let bytes = ByteSize.parse(text, defaultUnit: ByteSize.mb) else { return nil }
        return SizeTarget(id: "custom", name: ByteSize.format(bytes), bytes: bytes)
    }

    /// 2% headroom (at least 16 KB) below the stated limit.
    public static func budget(for limit: Int64) -> Int64 {
        max(1, limit - max(limit / 50, 16_384))
    }
}
