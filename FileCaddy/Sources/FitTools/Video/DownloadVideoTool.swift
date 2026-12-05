import AVFoundation
import Foundation
import FitCore
import VideoToolbox

/// Download Video: saves the video behind a link from YouTube, X, TikTok, Instagram, Vimeo and
/// many other sites, using yt-dlp (fetched on first use, see `ManagedComponent`; YouTube also gets
/// FileCaddy's own Deno when the Mac has no JavaScript runtime). The link is the only thing that
/// goes online, apart from those one-time downloads. FileCaddy has no ffmpeg, so it asks only for streams macOS opens
/// (MP4 picture, M4A sound) and joins them itself without re-encoding; a section of the video is
/// cut on the Mac afterwards, like Trim does. Results go to Downloads, named after the video.
public struct DownloadVideoTool: FileTool {
    public struct Options: ToolOptions {
        /// "best", "1080p", "720p" or "audio" (M4A).
        public var quality: String = "best"
        /// Keep only part of the video: from here ("1:05", "65")…
        public var start: String = ""
        /// …to here. Both empty = the whole video.
        public var end: String = ""
        /// Save every video of a playlist link (up to 50) instead of just the one.
        public var playlist: Bool = false

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var p1080 = Options(); p1080.quality = "1080p"
            var p720 = Options(); p720.quality = "720p"
            var audio = Options(); audio.quality = "audio"
            return [
                ToolPreset("Best quality", detail: "As sharp as the site has", Options()),
                ToolPreset("1080p", detail: "Full HD at most", p1080),
                ToolPreset("720p", detail: "Smaller files", p720),
                ToolPreset("Audio only (M4A)", detail: "Just the sound", audio),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "download-video",
        name: "Download Video",
        summary: "Save videos from YouTube, X, TikTok and more.",
        categories: [.video],
        accepts: [.other],
        keywords: ["youtube", "download", "save video", "tiktok", "instagram", "twitter", "x", "vimeo", "reel",
                   "video from link", "url to video", "youtube to mp3", "youtube to m4a", "yt-dlp"],
        pickerRank: 20,
        maxParallel: 2,
        acceptsLinks: true,
        savesToDownloads: true
    )

    let downloader: ManagedComponent
    /// Deno, fetched for YouTube when the Mac has no Deno or Node.js of its own.
    let runtime: ManagedComponent
    /// Folders searched for a Deno or Node.js already installed; nil = PATH and the usual places.
    let runtimeDirs: [String]?
    /// Nil asks VideoToolbox what this Mac decodes in hardware.
    let decoders: VideoDownload.Decoders?

    public init() {
        self.init(downloader: .ytdlp, runtime: .deno, runtimeDirs: nil, decoders: nil)
    }

    init(downloader: ManagedComponent, runtime: ManagedComponent, runtimeDirs: [String]?, decoders: VideoDownload.Decoders?) {
        self.downloader = downloader
        self.runtime = runtime
        self.runtimeDirs = runtimeDirs
        self.decoders = decoders
    }

    /// HEVC and AV1 only when this Mac plays them smoothly (AV1 needs an M3 or later).
    static var macDecoders: VideoDownload.Decoders {
        VideoDownload.Decoders(hevc: VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC),
                               av1: VTIsHardwareDecodeSupported(CMVideoCodecType(0x6176_3031))) // 'av01'
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        guard WebLinks.isLinkFile(job.input) else {
            throw ToolSkip("Download Video takes links to videos, not “\(job.input.lastPathComponent)”.")
        }
        let address = try WebLinks.address(inFile: job.input)
        guard let quality = VideoDownload.Quality(rawValue: o.quality.lowercased()) else {
            throw ToolFailure("“\(o.quality)” isn't a quality Download Video knows.", suggestion: "Use best, 1080p, 720p or audio.")
        }
        let section = try Self.requestedSection(o)

        // The first time, getting the downloader takes the first tenth of the bar.
        let firstUse = await downloader.current() == nil
        var current = try await downloader.ready(progress: { job.progress(0.1 * $0) }, status: job.status)
        var base = firstUse ? 0.1 : 0

