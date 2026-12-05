import Foundation
import XCTest
@testable import FitCore

// Download Video's decisions, from yt-dlp's JSON to file names. No network: the JSON below is the
// shape `yt-dlp --dump-single-json` prints, cut down to the fields FileCaddy reads.

enum VideoJSON {
    static func format(_ id: String, ext: String, vcodec: String?, acodec: String?, width: Int? = nil, height: Int? = nil,
                       fps: Double? = nil, tbr: Double? = nil, abr: Double? = nil, proto: String = "https",
                       size: Int? = nil, language: Int? = nil) -> [String: Any] {
        var f: [String: Any] = ["format_id": id, "ext": ext, "protocol": proto, "url": "https://cdn.example.com/\(id)"]
        f["vcodec"] = vcodec
        f["acodec"] = acodec
        f["width"] = width
        f["height"] = height
        f["fps"] = fps
        f["tbr"] = tbr
        f["abr"] = abr
        f["filesize"] = size
        f["language_preference"] = language
        return f
    }

    /// A YouTube-like video: DASH picture in H.264, VP9 and AV1 up to 4K, sound as M4A and Opus,
    /// and the old 360p progressive MP4.
    static var youtube: [String: Any] {
        var formats: [[String: Any]] = [
            format("139", ext: "m4a", vcodec: "none", acodec: "mp4a.40.5", abr: 48, proto: "https"),
            format("140", ext: "m4a", vcodec: "none", acodec: "mp4a.40.2", abr: 129, proto: "https", size: 3_000_000, language: 10),
            format("140-drc", ext: "m4a", vcodec: "none", acodec: "mp4a.40.2", abr: 129, proto: "https", language: 10),
            format("251", ext: "webm", vcodec: "none", acodec: "opus", abr: 135),
            format("18", ext: "mp4", vcodec: "avc1.42001E", acodec: "mp4a.40.2", width: 640, height: 360, fps: 30, tbr: 500),
        ]
        for (h, w) in [(360, 640), (720, 1280), (1080, 1920), (1440, 2560), (2160, 3840)] {
            if h <= 1080 {
                formats.append(format("avc\(h)", ext: "mp4", vcodec: "avc1.640028", acodec: "none", width: w, height: h, fps: 30,
                                      tbr: Double(h) * 4, size: h * 40_000))
            }
            formats.append(format("vp9\(h)", ext: "webm", vcodec: "vp9", acodec: "none", width: w, height: h, fps: 30, tbr: Double(h) * 3))
            formats.append(format("av1\(h)", ext: "mp4", vcodec: "av01.0.08M.08", acodec: "none", width: w, height: h, fps: 30,
                                  tbr: Double(h) * 2, size: h * 30_000))
        }
        formats.append(format("sb0", ext: "mhtml", vcodec: "none", acodec: "none", proto: "mhtml"))
        return ["id": "abc123", "title": "My Trip: Day 1 / Part 2", "webpage_url": "https://www.youtube.com/watch?v=abc123",
                "duration": 125, "live_status": "not_live", "formats": formats]
    }

    /// An X-like post: progressive MP4s (no codec names) and the same over HLS.
    static var progressiveOnly: [String: Any] {
        ["id": "1700", "title": "Look at this", "webpage_url": "https://x.com/someone/status/1700",
         "formats": [
            format("hls-832", ext: "mp4", vcodec: nil, acodec: nil, width: 1280, height: 720, tbr: 832, proto: "m3u8_native"),
            format("http-832", ext: "mp4", vcodec: nil, acodec: nil, width: 1280, height: 720, tbr: 832),
            format("http-2176", ext: "mp4", vcodec: nil, acodec: nil, width: 1920, height: 1080, tbr: 2176),
            format("http-288", ext: "mp4", vcodec: nil, acodec: nil, width: 480, height: 270, tbr: 288),
         ]]
    }

