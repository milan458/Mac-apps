import Foundation

/// Download Video's plain logic, kept here so it is tested on Linux too: reading yt-dlp's JSON,
/// choosing formats Apple's frameworks open without ffmpeg, the command lines, progress lines,
/// plain-language failures, and the downloader's checksum and freshness. Running yt-dlp, getting
/// it and joining picture and sound live in FitTools (DownloadVideoTool, Components).
public enum VideoDownload {
    // MARK: Quality

    public enum Quality: String, Sendable, CaseIterable {
        case best, p1080 = "1080p", p720 = "720p", audio

        /// The largest short side allowed (1080 for 1080p, also for vertical video). Nil = no limit.
        public var maxShortSide: Int? {
            switch self {
            case .p1080: return 1080
            case .p720: return 720
            case .best, .audio: return nil
            }
        }
    }

    /// Which codecs besides H.264 this Mac can play. HEVC and AV1 are only picked for Best quality.
    public struct Decoders: Sendable, Equatable {
        public var hevc: Bool
        public var av1: Bool
        public init(hevc: Bool, av1: Bool) {
            self.hevc = hevc
            self.av1 = av1
        }
    }

    // MARK: Formats

    public enum Codec: Equatable, Sendable {
        case h264, hevc, av1, aac, other, unknown, none
    }

    /// One entry of yt-dlp's "formats" list, with what the choice needs.
    public struct Format: Equatable, Sendable {
        public let id: String
        public let ext: String
        public let protocolName: String
        public let video: Codec
        public let audio: Codec
        public let width: Int?
        public let height: Int?
        public let fps: Double
        /// Total bitrate in kbit/s (0 when unknown).
        public let bitrate: Double
        public let audioBitrate: Double
        public let bytes: Int64?
        /// yt-dlp's language preference (the original audio track is highest).
        public let languagePreference: Int
        public let note: String

        public init(id: String, ext: String, protocolName: String = "https", video: Codec, audio: Codec,
                    width: Int? = nil, height: Int? = nil, fps: Double = 0, bitrate: Double = 0, audioBitrate: Double = 0,
                    bytes: Int64? = nil, languagePreference: Int = 0, note: String = "") {
            self.id = id
            self.ext = ext
            self.protocolName = protocolName
            self.video = video
            self.audio = audio
            self.width = width
            self.height = height
            self.fps = fps
            self.bitrate = bitrate
            self.audioBitrate = audioBitrate
            self.bytes = bytes
            self.languagePreference = languagePreference
            self.note = note
        }

        init?(json f: JSONValue) {
            guard let id = f["format_id"]?.stringValue ?? f["url"].map({ _ in "0" }) else { return nil }
            self.id = id
            ext = (f["ext"]?.stringValue ?? "").lowercased()
            protocolName = (f["protocol"]?.stringValue ?? "https").lowercased()
            let vcodec = f["vcodec"]?.stringValue
            let acodec = f["acodec"]?.stringValue
            // Some sites don't say: an .m4a with no codecs is sound only.
            video = vcodec == nil && VideoDownload.audioExtensions.contains(ext) ? .none : VideoDownload.videoCodec(vcodec)
            audio = VideoDownload.audioCodec(acodec)
            width = f["width"]?.intValue
            height = f["height"]?.intValue
            fps = f["fps"]?.doubleValue ?? 0
            bitrate = f["tbr"]?.doubleValue ?? f["vbr"]?.doubleValue ?? f["abr"]?.doubleValue ?? 0
            audioBitrate = f["abr"]?.doubleValue ?? f["tbr"]?.doubleValue ?? 0
            bytes = (f["filesize"]?.doubleValue ?? f["filesize_approx"]?.doubleValue).map { Int64($0) }
            languagePreference = f["language_preference"]?.intValue ?? 0
            note = f["format_note"]?.stringValue ?? ""
        }

        public var hasVideo: Bool { video != .none }
        public var hasAudio: Bool { audio != .none }

        /// The shorter side, so "1080p" means the same for upright and sideways video.
        public var shortSide: Int? {
            if let width, let height, width > 0, height > 0 { return min(width, height) }
            return height ?? width
        }

        /// How well yt-dlp can fetch it without ffmpeg: plain HTTP best, DASH next, HLS last; 0 = not at all.
        public var protocolRank: Int {
            switch protocolName {
            case "https", "http": return 3
            case "http_dash_segments", "http_dash_segments_generator": return 2
            case "m3u8_native", "m3u8": return 1
            default: return 0
            }
        }