        // YouTube needs a JavaScript runtime: one already on this Mac, else FileCaddy's own Deno.
        var notes: [String] = []
        var js = VideoDownload.findJSRuntime(in: runtimeDirs ?? Self.defaultRuntimeDirs,
                                             isExecutable: { FileManager.default.isExecutableFile(atPath: $0) })
        var triedOwnRuntime = js != nil
        if js == nil && VideoDownload.isYouTube(address) {
            triedOwnRuntime = true
            (js, base) = try await ownRuntime(job, base: base, notes: &notes)
        }

        var download = Run(job: job, quality: quality, section: section, address: address, base: base,
                           decoders: decoders ?? Self.macDecoders, cache: downloader.cacheDirectory,
                           jsRuntime: js?.argument, notes: notes)
        var triedNewer = false
        while true {
            do {
                return try await download.attempt(current)
            } catch let failure as DownloaderFailure {
                // yt-dlp asked for a JavaScript runtime (a site other than YouTube may, too).
                if !triedOwnRuntime && VideoDownload.needsJSRuntime(failure.output) {
                    triedOwnRuntime = true
                    var ignored: [String] = []
                    let (found, _) = try await ownRuntime(job, base: download.base, notes: &ignored)
                    if let found {
                        download.jsRuntime = found.argument
                        job.status("Trying again with YouTube support…")
                        continue
                    }
                }
                // Sites change and yt-dlp follows within days: try once more with a newer copy.
                if !triedNewer && VideoDownload.newerDownloaderMayHelp(failure.output),
                   let newer = try? await downloader.newer(than: current) {
                    triedNewer = true
                    current = newer
                    job.status("Trying again with a newer downloader…")
                    continue
                }
                throw VideoDownload.failure(fromOutput: failure.output)
            }
        }
    }

    static var defaultRuntimeDirs: [String] {
        VideoDownload.runtimeSearchPaths(path: ProcessInfo.processInfo.environment["PATH"],
                                         home: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    /// FileCaddy's own Deno (fetched the first time, in the next tenth of the bar). If it can't be
    /// had, the download goes ahead without it and says some qualities may be missing.
    private func ownRuntime(_ job: ToolJob<Options>, base: Double, notes: inout [String]) async throws
        -> (VideoDownload.JSRuntime?, Double) {
        let first = await runtime.current() == nil
        do {
            let deno = try await runtime.ready(progress: { job.progress(base + 0.1 * $0) }, status: job.status)
            return (VideoDownload.JSRuntime(name: "deno", path: deno.executable.path), first ? base + 0.1 : base)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let reason = (error as? ToolFailure)?.message ?? error.localizedDescription
            notes.append("Some qualities may be missing: \(reason)")
            return (nil, base)
        }
    }

    /// The section typed in Start and End, checked before anything is downloaded.
    static func requestedSection(_ o: Options) throws -> (start: Double?, end: Double?)? {
        let start = try TrimMediaTool.seconds(o.start, label: "start")
        let end = try TrimMediaTool.seconds(o.end, label: "end")
        if start == nil && end == nil { return nil }
        if let start, let end, end <= start + 0.01 {
            throw ToolFailure("Nothing would be left: the end (\(TimeCode.format(end))) is before the start (\(TimeCode.format(start))).")
        }
        return (start, end)
    }

    /// The PATH yt-dlp sees: the app's own is bare when started from Finder, and yt-dlp looks
    /// there for Node.js or Deno, which YouTube needs.
    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let path = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let parts = path.split(separator: ":").map(String.init)
        let extra = ["/opt/homebrew/bin", "/usr/local/bin"].filter { !parts.contains($0) }
        env["PATH"] = (parts + extra).joined(separator: ":")
        return env
    }
}

/// yt-dlp said no; `output` is what it printed, mapped to a plain message at the end.
struct DownloaderFailure: Error {
    let output: String
}

/// One link's download, run once (and again with a newer yt-dlp when that may help).
private struct Run {
    let job: ToolJob<DownloadVideoTool.Options>
    let quality: VideoDownload.Quality
    let section: (start: Double?, end: Double?)?
    let address: URL
    let base: Double
    let decoders: VideoDownload.Decoders
    let cache: URL
    /// `--js-runtimes` for yt-dlp ("deno:/path"), when there is one.
    var jsRuntime: String?
    /// Said before anything else on the result.
    let notes: [String]