    /// A SoundCloud-like track: sound only.
    static var audioOnly: [String: Any] {
        ["id": "t1", "title": "Song", "webpage_url": "https://soundcloud.com/a/song",
         "formats": [
            format("hls_opus_64", ext: "opus", vcodec: "none", acodec: "opus", abr: 64, proto: "m3u8_native"),
            format("http_mp3_128", ext: "mp3", vcodec: "none", acodec: "mp3", abr: 128),
            format("hls_aac_160", ext: "m4a", vcodec: "none", acodec: "mp4a.40.2", abr: 160, proto: "m3u8_native"),
         ]]
    }

    static func info(_ object: [String: Any]) throws -> VideoDownload.Info {
        try VideoDownload.Info(data: try JSONSerialization.data(withJSONObject: object))
    }
}

final class VideoDownloadChoiceTests: XCTestCase {
    let none = VideoDownload.Decoders(hevc: false, av1: false)
    let all = VideoDownload.Decoders(hevc: true, av1: true)

    func testReadsYtDlpJSON() throws {
        let info = try VideoJSON.info(VideoJSON.youtube)
        XCTAssertEqual(info.id, "abc123")
        XCTAssertEqual(info.site, "youtube.com")
        XCTAssertEqual(info.duration, 125)
        XCTAssertFalse(info.isLive)
        XCTAssertFalse(info.isPlaylist)
        XCTAssertEqual(info.videos.count, 1)
        let m4a = try XCTUnwrap(info.formats.first { $0.id == "140" })
        XCTAssertEqual(m4a.video, .none)
        XCTAssertEqual(m4a.audio, .aac)
        XCTAssertEqual(m4a.bytes, 3_000_000)
        XCTAssertEqual(info.formats.first { $0.id == "av11080" }?.video, .av1)
        XCTAssertEqual(info.formats.first { $0.id == "vp91080" }?.video, .other)
    }

    func testBestOnAMacWithoutAV1TakesTheSharpestH264AndM4A() throws {
        let info = try VideoJSON.info(VideoJSON.youtube)
        let choice = try VideoDownload.choose(info.formats, quality: .best, decoders: VideoDownload.Decoders(hevc: true, av1: false))
        XCTAssertEqual(choice, .separate(video: info.formats.first(where: { $0.id == "avc1080" })!, audio: info.formats.first(where: { $0.id == "140" })!))
    }

    func testBestTakesAV1AboveH264WhenTheMacPlaysIt() throws {
        let info = try VideoJSON.info(VideoJSON.youtube)
        guard case .separate(let video, let audio) = try VideoDownload.choose(info.formats, quality: .best, decoders: all) else {
            return XCTFail("expected picture and sound")
        }
        XCTAssertEqual(video.id, "av12160", "4K exists only in AV1 (and VP9, which macOS can't save)")
        XCTAssertEqual(audio.id, "140", "the original-language M4A, not the -drc or 48 kbit/s one")
    }