        /// "1080p H.264", "AAC 128 kbit/s".
        public var label: String {
            if hasVideo {
                let size = shortSide.map { "\($0)p" } ?? "Video"
                let codec: String
                switch video {
                case .h264: codec = " H.264"
                case .hevc: codec = " HEVC"
                case .av1: codec = " AV1"
                default: codec = ""
                }
                return size + codec
            }
            return audioBitrate > 0 ? "AAC \(Int(audioBitrate.rounded())) kbit/s" : "AAC"
        }
    }

    static let audioExtensions: Set<String> = ["m4a", "mp3", "aac", "opus", "ogg", "oga", "wav", "flac", "weba"]

    public static func videoCodec(_ text: String?) -> Codec {
        guard let s = text?.lowercased().trimmingCharacters(in: .whitespaces), !s.isEmpty else { return .unknown }
        if s == "none" { return .none }
        if s.hasPrefix("avc") || s.hasPrefix("h264") { return .h264 }
        // hev1-tagged HEVC won't play in QuickTime, so only hvc1 (or an untagged name) counts.
        if s.hasPrefix("hvc1") || s == "h265" || s == "hevc" { return .hevc }
        if s.hasPrefix("av01") || s == "av1" { return .av1 }
        return .other
    }

    public static func audioCodec(_ text: String?) -> Codec {
        guard let s = text?.lowercased().trimmingCharacters(in: .whitespaces), !s.isEmpty else { return .unknown }
        if s == "none" { return .none }
        if s.hasPrefix("mp4a") || s == "aac" { return .aac }
        return .other
    }

    // MARK: Video info

    /// What `yt-dlp --dump-single-json` says about a link.
    public struct Info: Sendable {
        public let id: String
        public let title: String
        public let site: String
        public let duration: Double?
        public let liveStatus: String?
        public let formats: [Format]
        /// The videos of a playlist or a post with several videos; empty for a single video.
        public let entries: [Info]
        public let isPlaylist: Bool
        /// The JSON itself, for `--load-info-json` (so the page isn't fetched twice).
        public let json: JSONValue

        public init(json: JSONValue) throws {
            guard case .object = json else {
                throw ToolFailure("The downloader didn't describe this video.", suggestion: "Try again; if it keeps happening, the site may have changed.")
            }
            self.json = json
            id = json["id"]?.stringValue ?? ""
            title = json["title"]?.stringValue ?? json["fulltitle"]?.stringValue ?? ""
            site = VideoDownload.siteName(json)
            duration = json["duration"]?.doubleValue
            if let status = json["live_status"]?.stringValue {
                liveStatus = status
            } else if json["is_live"]?.boolValue == true {
                liveStatus = "is_live"
            } else {
                liveStatus = nil
            }
            let type = json["_type"]?.stringValue ?? "video"
            isPlaylist = type == "playlist" || type == "multi_video"
            if isPlaylist {
                entries = (json["entries"]?.arrayValue ?? []).compactMap { entry in
                    guard case .object = entry else { return nil }
                    return try? Info(json: entry)
                }
                formats = []
            } else {
                entries = []
                var list = (json["formats"]?.arrayValue ?? []).compactMap(Format.init(json:))
                if list.isEmpty, json["url"] != nil, let only = Format(json: json) { list = [only] }
                formats = list
            }
        }

        public init(data: Data) throws {
            let json: JSONValue
            do {
                json = try JSONValue(data: data)
            } catch {
                throw ToolFailure("The downloader's answer couldn't be read.", suggestion: "Try again; if it keeps happening, the site may have changed.")
            }
            try self.init(json: json)
        }

        /// A live stream that's on now or hasn't started.
        public var isLive: Bool { liveStatus == "is_live" || liveStatus == "is_upcoming" }

        /// The single videos to save: this one, or a playlist's entries.
        public var videos: [Info] { isPlaylist ? entries.flatMap(\.videos) : [self] }
    }

    /// "youtube.com" from the page address, else the extractor's name.
    static func siteName(_ json: JSONValue) -> String {
        if let page = json["webpage_url"]?.stringValue, let host = URL(string: page)?.host?.lowercased() {
            var h = host
            for prefix in ["www.", "m.", "mobile."] where h.hasPrefix(prefix) { h = String(h.dropFirst(prefix.count)) }
            return h
        }
        return json["extractor_key"]?.stringValue ?? json["extractor"]?.stringValue ?? "the site"
    }