    func attempt(_ installed: ManagedComponent.Installed) async throws -> ToolProduct {
        let fm = FileManager.default
        let folder = job.workDirectory.appendingPathComponent("download-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cache, withIntermediateDirectories: true)

        job.status("Looking up the video…")
        let lookup = try await ExternalProcess.run(
            installed.executable,
            VideoDownload.infoArguments(url: address.absoluteString, playlist: job.options.playlist, cacheDirectory: cache.path,
                                        jsRuntime: jsRuntime),
            environment: DownloadVideoTool.environment(), directory: folder, collectOutput: true, timeout: 300)
        guard lookup.succeeded, !lookup.stdout.isEmpty else { throw DownloaderFailure(output: lookup.messages) }
        let info = try VideoDownload.Info(data: lookup.stdout)
        job.progress(base + 0.03)

        var notes = self.notes
        var videos = info.videos
        if info.isPlaylist && !job.options.playlist && videos.count == 1 {
            notes.append("This link is a playlist; saved its first video. Turn on Whole playlist to save more.")
        }
        if info.isPlaylist && job.options.playlist && videos.count >= VideoDownload.playlistLimit {
            notes.append("Saved the first \(VideoDownload.playlistLimit) videos of the playlist.")
        }
        let live = videos.filter(\.isLive)
        videos.removeAll(where: \.isLive)
        if videos.isEmpty {
            if !live.isEmpty { throw ToolFailure("This is a live stream that's still going.", suggestion: "Try again after it has ended.") }
            throw ToolFailure("This link has no video FileCaddy can save.", suggestion: "Check it's a link to a video, not to a page or a photo.")
        }
        if !live.isEmpty { notes.append("Skipped \(live.count) live \(live.count == 1 ? "stream" : "streams") that \(live.count == 1 ? "is" : "are") still going.") }

        let share = (1 - base - 0.03) / Double(videos.count)
        var files: [ProducedFile] = []
        var labels: [String] = []
        var problems: [String] = []
        for (i, video) in videos.enumerated() {
            try Task.checkCancellation()
            let start = base + 0.03 + share * Double(i)
            let progress: ProgressSink = { job.progress(start + share * min(max($0, 0), 1)) }
            if videos.count > 1 { job.status("Video \(i + 1) of \(videos.count)…") }
            do {
                let saved = try await save(video, index: i, in: folder, with: installed, progress: progress)
                files.append(saved.file)
                labels.append(saved.label)
                notes += saved.notes
            } catch let failure as DownloaderFailure where videos.count > 1 {
                problems.append("“\(video.title.isEmpty ? video.id : video.title)”: \(VideoDownload.failure(fromOutput: failure.output).message)")
            } catch let failure as ToolFailure where videos.count > 1 {
                problems.append("“\(video.title.isEmpty ? video.id : video.title)”: \(failure.message)")
            }
        }
        if files.isEmpty, let first = problems.first {
            throw ToolFailure("None of the playlist's videos could be saved.", suggestion: first)
        }
        if !problems.isEmpty {
            notes.append("Couldn't save \(problems.count) of \(videos.count): " + problems.prefix(3).joined(separator: "; "))
        }
        let sites = Set(videos.map(\.site))
        if sites.count == 1, let site = sites.first { notes.insert("Saved from \(site).", at: 0) }
        let label = Set(labels).count == 1 ? labels[0] : "Mixed formats"
        job.progress(1)
        return ToolProduct(files: files, notes: notes, detail: "\(label) · yt-dlp \(installed.state.version)")
    }

    private struct Saved {
        let file: ProducedFile
        let label: String
        let notes: [String]
    }

    /// Downloads, joins and (when asked) cuts one video.
    private func save(_ video: VideoDownload.Info, index: Int, in folder: URL, with installed: ManagedComponent.Installed,
                      progress: @escaping ProgressSink) async throws -> Saved {
        do {
            return try await save(video, index: index, in: folder, with: installed, decoders: decoders, progress: progress)
        } catch is JoinFailure {
            // This Mac couldn't copy HEVC or AV1 into an MP4: ask for H.264 instead.
            do {
                return try await save(video, index: index, in: folder, with: installed,
                                      decoders: VideoDownload.Decoders(hevc: false, av1: false), progress: progress)
            } catch let again as JoinFailure {
                throw again.failure
            }
        }
    }

    private func save(_ video: VideoDownload.Info, index: Int, in folder: URL, with installed: ManagedComponent.Installed,
                      decoders: VideoDownload.Decoders, progress: @escaping ProgressSink) async throws -> Saved {
        let fm = FileManager.default
        let choice = try VideoDownload.choose(video.formats, quality: quality, decoders: decoders)
        let infoFile = folder.appendingPathComponent("\(index)-info.json")
        try video.json.data().write(to: infoFile)
        defer { try? fm.removeItem(at: infoFile) }

        // Download each stream; the larger one gets more of the bar. The last 10% is joining and cutting.
        let formats = choice.formats
        let sizes = formats.map { Double($0.bytes ?? 0) }
        let known = sizes.allSatisfy { $0 > 0 }
        let weights: [Double] = formats.count == 1 ? [1] : known ? sizes.map { $0 / sizes.reduce(0, +) } : [0.85, 0.15]
        var downloaded: [URL] = []
        var done = 0.0
        for (n, format) in formats.enumerated() {
            let role = format.hasVideo ? "video" : "audio"
            let before = done, weight = weights[n] * 0.9
            let template = folder.appendingPathComponent("\(index)-\(role).%(ext)s").path
            job.status(formats.count > 1 ? "Downloading the \(role == "video" ? "picture" : "sound")…" : "Downloading…")
            let result = try await ExternalProcess.run(
                installed.executable,
                VideoDownload.downloadArguments(infoFile: infoFile.path, formatID: format.id, output: template, cacheDirectory: cache.path),
                environment: DownloadVideoTool.environment(), directory: folder) { line in
                    if let p = VideoDownload.progress(fromLine: line) { progress(before + weight * p) }
                }
            guard result.succeeded else { throw DownloaderFailure(output: result.messages) }
            guard let file = Self.downloadedFile(prefix: "\(index)-\(role).", in: folder) else {
                throw DownloaderFailure(output: result.messages.isEmpty ? "ERROR: the downloader saved nothing" : result.messages)
            }
            downloaded.append(file)
            done += weight
        }
        defer { downloaded.forEach { try? fm.removeItem(at: $0) } }
        progress(0.9)
        job.status(choice.formats.count > 1 ? "Joining picture and sound…" : "Finishing…")

        // Put it together as one file macOS plays.
        var notes: [String] = []
        let whole: URL
        let ext: String
        switch choice {
        case .separate(let v, _):
            whole = folder.appendingPathComponent("\(index)-joined.mp4")
            try await Self.join(video: downloaded[0], audio: downloaded[1], to: whole, retryWithH264: [.hevc, .av1].contains(v.video))
            ext = "mp4"
        case .single, .silent:
            whole = folder.appendingPathComponent("\(index)-whole.mp4")
            try await Self.tidy(downloaded[0], to: whole, audioOnly: false)
            ext = "mp4"
            if case .silent = choice { notes.append("This video has no sound FileCaddy can save, so it was saved without sound.") }
        case .audio, .audioFromVideo:
            whole = folder.appendingPathComponent("\(index)-whole.m4a")
            try await Self.tidy(downloaded[0], to: whole, audioOnly: true)
            ext = "m4a"
        }

        // Only part of it: cut on the Mac, exactly as Trim does, then drop the full download.
        var file = whole
        var kept: (String, String)?
        if let section {
            var trim = TrimMediaTool.Options()
            trim.start = section.start.map { String($0) } ?? ""
            trim.end = section.end.map { String($0) } ?? ""
            do {
                let source = try await MediaSource.load(whole)
                let range = try TrimMediaTool.section(trim, duration: source.duration)
                let product = try await TrimMediaTool().run(ToolJob(inputs: [whole], options: trim, workDirectory: folder,
                                                                    progress: { progress(0.95 + 0.05 * $0) }))
                if let cut = product.files.first?.url {
                    try? fm.removeItem(at: whole)
                    file = cut
                    kept = (TimeCode.format(range.start), TimeCode.format(range.end))
                    notes.append("Kept \(TimeCode.format(range.start))–\(TimeCode.format(range.end)).")
                }
            } catch let skip as ToolSkip {
                notes.append("Saved the whole video: \(skip.reason.prefix(1).lowercased())\(skip.reason.dropFirst())")
            }
        }
        progress(1)

        let name = VideoDownload.fileName(title: video.title, fallback: video.id, ext: ext, section: kept)
        let label = choice.formats.map(\.label).joined(separator: " + ")
        return Saved(file: ProducedFile(url: file, preferredName: name), label: label, notes: notes)
    }

    /// The file yt-dlp saved for a stream (not its .part or .ytdl leftovers).
    static func downloadedFile(prefix: String, in folder: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return items.first { url in
            let name = url.lastPathComponent
            return name.hasPrefix(prefix) && !name.hasSuffix(".part") && !name.hasSuffix(".ytdl") && !name.hasSuffix(".json")
                && ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0
        }
    }

    /// Picture from one file and sound from another, copied (not re-encoded) into one MP4.
    static func join(video: URL, audio: URL, to output: URL, retryWithH264: Bool) async throws {
        do {
            let picture = try await MediaSource.load(video)
            let sound = try await MediaSource.load(audio)
            guard let track = picture.video else {
                throw ToolFailure("The downloaded picture has no video in it.", suggestion: "Try again, or choose another quality.")
            }
            let composition = AVMutableComposition()
            let length = picture.durationTime
            guard let v = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ToolFailure("Couldn't join the picture and sound.")
            }
            try v.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track.track, at: .zero)
            v.preferredTransform = track.transform
            if let first = sound.audioTracks.first,
               let a = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let soundLength = CMTimeMinimum(sound.durationTime, length)
                try a.insertTimeRange(CMTimeRange(start: .zero, duration: soundLength), of: first, at: .zero)
            }
            try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: .mp4, progress: { _ in })
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as ToolFailure {
            if retryWithH264 { throw JoinFailure(failure: failure) }
            throw failure
        } catch {
            if retryWithH264 { throw JoinFailure(failure: ToolFailure("Couldn't join the picture and sound.")) }
            throw ToolFailure("Couldn't join the picture and sound.", suggestion: error.localizedDescription)
        }
    }

    /// Rewrites a download as a plain MP4 or M4A without re-encoding (sites often send pieces
    /// that need putting in order), keeping the download as it is if that isn't possible.
    static func tidy(_ file: URL, to output: URL, audioOnly: Bool) async throws {
        let source: MediaSource
        do {
            source = try await MediaSource.load(file)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ToolFailure("The site sent the video in a form macOS can't open.",
                              suggestion: "Try another quality. Some sites only offer formats that need converting, which FileCaddy doesn't do yet.")
        }
        do {
            if audioOnly {
                guard !source.audioTracks.isEmpty else {
                    throw ToolFailure("This video has no sound to save.", suggestion: "Choose a video quality instead of Audio only.")
                }
                let composition = try Exporter.audioOnlyComposition(source)
                do {
                    try await Exporter.export(composition, preset: AVAssetExportPresetPassthrough, to: output, fileType: .m4a, progress: { _ in })
                } catch is ToolFailure {
                    // Sound that can't be copied into an M4A as it is: make AAC of it.
                    try await Exporter.export(composition, preset: AVAssetExportPresetAppleM4A, to: output, fileType: .m4a, progress: { _ in })
                }
            } else {
                try await Exporter.export(source.asset, preset: AVAssetExportPresetPassthrough, to: output, fileType: .mp4, progress: { _ in })
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let failure as ToolFailure where audioOnly && source.audioTracks.isEmpty {
            throw failure
        } catch {
            // Plays already; keep it as it came.
            try? FileManager.default.removeItem(at: output)
            try FileManager.default.moveItem(at: file, to: output)
        }
    }
}

/// Joining HEVC or AV1 failed; asking for H.264 may work.
private struct JoinFailure: Error {
    let failure: ToolFailure
}