    func testCappedQualitiesNeverPickHEVCOrAV1() throws {
        let info = try VideoJSON.info(VideoJSON.youtube)
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .p1080, decoders: all).formats.map(\.id), ["avc1080", "140"])
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .p720, decoders: all).formats.map(\.id), ["avc720", "140"])
    }

    func testAudioOnlyTakesTheM4A() throws {
        let info = try VideoJSON.info(VideoJSON.youtube)
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .audio, decoders: none), .audio(info.formats.first(where: { $0.id == "140" })!))
    }

    func testProgressiveOnlySitePrefersPlainHTTPAndRespectsTheCap() throws {
        let info = try VideoJSON.info(VideoJSON.progressiveOnly)
        XCTAssertEqual(info.site, "x.com")
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .best, decoders: none).formats.map(\.id), ["http-2176"])
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .p720, decoders: none).formats.map(\.id), ["http-832"],
                       "same size over HLS loses to plain HTTP")
        // No separate sound: audio only keeps the sound of the smallest MP4.
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .audio, decoders: none), .audioFromVideo(info.formats.first(where: { $0.id == "http-288" })!))
    }

    func testVerticalVideoCapsTheShortSide() throws {
        let formats = [
            VideoDownload.Format(id: "tall", ext: "mp4", video: .h264, audio: .aac, width: 1080, height: 1920),
            VideoDownload.Format(id: "small", ext: "mp4", video: .h264, audio: .aac, width: 720, height: 1280),
        ]
        XCTAssertEqual(try VideoDownload.choose(formats, quality: .p1080, decoders: none).formats.map(\.id), ["tall"],
                       "a 1080×1920 reel is 1080p")
        XCTAssertEqual(try VideoDownload.choose(formats, quality: .p720, decoders: none).formats.map(\.id), ["small"])
    }

    func testAudioOnlySiteSavesM4AAndExplainsWhenThereIsNone() throws {
        let info = try VideoJSON.info(VideoJSON.audioOnly)
        XCTAssertEqual(try VideoDownload.choose(info.formats, quality: .audio, decoders: none).formats.map(\.id), ["hls_aac_160"])
        var opusOnly = VideoJSON.audioOnly
        opusOnly["formats"] = [VideoJSON.format("o", ext: "opus", vcodec: "none", acodec: "opus", abr: 64)]
        XCTAssertThrowsError(try VideoDownload.choose(try VideoJSON.info(opusOnly).formats, quality: .audio, decoders: none)) {
            XCTAssertTrue(($0 as? ToolFailure)?.message.contains("can't save without converting") == true)
        }
        // A video quality on a sound-only page: nothing with picture.
        XCTAssertThrowsError(try VideoDownload.choose(info.formats, quality: .best, decoders: none))
    }

    func testWebMOnlyAndHEV1AreRefusedNotConverted() throws {
        let formats = [
            VideoDownload.Format(id: "v", ext: "webm", video: .other, audio: .none, width: 1920, height: 1080),
            VideoDownload.Format(id: "a", ext: "webm", video: .none, audio: .other),
        ]
        XCTAssertThrowsError(try VideoDownload.choose(formats, quality: .best, decoders: all)) {
            XCTAssertTrue(($0 as? ToolFailure)?.message.contains("WebM") == true)
        }
        XCTAssertEqual(VideoDownload.videoCodec("hev1.1.6.L93.B0"), .other, "hev1 doesn't play in QuickTime")
        XCTAssertEqual(VideoDownload.videoCodec("hvc1.1.6.L93.B0"), .hevc)
        XCTAssertEqual(VideoDownload.videoCodec("none"), .none)
        XCTAssertEqual(VideoDownload.videoCodec(nil), .unknown)
    }

    func testPictureWithoutUsableSoundIsSavedSilent() throws {
        let formats = [
            VideoDownload.Format(id: "v", ext: "mp4", video: .h264, audio: .none, width: 1280, height: 720),
            VideoDownload.Format(id: "a", ext: "webm", video: .none, audio: .other),
        ]
        XCTAssertEqual(try VideoDownload.choose(formats, quality: .best, decoders: none), .silent(formats[0]))
    }

    func testCapTooLowSaysChooseBest() throws {
        let formats = [VideoDownload.Format(id: "v", ext: "mp4", video: .h264, audio: .aac, width: 3840, height: 2160)]
        XCTAssertThrowsError(try VideoDownload.choose(formats, quality: .p720, decoders: none)) {
            XCTAssertEqual(($0 as? ToolFailure)?.suggestion, "Choose Best quality instead.")
        }
    }

    func testPlaylistsAndLiveStreams() throws {
        let playlist: [String: Any] = ["_type": "playlist", "id": "PL1", "title": "Mix", "entries": [VideoJSON.youtube, VideoJSON.progressiveOnly]]
        let info = try VideoJSON.info(playlist)
        XCTAssertTrue(info.isPlaylist)
        XCTAssertEqual(info.videos.map(\.id), ["abc123", "1700"])
        var live = VideoJSON.youtube
        live["live_status"] = "is_live"
        XCTAssertTrue(try VideoJSON.info(live).isLive)
        XCTAssertThrowsError(try VideoDownload.Info(data: Data("not json".utf8)))
    }
}