    // MARK: Choosing formats

    public enum Choice: Equatable, Sendable {
        /// Picture and sound as two files, joined on the Mac into one MP4.
        case separate(video: Format, audio: Format)
        /// One MP4 with picture and sound, saved as it comes.
        case single(Format)
        /// Picture only: the site has no sound FileCaddy can use (or none at all).
        case silent(Format)
        /// Audio only: the M4A as it comes.
        case audio(Format)
        /// Audio only, from a file that also has picture (the site has no separate sound).
        case audioFromVideo(Format)

        public var formats: [Format] {
            switch self {
            case .separate(let v, let a): return [v, a]
            case .single(let f), .silent(let f), .audio(let f), .audioFromVideo(let f): return [f]
            }
        }
    }

    /// Picks what to download for `quality`: MP4 picture (H.264; HEVC or AV1 only for Best and only
    /// when this Mac plays them) and M4A sound as separate streams, or one MP4 with both when that
    /// is as good. Never anything that would need converting.
    public static func choose(_ formats: [Format], quality: Quality, decoders: Decoders) throws -> Choice {
        let usable = formats.filter { $0.protocolRank > 0 }
        let sounds = usable.filter { !$0.hasVideo && $0.hasAudio && ["m4a", "mp4"].contains($0.ext) && [.aac, .unknown].contains($0.audio) }
            .sorted(by: betterSound)
        let cap = quality.maxShortSide

        func pictureAllowed(_ f: Format) -> Bool {
            switch f.video {
            case .h264, .unknown: return true
            case .hevc: return quality == .best && decoders.hevc
            case .av1: return quality == .best && decoders.av1
            default: return false
            }
        }
        func withinCap(_ f: Format) -> Bool {
            guard let cap, let side = f.shortSide else { return true }
            return side <= cap
        }
        let both = usable.filter { $0.hasVideo && $0.hasAudio && ["mp4", "m4v", "mov"].contains($0.ext)
            && pictureAllowed($0) && [.aac, .unknown].contains($0.audio) }

        if quality == .audio {
            if let sound = sounds.first { return .audio(sound) }
            // No separate sound: take the smallest file with picture and sound, and keep its sound.
            if let smallest = both.sorted(by: { ($0.shortSide ?? Int.max, $0.bitrate) < ($1.shortSide ?? Int.max, $1.bitrate) }).first {
                return .audioFromVideo(smallest)
            }
            throw ToolFailure("This video's sound comes only in a format macOS can't save without converting.",
                              suggestion: "Choose a video quality instead; FileCaddy saves the sound inside the MP4 when it can.")
        }

        let pictures = usable.filter { $0.hasVideo && !$0.hasAudio && ["mp4", "m4v"].contains($0.ext) && pictureAllowed($0) && withinCap($0) }
            .sorted(by: betterPicture)
        let combined = both.filter(withinCap).sorted(by: betterPicture)

        if let picture = pictures.first, let sound = sounds.first {
            if let one = combined.first, (one.shortSide ?? 0) >= (picture.shortSide ?? 0) { return .single(one) }
            return .separate(video: picture, audio: sound)
        }
        if let one = combined.first { return .single(one) }
        // Picture with no sound FileCaddy can use (often there's none at all, as in GIF-like posts).
        if let picture = pictures.first { return .silent(picture) }
        if cap != nil, (try? choose(formats, quality: .best, decoders: Decoders(hevc: false, av1: false))) != nil {
            throw ToolFailure("This video isn't available at \(quality.rawValue) or smaller in a format macOS plays.",
                              suggestion: "Choose Best quality instead.")
        }
        throw ToolFailure("This video only comes in formats macOS can't save without converting (such as WebM).",
                          suggestion: "Choose Audio only to save just the sound, or try another site.")
    }

    /// Higher resolution, then frame rate, then H.264 over HEVC over AV1, then plainer protocol, then bitrate.
    static func betterPicture(_ a: Format, _ b: Format) -> Bool {
        func codecRank(_ f: Format) -> Int {
            switch f.video {
            case .h264: return 4
            case .unknown: return 3
            case .hevc: return 2
            case .av1: return 1
            default: return 0
            }
        }
        let ka = (a.shortSide ?? 0, Int(a.fps.rounded()), codecRank(a), a.protocolRank)
        let kb = (b.shortSide ?? 0, Int(b.fps.rounded()), codecRank(b), b.protocolRank)
        if ka != kb { return ka > kb }
        return a.bitrate > b.bitrate
    }

