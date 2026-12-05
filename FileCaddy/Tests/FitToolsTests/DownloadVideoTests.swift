import AVFoundation
import Foundation
import FitCore
@testable import FitTools
import XCTest

/// Download Video end to end without the network: a fake yt-dlp (a shell script) "downloads" local
/// sample files, and the component's fetch is replaced by a local copy. Everything after yt-dlp
/// (choosing formats, joining picture and sound, cutting a section, naming) is the real code.
final class DownloadVideoTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// What the fake GitHub serves; tests change it to publish a "newer" yt-dlp.
    final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var _program: URL
        private var _sums: String
        private var _offline = false
        private var _fetches: [String] = []

        init(program: URL, sums: String) {
            _program = program
            _sums = sums
        }

        /// Serves `program` with its checksum: a yt-dlp-style SHA2-256SUMS, or Deno's one-line
        /// `<zip>.sha256sum` when `asset` is a Deno zip.
        func publish(_ program: URL, asset: String = "yt-dlp_macos") throws {
            let hash = try FileHasher.hash(program, algorithms: [.sha256])[.sha256]!
            lock.lock(); defer { lock.unlock() }
            _program = program
            _sums = asset == "yt-dlp_macos" ? "\(String(repeating: "0", count: 64))  yt-dlp\n\(hash)  yt-dlp_macos\n" : "\(hash)  \(asset)\n"
        }

        func setSums(_ text: String) { lock.lock(); _sums = text; lock.unlock() }
        func setOffline(_ value: Bool) { lock.lock(); _offline = value; lock.unlock() }
        var fetches: [String] { lock.lock(); defer { lock.unlock() }; return _fetches }

        func fetch(_ url: URL, to file: URL) throws {
            lock.lock()
            _fetches.append(url.lastPathComponent)
            let offline = _offline, program = _program, sums = _sums
            lock.unlock()
            if offline { throw URLError(.notConnectedToInternet) }
            try? FileManager.default.removeItem(at: file)
            if url.lastPathComponent == "SHA2-256SUMS" || url.lastPathComponent.hasSuffix(".sha256sum") {
                try sums.write(to: file, atomically: true, encoding: .utf8)
            } else {
                try FileManager.default.copyItem(at: program, to: file)
            }
        }
    }

    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var _now = Date(timeIntervalSince1970: 1_800_000_000)
        var now: Date { lock.lock(); defer { lock.unlock() }; return _now }
        func advance(days: Double) { lock.lock(); _now = _now.addingTimeInterval(days * 86_400); lock.unlock() }
    }

    final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func add(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
    }

    func component(_ server: Server, clock: Clock = Clock()) -> ManagedComponent {
        ManagedComponent(.init(kind: .ytdlp, directory: dir.appendingPathComponent("Components/yt-dlp", isDirectory: true),
                               programURL: URL(string: "https://downloads.example.invalid/yt-dlp_macos")!,
                               sumsURL: URL(string: "https://downloads.example.invalid/SHA2-256SUMS")!,
                               fetch: { url, file, progress in try server.fetch(url, to: file); progress(1) },
                               now: { clock.now }))
    }

    /// FileCaddy's Deno, served by `server` as Deno's GitHub release would.
    func denoComponent(_ server: Server, clock: Clock = Clock()) -> ManagedComponent {
        let kind = ManagedComponent.Kind.deno
        return ManagedComponent(.init(kind: kind, directory: dir.appendingPathComponent("Components/deno", isDirectory: true),
                                      programURL: URL(string: "https://downloads.example.invalid/\(kind.assetName)")!,
                                      sumsURL: URL(string: "https://downloads.example.invalid/\(kind.assetName).sha256sum")!,
                                      fetch: { url, file, progress in try server.fetch(url, to: file); progress(1) },
                                      now: { clock.now }))
    }

    /// A zip like Deno's release: one program called `deno` that prints its version.
    func fakeDenoZip(version: String = "9.9.9") throws -> URL {
        let folder = dir.appendingPathComponent("deno-src-\(version)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("deno")
        try """
        #!/bin/sh
        if [ "$1" = "--version" ]; then echo "deno \(version) (stable, release, test)"; echo "v8 13.0"; echo "typescript 5.9"; fi
        """.write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let zip = dir.appendingPathComponent("deno-\(version).zip")
        try? FileManager.default.removeItem(at: zip)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", program.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        return zip
    }

    /// A Deno server already publishing a working zip.
    func denoServer() throws -> Server {
        let zip = try fakeDenoZip()
        let server = Server(program: zip, sums: "")
        try server.publish(zip, asset: ManagedComponent.Kind.deno.assetName)
        return server
    }

    // MARK: Fake yt-dlp

    /// A shell script standing in for yt-dlp. `--version` prints `version`; `--dump-single-json`
    /// prints `info` (or fails with `infoError`); `--format v1` / `a1` copy the sample files to the
    /// output name and print progress. Every call's arguments are logged.
    /// With `needsRuntime`, the lookup fails as yt-dlp does without a JavaScript runtime unless
    /// `--js-runtimes` is given.
    func fakeYTDLP(name: String, version: String, info: URL?, infoError: String? = nil,
                   video: URL? = nil, audio: URL? = nil, needsRuntime: Bool = false) throws -> URL {
        let log = dir.appendingPathComponent("calls.log").path
        let script = """
        #!/bin/sh
        echo "$*" >> '\(log)'
        fmt=""; out=""; prev=""; rt=""
        for a in "$@"; do
          case "$prev" in
            --format) fmt="$a" ;;
            --output) out="$a" ;;
            --js-runtimes) rt="$a" ;;
          esac
          prev="$a"
        done
        for a in "$@"; do
          if [ "$a" = "--version" ]; then echo '\(version)'; exit 0; fi
          if [ "$a" = "--dump-single-json" ] && [ -z "$rt" ] && [ "\(needsRuntime ? "yes" : "no")" = "yes" ]; then
            echo 'WARNING: [test] No supported JavaScript runtime could be found. See https://github.com/yt-dlp/yt-dlp/wiki/EJS' >&2
            echo 'ERROR: [test] abc123: Requested format is not available' >&2
            exit 1
          fi
          if [ "$a" = "--dump-single-json" ]; then
            \(infoError.map { "echo '\($0)' >&2; exit 1" } ?? "cat '\(info?.path ?? "/dev/null")'; exit 0")
          fi
        done
        case "$fmt" in
          v1) src='\(video?.path ?? "")'; ext=mp4 ;;
          a1) src='\(audio?.path ?? "")'; ext=m4a ;;
          *) echo "ERROR: [test] x: Requested format is not available" >&2; exit 1 ;;
        esac
        dest=$(printf '%s' "$out" | sed "s/%(ext)s/$ext/")
        echo "[download] Destination: $dest"
        echo "FCPROGRESS 50 100 NA NA NA"
        cp "$src" "$dest"
        echo "FCPROGRESS 100 100 NA NA NA"
        """
        let url = dir.appendingPathComponent(name)
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    var calls: [String] {
        (try? String(contentsOf: dir.appendingPathComponent("calls.log"), encoding: .utf8))?
            .components(separatedBy: "\n").filter { !$0.isEmpty } ?? []
    }

    /// Picture only (H.264, 1.4 s) as an MP4, like a site's DASH video stream. Made without an
    /// encoder, so it works on CI machines that can't encode video.
    func pictureOnlyMP4() async throws -> URL {
        let mov = try AVFixtures.withColourProfileOnly(in: dir)
        let mp4 = dir.appendingPathComponent("picture.mp4")
        try await Exporter.export(AVURLAsset(url: mov), preset: AVAssetExportPresetPassthrough, to: mp4, fileType: .mp4, progress: { _ in })
        return mp4
    }

    /// Sound only (AAC, 3 s) as an M4A, like a site's audio stream.
    func soundOnlyM4A(seconds: Double = 3) throws -> URL {
        let url = dir.appendingPathComponent("sound.m4a")
        let rate = 44_100.0
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000,
            ])
            let frames = AVAudioFrameCount(seconds * rate)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
            buffer.frameLength = frames
            for c in 0..<Int(file.processingFormat.channelCount) {
                for i in 0..<Int(frames) { buffer.floatChannelData![c][i] = Float(sin(2 * .pi * 440 * Double(i) / rate) * 0.3) }
            }
            try file.write(from: buffer)
        } catch {
            throw XCTSkip("AAC encoding isn't available on this machine: \(error)")
        }
        return url
    }

    func infoJSON(title: String = "Test Clip: Part 1") throws -> URL {
        let info: [String: Any] = [
            "id": "abc123", "title": title, "webpage_url": "https://www.youtube.com/watch?v=abc123", "duration": 3,
            "live_status": "not_live",
            "formats": [
                ["format_id": "a1", "ext": "m4a", "protocol": "https", "vcodec": "none", "acodec": "mp4a.40.2", "abr": 128,
                 "url": "https://cdn.example.invalid/a1"],
                ["format_id": "v1", "ext": "mp4", "protocol": "https", "vcodec": "avc1.64000c", "acodec": "none",
                 "width": 320, "height": 180, "fps": 5, "url": "https://cdn.example.invalid/v1"],
                ["format_id": "w1", "ext": "webm", "protocol": "https", "vcodec": "vp9", "acodec": "none",
                 "width": 1920, "height": 1080, "url": "https://cdn.example.invalid/w1"],
            ],
        ]
        let url = dir.appendingPathComponent("info.json")
        try JSONSerialization.data(withJSONObject: info).write(to: url)
        return url
    }

    /// Installs `program` through the component (checksum and all) and returns a tool that uses it.
    /// `deno` serves FileCaddy's Deno (a working one by default); `runtimeDirs` are searched for a
    /// Deno or Node.js already on the Mac (none by default, unlike the CI machine).
    func makeTool(with program: URL, server: Server? = nil, deno: Server? = nil,
                  runtimeDirs: [String] = []) async throws -> (DownloadVideoTool, Server) {
        let server = server ?? Server(program: program, sums: "")
        try server.publish(program)
        let downloader = component(server)
        _ = try await downloader.ready(progress: { _ in }, status: { _ in })
        let denoSource = try deno ?? denoServer()
        let runtime = denoComponent(denoSource)
        return (DownloadVideoTool(downloader: downloader, runtime: runtime, runtimeDirs: runtimeDirs,
                                  decoders: .init(hevc: false, av1: false)), server)
    }

    func run(_ tool: DownloadVideoTool, link: String = "https://www.youtube.com/watch?v=abc123",
             set assignments: [String] = [], statuses: Lines? = nil) async throws -> (ItemOutcome, URL) {
        let input = try WebLinks.makeLinkFile(for: link)
        addTeardownBlock { try? FileManager.default.removeItem(at: input.deletingLastPathComponent()) }
        let any = AnyTool(tool)
        var options = try any.defaultOptionsJSON()
        if !assignments.isEmpty { options = try OptionsCoding.overlay(options, assignments: assignments) }
        let out = dir.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let outcomes = await JobRunner().runToCompletion(tool: any, inputs: [input], options: options, location: .folder(out)) { event in
            if case .status(_, let text) = event { statuses?.add(text) }
        }
        return (try XCTUnwrap(outcomes.first), out)
    }

    // MARK: The downloader component

    func testFirstUseDownloadsChecksAndKeepsTheDownloader() async throws {
        let program = try fakeYTDLP(name: "fake-a", version: "2099.01.01", info: nil)
        let server = Server(program: program, sums: "")
        try server.publish(program)
        let downloader = component(server)
        let statuses = Lines()
        let nothing = await downloader.current()
        XCTAssertNil(nothing)

        let installed = try await downloader.ready(progress: { _ in }, status: { statuses.add($0) })
        XCTAssertEqual(statuses.all, [ManagedComponent.Kind.ytdlp.firstUseStatus])
        XCTAssertEqual(installed.state.version, "2099.01.01", "ran --version to prove it works")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: installed.executable.path))
        XCTAssertEqual(installed.executable.deletingLastPathComponent().lastPathComponent, "yt-dlp")
        XCTAssertEqual(server.fetches, ["SHA2-256SUMS", "yt-dlp_macos"])

        // Next time: no download, no status.
        let again = try await downloader.ready(progress: { _ in }, status: { statuses.add($0) })
        XCTAssertEqual(again, installed)
        XCTAssertEqual(server.fetches.count, 2)
        XCTAssertEqual(statuses.all.count, 1)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: installed.executable.deletingLastPathComponent().path)
        XCTAssertFalse(leftovers.contains { $0.hasPrefix(".download-") || $0.hasPrefix(".sums-") }, "\(leftovers)")
    }

    func testAMismatchedChecksumIsNeverRun() async throws {
        let program = try fakeYTDLP(name: "fake-a", version: "2099.01.01", info: nil)
        let server = Server(program: program, sums: "")
        server.setSums("\(String(repeating: "ab", count: 32))  yt-dlp_macos\n")
        let downloader = component(server)
        do {
            _ = try await downloader.ready(progress: { _ in }, status: { _ in })
            XCTFail("a download that doesn't match its checksum must not be used")
        } catch let failure as ToolFailure {
            XCTAssertTrue(failure.message.contains("didn't match"), failure.message)
        }
        let isNil = await downloader.current() == nil
        XCTAssertTrue(isNil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("calls.log").path), "it was never started")

        server.setSums("<html>Not Found</html>")
        do {
            _ = try await downloader.ready(progress: { _ in }, status: { _ in })
            XCTFail("no checksum, no download")
        } catch let failure as ToolFailure {
            XCTAssertTrue(failure.message.contains("checksum"), failure.message)
        }
    }

    func testOfflineFirstUseExplainsTheOneTimeDownload() async throws {
        let program = try fakeYTDLP(name: "fake-a", version: "2099.01.01", info: nil)
        let server = Server(program: program, sums: "")
        server.setOffline(true)
        do {
            _ = try await component(server).ready(progress: { _ in }, status: { _ in })
            XCTFail("offline")
        } catch let failure as ToolFailure {
            XCTAssertEqual(failure.message, "Couldn't get FileCaddy's video downloader.")
            XCTAssertTrue(failure.suggestion?.contains("35 MB") == true)
        }
    }

    func testWeeklyCheckKeepsTheCopyWhenUnchangedOrOffline() async throws {
        let program = try fakeYTDLP(name: "fake-a", version: "2099.01.01", info: nil)
        let server = Server(program: program, sums: "")
        try server.publish(program)
        let clock = Clock()
        let downloader = component(server, clock: clock)
        let first = try await downloader.ready(progress: { _ in }, status: { _ in })

        // Six days on: nothing is checked.
        clock.advance(days: 6)
        _ = try await downloader.ready(progress: { _ in }, status: { _ in })
        XCTAssertEqual(server.fetches.count, 2)

        // A week on: the current copy comes back at once and a check runs; nothing new, so only the sums are read.
        clock.advance(days: 2)
        let used = try await downloader.ready(progress: { _ in }, status: { _ in })
        XCTAssertEqual(used.executable, first.executable)
        let newer = try await downloader.newer(than: used)
        XCTAssertNil(newer, "the same yt-dlp is still the latest")
        XCTAssertEqual(server.fetches.filter { $0 == "yt-dlp_macos" }.count, 1, "an unchanged copy isn't downloaded again")
        let checked = await downloader.current()?.state.checkedAt
        XCTAssertEqual(checked, clock.now)

        // Another week, offline: the old copy keeps working.
        clock.advance(days: 8)
        server.setOffline(true)
        let offline = try await downloader.ready(progress: { _ in }, status: { _ in })
        XCTAssertEqual(offline.executable, first.executable)
        _ = try? await downloader.newer(than: offline)
        let still = await downloader.current()
        XCTAssertEqual(still?.executable, first.executable)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: first.executable.path))
    }

    func testANewerReleaseReplacesTheOldCopy() async throws {
        let a = try fakeYTDLP(name: "fake-a", version: "2099.01.01", info: nil)
        let b = try fakeYTDLP(name: "fake-b", version: "2099.02.01", info: nil)
        let server = Server(program: a, sums: "")
        try server.publish(a)
        let downloader = component(server)
        let old = try await downloader.ready(progress: { _ in }, status: { _ in })
        try server.publish(b)
        let found = try await downloader.newer(than: old)
        let new = try XCTUnwrap(found)
        XCTAssertEqual(new.state.version, "2099.02.01")
        XCTAssertNotEqual(new.executable, old.executable)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.executable.path), "older copies are removed")
    }

    // MARK: Downloading

    func testBestQualityJoinsPictureAndSoundAndCutsASection() async throws {
        let picture = try await pictureOnlyMP4()
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(), video: picture, audio: sound)
        let (tool, _) = try await makeTool(with: program)

        let (whole, out) = try await run(tool)
        let report = try XCTUnwrap(whole.report, "\(String(describing: whole.failure))")
        let file = try XCTUnwrap(report.saved.first)
        XCTAssertEqual(file.lastPathComponent, "Test Clip - Part 1.mp4", "named after the title, without the colon")
        XCTAssertEqual(file.deletingLastPathComponent().standardizedFileURL, out.standardizedFileURL)
        let asset = AVURLAsset(url: file)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1, "picture and sound joined into one MP4")
        let joinedLength = try await AVFixtures.duration(file)
        XCTAssertEqual(joinedLength, 1.4, accuracy: 0.15, "as long as the picture")
        XCTAssertTrue(report.notes.contains("Saved from youtube.com."), "\(report.notes)")
        XCTAssertTrue(report.detail?.contains("yt-dlp 2099.01.01") == true, report.detail ?? "")

        let downloads = calls.filter { $0.contains("--format") }
        XCTAssertEqual(downloads.count, 2)
        XCTAssertTrue(downloads.allSatisfy { $0.contains("--load-info-json") && $0.contains("--fixup never") }, "\(downloads)")
        XCTAssertTrue(calls.contains { $0.contains("--dump-single-json") && $0.contains("--no-playlist") })
        XCTAssertFalse(calls.contains { $0.contains("--format w1") }, "WebM is never asked for")

        // Same link again, first second only: cut on the Mac, and the first download isn't overwritten.
        let (part, _) = try await run(tool, set: ["start=0", "end=1"])
        let cut = try XCTUnwrap(part.report?.saved.first, "\(String(describing: part.failure))")
        XCTAssertEqual(cut.lastPathComponent, "Test Clip - Part 1 (0.00–0.01).mp4")
        let cutLength = try await AVFixtures.duration(cut)
        XCTAssertLessThan(cutLength, 1.3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(),
                       ["Test Clip - Part 1 (0.00–0.01).mp4", "Test Clip - Part 1.mp4"], "the full download of the cut isn't kept")
    }

    func testAudioOnlySavesAnM4AAndCanCutIt() async throws {
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(title: "Song"), audio: sound)
        let (tool, _) = try await makeTool(with: program)

        let (whole, _) = try await run(tool, set: ["quality=audio"])
        let file = try XCTUnwrap(whole.report?.saved.first, "\(String(describing: whole.failure))")
        XCTAssertEqual(file.lastPathComponent, "Song.m4a")
        let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .video)
        XCTAssertTrue(tracks.isEmpty)
        let songLength = try await AVFixtures.duration(file)
        XCTAssertEqual(songLength, 3, accuracy: 0.2)
        XCTAssertEqual(calls.filter { $0.contains("--format") }.count, 1, "only the sound is downloaded")

        let (part, _) = try await run(tool, set: ["quality=audio", "start=1", "end=2"])
        let cut = try XCTUnwrap(part.report?.saved.first, "\(String(describing: part.failure))")
        XCTAssertEqual(cut.lastPathComponent, "Song (0.01–0.02).m4a")
        let partLength = try await AVFixtures.duration(cut)
        XCTAssertEqual(partLength, 1, accuracy: 0.2)
    }

    func testBadSettingsFailBeforeAnythingIsDownloaded() async throws {
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON())
        let (tool, _) = try await makeTool(with: program)
        let before = calls.count
        let (backwards, _) = try await run(tool, set: ["start=2:00", "end=1:00"])
        XCTAssertTrue(backwards.failure?.message.contains("Nothing would be left") == true, "\(backwards)")
        let (quality, _) = try await run(tool, set: ["quality=4k"])
        XCTAssertTrue(quality.failure?.message.contains("4k") == true, "\(quality)")
        XCTAssertEqual(calls.count, before, "yt-dlp wasn't started")
    }

    func testSiteErrorsAreExplainedInPlainWords() async throws {
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: nil,
                                    infoError: "ERROR: [youtube] abc123: Private video. Sign in if you have been granted access to this video")
        let (tool, server) = try await makeTool(with: program)
        let (outcome, _) = try await run(tool)
        let failure = try XCTUnwrap(outcome.failure, "\(outcome)")
        XCTAssertEqual(failure.message, "This video is private, has been removed, or the link is wrong.")
        XCTAssertEqual(server.fetches.count, 2, "a private video isn't a reason to look for a newer downloader")
    }

    func testABrokenExtractorIsRetriedWithANewerDownloader() async throws {
        let broken = try fakeYTDLP(name: "fake-old", version: "2099.01.01", info: nil,
                                   infoError: "ERROR: [youtube] abc123: Unable to extract nsig function code; please report this issue")
        let sound = try soundOnlyM4A()
        let fixed = try fakeYTDLP(name: "fake-new", version: "2099.02.01", info: try infoJSON(title: "Song"), audio: sound)
        let (tool, server) = try await makeTool(with: broken)
        try server.publish(fixed)

        let (outcome, _) = try await run(tool, set: ["quality=audio"])
        let report = try XCTUnwrap(outcome.report, "\(String(describing: outcome.failure))")
        XCTAssertEqual(report.saved.first?.lastPathComponent, "Song.m4a")
        XCTAssertTrue(report.detail?.contains("2099.02.01") == true, report.detail ?? "")
    }

    func testOnlyLinksAreTaken() async throws {
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: nil)
        let (tool, _) = try await makeTool(with: program)
        let movie = try AVFixtures.withColourProfileOnly(in: dir)
        let outcomes = await JobRunner().runToCompletion(tool: AnyTool(tool), inputs: [movie], options: try AnyTool(tool).defaultOptionsJSON(),
                                                         location: .folder(dir))
        XCTAssertTrue(outcomes.first?.isSkipped == true, "\(outcomes)")
    }

    // MARK: YouTube's JavaScript runtime

    func testDenoIsUnpackedCheckedAndKept() async throws {
        let server = try denoServer()
        let deno = denoComponent(server)
        let statuses = Lines()
        let installed = try await deno.ready(progress: { _ in }, status: { statuses.add($0) })
        XCTAssertEqual(statuses.all, ["Getting YouTube support (one-time, about 40 MB)…"])
        XCTAssertEqual(installed.state.version, "9.9.9", "from “deno 9.9.9 (stable, …)”")
        XCTAssertTrue(installed.executable.lastPathComponent.hasPrefix("deno-"))
        XCTAssertEqual(installed.executable.deletingLastPathComponent().lastPathComponent, "deno")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: installed.executable.path))
        let kind = ManagedComponent.Kind.deno
        XCTAssertEqual(server.fetches, [kind.assetName + ".sha256sum", kind.assetName])
        XCTAssertTrue(kind.assetName == "deno-aarch64-apple-darwin.zip" || kind.assetName == "deno-x86_64-apple-darwin.zip", kind.assetName)
        let left = try FileManager.default.contentsOfDirectory(atPath: installed.executable.deletingLastPathComponent().path)
        XCTAssertFalse(left.contains { $0.hasPrefix(".") }, "no partial downloads or unpack folders left: \(left)")

        // The zip is what's checked: a wrong checksum means it's never unpacked or run.
        let other = try denoServer()
        other.setSums("\(String(repeating: "cd", count: 32))  \(kind.assetName)\n")
        try FileManager.default.removeItem(at: dir.appendingPathComponent("Components/deno"))
        do {
            _ = try await denoComponent(other).ready(progress: { _ in }, status: { _ in })
            XCTFail("a zip that doesn't match its checksum must not be used")
        } catch let failure as ToolFailure {
            XCTAssertTrue(failure.message.contains("YouTube support"), failure.message)
        }
    }

    func testYouTubeGetsFileCaddysDenoWhenTheMacHasNoRuntime() async throws {
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(title: "Song"), audio: sound)
        let deno = try denoServer()
        let (tool, _) = try await makeTool(with: program, deno: deno)
        let statuses = Lines()
        let (outcome, _) = try await run(tool, set: ["quality=audio"], statuses: statuses)
        XCTAssertNotNil(outcome.report, "\(String(describing: outcome.failure))")
        XCTAssertTrue(statuses.all.contains("Getting YouTube support (one-time, about 40 MB)…"), "\(statuses.all)")
        let lookup = try XCTUnwrap(calls.first { $0.contains("--dump-single-json") })
        let denoFolder = dir.appendingPathComponent("Components/deno").path
        XCTAssertTrue(lookup.contains("--js-runtimes deno:\(denoFolder)/deno-"), lookup)

        // Second time: Deno is already there.
        _ = try await run(tool, set: ["quality=audio"])
        XCTAssertEqual(deno.fetches.filter { $0.hasSuffix(".zip") }.count, 1)
    }

    func testOtherSitesDoNotFetchDeno() async throws {
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(title: "Song"), audio: sound)
        let deno = try denoServer()
        let (tool, _) = try await makeTool(with: program, deno: deno)
        let (outcome, _) = try await run(tool, link: "https://vimeo.com/123", set: ["quality=audio"])
        XCTAssertNotNil(outcome.report, "\(String(describing: outcome.failure))")
        XCTAssertTrue(deno.fetches.isEmpty, "\(deno.fetches)")
        XCTAssertFalse(calls.contains { $0.contains("--js-runtimes") })
    }

    func testASiteThatAsksForARuntimeGetsDenoAndATryAgain() async throws {
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(title: "Song"), audio: sound, needsRuntime: true)
        let deno = try denoServer()
        let (tool, _) = try await makeTool(with: program, deno: deno)
        let (outcome, _) = try await run(tool, link: "https://vimeo.com/123", set: ["quality=audio"])
        XCTAssertNotNil(outcome.report, "\(String(describing: outcome.failure))")
        let lookups = calls.filter { $0.contains("--dump-single-json") }
        XCTAssertEqual(lookups.count, 2)
        XCTAssertFalse(lookups[0].contains("--js-runtimes"))
        XCTAssertTrue(lookups[1].contains("--js-runtimes deno:"), lookups[1])
        XCTAssertEqual(deno.fetches.filter { $0.hasSuffix(".zip") }.count, 1)
    }

    func testARuntimeAlreadyOnTheMacIsUsedFirst() async throws {
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(title: "Song"), audio: sound)
        let bin = dir.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let node = bin.appendingPathComponent("node")
        try "#!/bin/sh\n".write(to: node, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: node.path)
        let deno = try denoServer()
        let (tool, _) = try await makeTool(with: program, deno: deno, runtimeDirs: [bin.path])
        let (outcome, _) = try await run(tool, set: ["quality=audio"])
        XCTAssertNotNil(outcome.report, "\(String(describing: outcome.failure))")
        XCTAssertTrue(deno.fetches.isEmpty, "\(deno.fetches)")
        XCTAssertTrue(calls.contains { $0.contains("--js-runtimes node:\(node.path)") }, "\(calls)")
    }

    func testYouTubeStillDownloadsWhenDenoCantBeHad() async throws {
        let sound = try soundOnlyM4A()
        let program = try fakeYTDLP(name: "fake", version: "2099.01.01", info: try infoJSON(title: "Song"), audio: sound)
        let deno = try denoServer()
        deno.setOffline(true)
        let (tool, _) = try await makeTool(with: program, deno: deno)
        let (outcome, _) = try await run(tool, set: ["quality=audio"])
        let report = try XCTUnwrap(outcome.report, "\(String(describing: outcome.failure))")
        XCTAssertTrue(report.notes.contains { $0.hasPrefix("Some qualities may be missing") }, "\(report.notes)")
        XCTAssertFalse(calls.contains { $0.contains("--js-runtimes") })
    }

    func testRegisteredWithItsForm() throws {
        let tool = try XCTUnwrap(ToolRegistry.tool(id: "download-video"))
        XCTAssertTrue(tool.descriptor.acceptsLinks)
        XCTAssertTrue(tool.descriptor.savesToDownloads)
        XCTAssertEqual(tool.descriptor.summary, "Save videos from YouTube, X, TikTok and more.")
        XCTAssertEqual(ToolForms.fields(for: "download-video").map(\.key), ["quality", "start", "end", "playlist"])
        XCTAssertEqual(tool.presetNames, ["Best quality", "1080p", "720p", "Audio only (M4A)"])
        XCTAssertTrue(DownloadVideoTool.environment()["PATH"]?.contains("/opt/homebrew/bin") == true)
    }
}