final class VideoDownloadTextTests: XCTestCase {
    func testArguments() {
        let info = VideoDownload.infoArguments(url: "https://youtu.be/x", playlist: false, cacheDirectory: "/c")
        XCTAssertEqual(Array(info.suffix(2)), ["--", "https://youtu.be/x"], "the link can't be read as an option")
        XCTAssertTrue(info.contains("--ignore-config"))
        XCTAssertTrue(info.contains("--no-playlist"))
        XCTAssertFalse(info.contains("--yes-playlist"))
        XCTAssertEqual(info[info.firstIndex(of: "--cache-dir")! + 1], "/c")
        let list = VideoDownload.infoArguments(url: "https://youtube.com/playlist?list=1", playlist: true)
        XCTAssertEqual(list[list.firstIndex(of: "--playlist-items")! + 1], "1:50")

        let get = VideoDownload.downloadArguments(infoFile: "/w/0-info.json", formatID: "137", output: "/w/0-video.%(ext)s")
        XCTAssertEqual(get[get.firstIndex(of: "--format")! + 1], "137")
        XCTAssertEqual(get[get.firstIndex(of: "--load-info-json")! + 1], "/w/0-info.json")
        XCTAssertEqual(get[get.firstIndex(of: "--fixup")! + 1], "never", "no ffmpeg to fix up with")
        XCTAssertTrue(get.contains("--newline"))
        XCTAssertTrue(get.contains("--no-mtime"))
        XCTAssertFalse(get.contains { $0.contains("ffmpeg") || $0 == "--merge-output-format" })
    }

    func testJavaScriptRuntime() {
        // Deno first, then Node.js, in folder order; nothing when neither is there.
        let have: Set<String> = ["/usr/local/bin/node", "/Users/me/.deno/bin/deno"]
        let dirs = VideoDownload.runtimeSearchPaths(path: "/usr/bin:/bin:/usr/local/bin", home: "/Users/me")
        XCTAssertEqual(dirs.prefix(3), ["/usr/bin", "/bin", "/usr/local/bin"], "PATH comes first")
        XCTAssertEqual(dirs.filter { $0 == "/usr/local/bin" }.count, 1)
        XCTAssertTrue(dirs.contains("/opt/homebrew/bin"), "the app's own PATH is bare when opened from Finder")
        XCTAssertEqual(VideoDownload.findJSRuntime(in: dirs, isExecutable: have.contains),
                       VideoDownload.JSRuntime(name: "deno", path: "/Users/me/.deno/bin/deno"))
        XCTAssertEqual(VideoDownload.findJSRuntime(in: dirs, isExecutable: { $0 == "/usr/local/bin/node" })?.argument,
                       "node:/usr/local/bin/node")
        XCTAssertNil(VideoDownload.findJSRuntime(in: dirs, isExecutable: { _ in false }))

        let args = VideoDownload.infoArguments(url: "https://youtu.be/x", playlist: false,
                                               jsRuntime: "deno:/Users/me/Library/Application Support/FileCaddy/Components/deno/deno-ab")
        XCTAssertEqual(args[args.firstIndex(of: "--js-runtimes")! + 1],
                       "deno:/Users/me/Library/Application Support/FileCaddy/Components/deno/deno-ab", "one argument, spaces and all")
        XCTAssertFalse(VideoDownload.infoArguments(url: "https://vimeo.com/1", playlist: false).contains("--js-runtimes"))

        for link in ["https://www.youtube.com/watch?v=x", "https://youtu.be/x", "https://m.youtube.com/shorts/x",
                     "https://music.youtube.com/watch?v=x", "https://www.youtube-nocookie.com/embed/x"] {
            XCTAssertTrue(VideoDownload.isYouTube(URL(string: link)!), link)
        }
        for link in ["https://vimeo.com/1", "https://notyoutube.com/x", "https://youtube.com.evil.example/x", "https://x.com/a/status/1"] {
            XCTAssertFalse(VideoDownload.isYouTube(URL(string: link)!), link)
        }

        XCTAssertTrue(VideoDownload.needsJSRuntime(
            "WARNING: [youtube] No supported JavaScript runtime could be found. See https://github.com/yt-dlp/yt-dlp/wiki/EJS"))
        XCTAssertFalse(VideoDownload.needsJSRuntime("ERROR: [youtube] abc: Private video"))
    }