    /// The original language first, never the volume-squashed ("-drc") copy, then bitrate.
    static func betterSound(_ a: Format, _ b: Format) -> Bool {
        let ka = (a.id.hasSuffix("-drc") ? 0 : 1, a.languagePreference, a.protocolRank)
        let kb = (b.id.hasSuffix("-drc") ? 0 : 1, b.languagePreference, b.protocolRank)
        if ka != kb { return ka > kb }
        return a.audioBitrate > b.audioBitrate
    }

    // MARK: Command lines

    /// Progress lines yt-dlp prints while downloading, read by `progress(fromLine:)`.
    public static let progressTemplate =
        "download:FCPROGRESS %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s %(progress.fragment_index)s %(progress.fragment_count)s"
    /// Playlists stop here, so a channel link can't start thousands of downloads.
    public static let playlistLimit = 50

    static func common(cacheDirectory: String?) -> [String] {
        // Ignore any yt-dlp settings files on this Mac, so they can't ask for ffmpeg or other names.
        var args = ["--ignore-config", "--color", "never"]
        if let cacheDirectory { args += ["--cache-dir", cacheDirectory] }
        return args
    }

    /// Asks for the video's details as JSON, without downloading. `jsRuntime` ("deno:/path" or
    /// "node:/path", see `JSRuntime`) is the JavaScript runtime yt-dlp uses for YouTube.
    public static func infoArguments(url: String, playlist: Bool, cacheDirectory: String? = nil, jsRuntime: String? = nil) -> [String] {
        common(cacheDirectory: cacheDirectory) + ["--dump-single-json"]
            + (jsRuntime.map { ["--js-runtimes", $0] } ?? [])
            + (playlist ? ["--yes-playlist", "--playlist-items", "1:\(playlistLimit)"] : ["--no-playlist", "--playlist-items", "1"])
            + ["--", url]
    }

    // MARK: JavaScript runtime

    /// A JavaScript runtime for yt-dlp: YouTube needs one (Deno or Node.js) for most formats.
    public struct JSRuntime: Equatable, Sendable {
        /// "deno" or "node".
        public let name: String
        public let path: String
        public init(name: String, path: String) {
            self.name = name
            self.path = path
        }
        /// The `--js-runtimes` value.
        public var argument: String { "\(name):\(path)" }
    }

    /// Where Deno and Node.js are usually installed, after the folders in PATH.
    public static func runtimeSearchPaths(path: String?, home: String) -> [String] {
        var dirs = (path ?? "").split(separator: ":").map(String.init).filter { !$0.isEmpty }
        for extra in ["/opt/homebrew/bin", "/usr/local/bin", home + "/.deno/bin", home + "/.volta/bin", "/opt/local/bin"]
        where !dirs.contains(extra) {
            dirs.append(extra)
        }
        return dirs
    }

    /// A Deno or Node.js already on this Mac (Deno first, as yt-dlp recommends), else nil.
    public static func findJSRuntime(in dirs: [String], isExecutable: (String) -> Bool) -> JSRuntime? {
        for name in ["deno", "node"] {
            for dir in dirs {
                let path = (dir as NSString).appendingPathComponent(name)
                if isExecutable(path) { return JSRuntime(name: name, path: path) }
            }
        }
        return nil
    }