    func testVersionNumbers() {
        XCTAssertEqual(VideoDownload.versionNumber(fromOutput: "2026.11.30\n", program: "yt-dlp"), "2026.11.30")
        XCTAssertEqual(VideoDownload.versionNumber(fromOutput: "deno 2.9.8 (stable, release, aarch64-apple-darwin)\nv8 14.0\ntypescript 5.9\n",
                                                   program: "deno"), "2.9.8")
        XCTAssertNil(VideoDownload.versionNumber(fromOutput: "\n  \n", program: "deno"))
    }

    func testDenosChecksumFile() {
        // Deno publishes one `<zip>.sha256sum` per download, in the same "hash  name" form.
        let line = "9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e  deno-aarch64-apple-darwin.zip\n"
        XCTAssertEqual(VideoDownload.expectedSHA256(in: line, for: "deno-aarch64-apple-darwin.zip"),
                       "9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e")
        XCTAssertNil(VideoDownload.expectedSHA256(in: line, for: "deno-x86_64-apple-darwin.zip"), "the other Mac's zip doesn't count")
    }

    func testProgressLines() {
        XCTAssertEqual(VideoDownload.progress(fromLine: "FCPROGRESS 500 1000 NA NA NA"), 0.5)
        XCTAssertEqual(VideoDownload.progress(fromLine: "FCPROGRESS 250 NA 1000 NA NA"), 0.25)
        XCTAssertEqual(VideoDownload.progress(fromLine: "FCPROGRESS 1234 NA NA 3 12"), 0.25, "fragments when sizes are unknown")
        XCTAssertNil(VideoDownload.progress(fromLine: "FCPROGRESS NA NA NA NA NA"))
        XCTAssertEqual(VideoDownload.progress(fromLine: "FCPROGRESS 2000 1000 NA NA NA"), 1, "never past the end")
        XCTAssertEqual(VideoDownload.progress(fromLine: "[download]  42.0% of ~ 10.00MiB at 2.00MiB/s ETA 00:03"), 0.42)
        XCTAssertNil(VideoDownload.progress(fromLine: "[youtube] abc: Downloading webpage"))
        XCTAssertNil(VideoDownload.progress(fromLine: ""))
    }

    func testErrorsBecomePlainMessages() {
        func message(_ output: String) -> String { VideoDownload.failure(fromOutput: output).message }
        XCTAssertTrue(message("ERROR: [youtube] abc: Private video. Sign in if you've been granted access to this video").contains("private"))
        XCTAssertTrue(message("ERROR: [youtube] abc: Video unavailable. This video has been removed by the uploader").contains("removed"))
        XCTAssertTrue(message("ERROR: [youtube] abc: Sign in to confirm your age. This video may be inappropriate for some users.")
            .contains("FileCaddy doesn't use your accounts"))
        XCTAssertTrue(message("ERROR: [Instagram] C1: Requested content is not available, rate-limit reached or login required")
            .contains("signing in"))
        XCTAssertTrue(message("ERROR: [youtube] abc: Video unavailable. The uploader has not made this video available in your country")
            .contains("country"))
        XCTAssertTrue(message("ERROR: Unsupported URL: https://example.com/page").contains("can't download from this site"))
        XCTAssertTrue(message("ERROR: [youtube] abc: This live event will begin in 3 hours.").contains("live stream"))
        XCTAssertTrue(message("ERROR: [generic] Unable to download webpage: <urlopen error [Errno 8] nodename nor servname provided, or not known>")
            .contains("Couldn't reach"))
        XCTAssertTrue(message("ERROR: unable to download video data: HTTP Error 403: Forbidden").contains("refused"))
        let other = VideoDownload.failure(fromOutput: "WARNING: x\nERROR: [vimeo] 123: Something odd happened; please report this issue on GitHub")
        XCTAssertEqual(other.message, "Couldn't download this video.")
        XCTAssertEqual(other.suggestion, "The downloader said: Something odd happened")
    }