    /// YouTube links, where yt-dlp needs a JavaScript runtime.
    public static func isYouTube(_ url: URL) -> Bool {
        guard var host = url.host?.lowercased() else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        return ["youtube.com", "youtu.be", "youtube-nocookie.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// yt-dlp said it has no JavaScript runtime (or needs one) to get this video.
    public static func needsJSRuntime(_ output: String) -> Bool {
        let text = output.lowercased()
        return ["javascript runtime", "js runtime", "--js-runtimes", "wiki/ejs"].contains { text.contains($0) }
    }

    /// "2026.11.30" from yt-dlp, "2.9.8" from "deno 2.9.8 (stable, release, aarch64-apple-darwin)".
    public static func versionNumber(fromOutput output: String, program: String) -> String? {
        guard var line = output.components(separatedBy: .newlines)
            .map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) else { return nil }
        if line.lowercased().hasPrefix(program.lowercased() + " ") { line = String(line.dropFirst(program.count + 1)) }
        return line.split(separator: " ").first.map(String.init)
    }

    /// Downloads one format, exactly as the site sends it: no merging or conversion (no ffmpeg).
    public static func downloadArguments(infoFile: String, formatID: String, output: String, cacheDirectory: String? = nil) -> [String] {
        common(cacheDirectory: cacheDirectory) + [
            "--load-info-json", infoFile, "--format", formatID, "--output", output,
            "--no-playlist", "--no-mtime", "--fixup", "never", "--concurrent-fragments", "4",
            "--newline", "--progress-template", progressTemplate,
        ]
    }

    // MARK: Progress

    /// The fraction done from one line of yt-dlp's output: our template, or its usual
    /// "[download]  42.3% of …" line. Nil for other lines.
    public static func progress(fromLine line: String) -> Double? {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: "FCPROGRESS ") {
            let fields = text[range.upperBound...].split(separator: " ").map { Double($0) }
            func field(_ i: Int) -> Double? { i < fields.count ? fields[i] : nil }
            guard let done = field(0) else { return nil }
            if let total = field(1), total > 0 { return clamp(done / total) }
            if let estimate = field(2), estimate > 0 { return clamp(done / estimate) }
            if let index = field(3), let count = field(4), count > 0 { return clamp(index / count) }
            return nil
        }
        guard text.hasPrefix("[download]"), let percent = text.range(of: "%") else { return nil }
        let number = text[text.index(text.startIndex, offsetBy: 10)..<percent.lowerBound].trimmingCharacters(in: .whitespaces)
        return Double(number).map { clamp($0 / 100) }
    }

    static func clamp(_ x: Double) -> Double { x.isFinite ? min(max(x, 0), 1) : 0 }

    // MARK: Failures