    func testWhichFailuresTryANewerDownloader() {
        XCTAssertTrue(VideoDownload.newerDownloaderMayHelp("ERROR: Unsupported URL: https://newsite.example/v/1"))
        XCTAssertTrue(VideoDownload.newerDownloaderMayHelp("ERROR: [youtube] abc: Unable to extract nsig function code"))
        XCTAssertTrue(VideoDownload.newerDownloaderMayHelp("ERROR: unable to download video data: HTTP Error 403: Forbidden"))
        XCTAssertFalse(VideoDownload.newerDownloaderMayHelp("ERROR: [youtube] abc: Private video"))
        XCTAssertFalse(VideoDownload.newerDownloaderMayHelp("no error lines here"))
    }

    func testChecksumsFile() {
        let sums = """
        3f9e1c0a2b4d6e8f00112233445566778899aabbccddeeff0011223344556677  yt-dlp
        AABBCCDDEEFF00112233445566778899AABBCCDDEEFF00112233445566778899  yt-dlp_macos
        0000000000000000000000000000000000000000000000000000000000000000  yt-dlp_macos.zip
        """
        XCTAssertEqual(VideoDownload.expectedSHA256(in: sums, for: "yt-dlp_macos"),
                       "aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899")
        XCTAssertNil(VideoDownload.expectedSHA256(in: sums, for: "yt-dlp_linux"))
        XCTAssertNil(VideoDownload.expectedSHA256(in: "<html>Not Found</html>", for: "yt-dlp_macos"))
    }

    func testComponentStateAndFreshness() throws {
        let installed = Date(timeIntervalSince1970: 1_800_000_000)
        let state = VideoDownload.ComponentState(version: "2026.11.30", sha256: "ab", file: "yt-dlp-ab", installedAt: installed, checkedAt: installed)
        XCTAssertEqual(VideoDownload.ComponentState.decode(try state.encoded()), state)
        XCTAssertNil(VideoDownload.ComponentState.decode(Data("{}".utf8)))
        XCTAssertFalse(state.needsCheck(now: installed.addingTimeInterval(6 * 86_400)))
        XCTAssertTrue(state.needsCheck(now: installed.addingTimeInterval(7 * 86_400)))
        XCTAssertTrue(state.needsCheck(now: installed.addingTimeInterval(-2 * 86_400)), "a clock set back far is checked too")
        XCTAssertFalse(state.needsCheck(now: installed.addingTimeInterval(-3600)))
    }

    func testFileNames() {
        XCTAssertEqual(VideoDownload.fileName(title: "My Trip: Day 1 / Part 2", fallback: "x", ext: "mp4"), "My Trip - Day 1 - Part 2.mp4")
        XCTAssertEqual(VideoDownload.fileName(title: "..hidden?*<>", fallback: "x", ext: "mp4"), "hidden.mp4")
        XCTAssertEqual(VideoDownload.fileName(title: "Line\none\ttab  \"quoted\"", fallback: "x", ext: "m4a"), "Line one tab 'quoted'.m4a")
        XCTAssertEqual(VideoDownload.fileName(title: "   ", fallback: "abc123", ext: "mp4"), "abc123.mp4")
        XCTAssertEqual(VideoDownload.fileName(title: "", fallback: "", ext: "mp4"), "Video.mp4")
        XCTAssertEqual(VideoDownload.fileName(title: "Clip", fallback: "x", ext: "mp4", section: ("1:05", "2:30")), "Clip (1.05–2.30).mp4")
        let long = VideoDownload.fileName(title: String(repeating: "日本語のタイトル", count: 40), fallback: "x", ext: "mp4")
        XCTAssertLessThanOrEqual(long.utf8.count, 255)
        XCTAssertTrue(long.hasSuffix(".mp4"))
        XCTAssertFalse(VideoDownload.fileName(title: "a/b\\c|d", fallback: "x", ext: "").contains { "/\\|".contains($0) })
    }
}