    /// yt-dlp's error lines ("ERROR: …"), without the prefix.
    public static func errorLines(_ output: String) -> [String] {
        output.components(separatedBy: .newlines).compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("ERROR:") else { return nil }
            return t.dropFirst(6).trimmingCharacters(in: .whitespaces)
        }
    }

    /// Turns yt-dlp's error output into a plain-language failure with a next step.
    public static func failure(fromOutput output: String) -> ToolFailure {
        let errors = errorLines(output)
        let text = (errors.isEmpty ? output : errors.joined(separator: "\n")).lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        if has("live event will begin", "premieres in", "is live", "live stream", "currently live", "this live event") {
            return ToolFailure("This is a live stream that's still going.", suggestion: "Try again after it has ended.")
        }
        if has("not a bot") {
            return ToolFailure("This video needs signing in, and FileCaddy doesn't use your accounts.",
                               suggestion: "YouTube sometimes asks this after many downloads; try again later.")
        }
        if has("available in your country", "geo restrict", "geo-restrict", "not available from your location",
               "not available in your region", "blocked it in your country", "georestricted") {
            return ToolFailure("This video isn't available in your country.", suggestion: "Only videos you can watch here can be saved.")
        }
        if has("private video", "video is private", "has been removed", "video unavailable", "no longer available",
               "does not exist", "account associated with this video has been terminated", "been deleted", "http error 404",
               "content isn't available", "post isn't available", "this tweet is unavailable") {
            return ToolFailure("This video is private, has been removed, or the link is wrong.",
                               suggestion: "Check the link plays in your browser without signing in.")
        }
        if has("sign in to confirm your age", "age-restricted", "age restricted", "inappropriate for some users",
               "login required", "log in", "sign in", "requires authentication", "use --cookies", "cookies-from-browser",
               "members-only", "members only", "join this channel", "registered users", "private account", "account is private") {
            return ToolFailure("This video needs signing in, and FileCaddy doesn't use your accounts.",
                               suggestion: "It may be age-restricted, members-only or from a private account. Only public videos can be saved.")
        }
        if has("unsupported url") {
            return ToolFailure("FileCaddy can't download from this site.",
                               suggestion: "Use a link to a video page on YouTube, X, TikTok, Instagram, Vimeo or a similar site.")
        }
        if has("nodename nor servname", "name or service not known", "temporary failure in name resolution", "getaddrinfo",
               "network is unreachable", "no route to host", "connection refused", "timed out", "internet connection appears to be offline",
               "errno 8", "errno 50", "errno 51", "errno 60", "errno 61", "unable to connect", "connection reset") {
            return ToolFailure("Couldn't reach the site.", suggestion: "Check your internet connection and try again.")
        }
        if has("http error 403", "403: forbidden", "http error 429", "too many requests") {
            return ToolFailure("The site refused the download.",
                               suggestion: "Try again in a few minutes. Sites change often; FileCaddy keeps its downloader up to date.")
        }
        if has("requested format is not available", "no video formats found", "no formats found") {
            return ToolFailure("This link has no video FileCaddy can save.", suggestion: "Check it's a link to a video, not to a page or a photo.")
        }
        let last = errors.last.map(cleanError) ?? output.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.last(where: { !$0.isEmpty }).map(cleanError)
        return ToolFailure("Couldn't download this video.", suggestion: last.map { "The downloader said: \($0)" })
    }

    /// "[youtube] abc123: Something" → "Something", shortened.
    static func cleanError(_ line: String) -> String {
        var s = line
        if s.hasPrefix("["), let close = s.firstIndex(of: "]") {
            s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            if let colon = s.range(of: ": "), !s[..<colon.lowerBound].contains(" ") { s = String(s[colon.upperBound...]) }
        }
        if let report = s.range(of: "please report this issue", options: .caseInsensitive) { s = String(s[..<report.lowerBound]) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " ;,."))
        return s.count > 200 ? String(s.prefix(200)) + "…" : s
    }

    /// Failures a newer yt-dlp may fix: sites change, and its extractors follow within days.
    public static func newerDownloaderMayHelp(_ output: String) -> Bool {
        let text = errorLines(output).joined(separator: "\n").lowercased()
        guard !text.isEmpty else { return false }
        return ["unsupported url", "http error 403", "unable to extract", "please report this issue", "nsig", "signature",
                "unable to download api", "unable to download json", "failed to parse", "extractor", "player response",
                "no video formats found"].contains { text.contains($0) }
    }

    // MARK: The downloader

    /// The SHA-256 a sums file (SHA2-256SUMS) gives for `fileName`, lowercase.
    public static func expectedSHA256(in sums: String, for fileName: String) -> String? {
        Checksums.expected(in: sums).first { $0.fileName == fileName && $0.algorithm == .sha256 }?.hash
    }

    /// What's installed in the component folder, saved as JSON next to it.
    public struct ComponentState: Codable, Equatable, Sendable {
        public var version: String
        public var sha256: String
        /// The program's file name inside the component folder.
        public var file: String
        public var installedAt: Date
        /// When FileCaddy last checked for a newer one.
        public var checkedAt: Date

        public init(version: String, sha256: String, file: String, installedAt: Date, checkedAt: Date) {
            self.version = version
            self.sha256 = sha256
            self.file = file
            self.installedAt = installedAt
            self.checkedAt = checkedAt
        }

        /// Sites change weekly, so check for a newer copy once it's a week old (or the clock jumped back).
        public func needsCheck(now: Date, maxAge: TimeInterval = 7 * 86_400) -> Bool {
            let age = now.timeIntervalSince(checkedAt)
            return age >= maxAge || age < -86_400
        }

        public static func decode(_ data: Data) -> ComponentState? {
            let d = JSONDecoder()
            d.dateDecodingStrategy = .iso8601
            return try? d.decode(ComponentState.self, from: data)
        }

        public func encoded() throws -> Data {
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try e.encode(self)
        }
    }

    // MARK: File names

    /// A video title as a file name: no characters Finder can't show or that break paths, no
    /// leading dots, not too long. `section` ("1:05", "2:30") is added for part of a video.
    public static func fileName(title: String, fallback: String, ext: String, section: (String, String)? = nil) -> String {
        var s = ""
        for scalar in title.unicodeScalars {
            switch scalar {
            case "/", "\\", "|": s += "-"
            case ":": s += " -"
            case "\"": s += "'"
            case "*", "?", "<", ">": continue
            default:
                if CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) {
                    s += " "
                } else {
                    s.unicodeScalars.append(scalar)
                }
            }
        }
        s = s.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        while s.hasPrefix(".") || s.hasPrefix(" ") || s.hasPrefix("-") { s.removeFirst() }
        while s.hasSuffix(".") || s.hasSuffix(" ") { s.removeLast() }
        if s.isEmpty {
            s = fallback.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s == "-" { s = "Video" }
        }
        // APFS allows 255 bytes; leave room for " (1.05–2.30)", " 2" and the extension.
        while s.utf8.count > 180 || s.count > 120 { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespaces)
        if let (from, to) = section {
            let dot = { (t: String) in t.replacingOccurrences(of: ":", with: ".") }
            s += " (\(dot(from))–\(dot(to)))"
        }
        return ext.isEmpty ? s : "\(s).\(ext)"
    }
}