final class WebLinkInputTests: XCTestCase {
    func testAddressesBecomeLinkFilesOnlyForToolsThatTakeLinks() throws {
        let urls = try AgentBridge.expand(["https://www.youtube.com/watch?v=abc123"], links: true)
        defer { urls.forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }
        XCTAssertEqual(urls.count, 1)
        XCTAssertTrue(WebLinks.isLinkFile(urls[0]))
        XCTAssertTrue(WebLinks.isTyped(urls[0]))
        XCTAssertEqual(try WebLinks.address(inFile: urls[0]).absoluteString, "https://www.youtube.com/watch?v=abc123")
        XCTAssertThrowsError(try AgentBridge.expand(["https://example.com/v"], links: false)) {
            XCTAssertTrue(($0 as? ToolFailure)?.message.contains("web address") == true)
        }
    }

    func testURLFilesAndSchemes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let windows = dir.appendingPathComponent("clip.url")
        try "[InternetShortcut]\r\nURL=https://vimeo.com/123\r\n".write(to: windows, atomically: true, encoding: .utf8)
        XCTAssertEqual(try WebLinks.address(inFile: windows).absoluteString, "https://vimeo.com/123")
        let local = dir.appendingPathComponent("file.url")
        try "[InternetShortcut]\nURL=file:///etc/hosts\n".write(to: local, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try WebLinks.address(inFile: local), "only web addresses by default")
        XCTAssertEqual(try WebLinks.address(inFile: local, schemes: ["file"]).scheme, "file")
        XCTAssertTrue(WebLinks.looksLikeAddress(" HTTPS://x.com/a "))
        XCTAssertFalse(WebLinks.looksLikeAddress("/Users/me/https.mov"))
    }

    func testDownloadsAreTheDefaultForDownloadTools() {
        let downloads = URL(fileURLWithPath: "/tmp/dl", isDirectory: true)
        let saver = ToolDescriptor(id: "d", name: "D", summary: "", categories: [.video], accepts: [.other], acceptsLinks: true, savesToDownloads: true)
        let pdf = ToolDescriptor(id: "p", name: "P", summary: "", categories: [.pdf], accepts: [.other], acceptsLinks: true)
        let dropped = URL(fileURLWithPath: "/Users/me/Desktop/page.webloc")
        XCTAssertEqual(WebLinks.location(for: [dropped], tool: saver, preferred: .nextToOriginal, downloads: downloads), .folder(downloads))
        XCTAssertEqual(WebLinks.location(for: [dropped], tool: pdf, preferred: .nextToOriginal, downloads: downloads), .nextToOriginal)
        let chosen = URL(fileURLWithPath: "/tmp/out", isDirectory: true)
        XCTAssertEqual(WebLinks.location(for: [dropped], tool: saver, preferred: .folder(chosen), downloads: downloads), .folder(chosen))
    }

    func testSchemaForLinkTools() {
        let schema = ToolSchema.inputSchema(fields: [], defaults: .object([:]), presets: [], accepts: [.other], combines: false, links: true)
        let files = schema["properties"]?["files"]?["description"]?.stringValue ?? ""
        XCTAssertTrue(files.contains("https://"), files)
        let folder = schema["properties"]?["outputFolder"]?["description"]?.stringValue ?? ""
        XCTAssertTrue(folder.contains("Downloads"), folder)
    }
}
