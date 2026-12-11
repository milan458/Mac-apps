import Foundation
import XCTest
@testable import FitCore

// Batch "files": Zip & Unzip's planning, Find Duplicate Files' grouping and Watched Folders'
// settling, all plain Foundation so they run on Linux too.

final class ArchivePlanTests: XCTestCase {
    func testWhatCountsAsAnArchive() {
        for name in ["a.zip", "B.ZIP", "a.7z", "a.rar", "a.tar", "a.tar.gz", "a.tgz", "notes.txt.gz", "a.zip.001", "a.7z.002",
                     "film.part1.rar", "film.r00", "a.iso"] {
            XCTAssertTrue(ArchivePlan.isArchive(URL(fileURLWithPath: "/x/\(name)")), name)
        }
        for name in ["a.txt", "a.jpg", "movie.mov.001", "a.rtf", "a.r", "zip", "a.zipx"] {
            XCTAssertFalse(ArchivePlan.isArchive(URL(fileURLWithPath: "/x/\(name)")), name)
        }
    }

    func testVolumeNamesAndNumbers() {
        XCTAssertEqual(ArchivePlan.volume(of: "photos.zip"), .init(archiveName: "photos.zip", number: 1, style: .single))
        XCTAssertEqual(ArchivePlan.volume(of: "photos.zip.002"), .init(archiveName: "photos.zip", number: 2, style: .numbered(digits: 3)))
        XCTAssertEqual(ArchivePlan.volume(of: "Film.part03.rar"), .init(archiveName: "Film.rar", number: 3, style: .rarParts(digits: 2)))
        XCTAssertEqual(ArchivePlan.volume(of: "film.rar"), .init(archiveName: "film.rar", number: 1, style: .single))
        XCTAssertEqual(ArchivePlan.volume(of: "film.r00"), .init(archiveName: "film.rar", number: 2, style: .rarOld))
        XCTAssertEqual(ArchivePlan.volume(of: "film.r01")?.number, 3)
        XCTAssertNil(ArchivePlan.volume(of: "notes.txt"))
    }

    func testVolumeFilesStopAtTheFirstGap() {
        let dir = URL(fileURLWithPath: "/v")
        let present: Set<String> = ["/v/a.part1.rar", "/v/a.part2.rar", "/v/a.part3.rar", "/v/a.part5.rar",
                                    "/v/old.rar", "/v/old.r00", "/v/old.r01",
                                    "/v/s.zip.001", "/v/s.zip.002"]
        let exists: (URL) -> Bool = { present.contains($0.path) }
        XCTAssertEqual(ArchivePlan.volumeFiles(for: dir.appendingPathComponent("a.part2.rar"), exists: exists).map(\.lastPathComponent),
                       ["a.part1.rar", "a.part2.rar", "a.part3.rar"])
        XCTAssertEqual(ArchivePlan.volumeFiles(for: dir.appendingPathComponent("old.r01"), exists: exists).map(\.lastPathComponent),
                       ["old.rar", "old.r00", "old.r01"])
        XCTAssertEqual(ArchivePlan.volumeFiles(for: dir.appendingPathComponent("s.zip.002"), exists: exists).map(\.lastPathComponent),
                       ["s.zip.001", "s.zip.002"])
        XCTAssertEqual(ArchivePlan.volumeFiles(for: dir.appendingPathComponent("one.zip"), exists: exists).map(\.lastPathComponent),
                       ["one.zip"])
    }

    func testArchivesGroupParts() {
        let urls = ["a.part2.rar", "a.part1.rar", "b.zip", "s.zip.003", "s.zip.001", "readme.txt", "old.r00"]
            .map { URL(fileURLWithPath: "/d/\($0)") }
        let groups = ArchivePlan.archives(in: urls)
        XCTAssertEqual(groups.map(\.name), ["a.rar", "b.zip", "s.zip", "old.rar"])
        XCTAssertEqual(groups.map(\.first.lastPathComponent), ["a.part1.rar", "b.zip", "s.zip.001", "old.rar"])
    }

    func testUnpackedNames() {
        XCTAssertEqual(ArchivePlan.unpackedName(for: "photos.zip"), "photos")
        XCTAssertEqual(ArchivePlan.unpackedName(for: "src.tar.gz"), "src")
        XCTAssertEqual(ArchivePlan.unpackedName(for: "Src.TAR.XZ"), "Src")
        XCTAssertEqual(ArchivePlan.unpackedName(for: "notes.txt.gz"), "notes.txt")
    }

    func testEntryNamesUseTheCommonFolder() {
        let files = ["/u/Trip/day1/a.jpg", "/u/Trip/b.jpg", "/u/Trip/day2/c d.jpg"].map { URL(fileURLWithPath: $0) }
        let plan = ArchivePlan.entryNames(for: files)
        XCTAssertEqual(plan.root.path, "/u/Trip")
        XCTAssertEqual(plan.names, ["day1/a.jpg", "b.jpg", "day2/c d.jpg"])
        XCTAssertEqual(ArchivePlan.archiveBaseName(for: files, root: plan.root), "Trip")
        XCTAssertEqual(ArchivePlan.archiveBaseName(for: files, root: plan.root, chosen: " Holiday.zip "), "Holiday")

        let one = [URL(fileURLWithPath: "/u/Trip/report.pdf")]
        let single = ArchivePlan.entryNames(for: one)
        XCTAssertEqual(single.names, ["report.pdf"])
        XCTAssertEqual(ArchivePlan.archiveBaseName(for: one, root: single.root), "report")

        let apart = ArchivePlan.entryNames(for: [URL(fileURLWithPath: "/a/x.txt"), URL(fileURLWithPath: "/b/y.txt")])
        XCTAssertEqual(apart.root.path, "/")
        XCTAssertEqual(apart.names, ["a/x.txt", "b/y.txt"])
        XCTAssertEqual(ArchivePlan.archiveBaseName(for: [URL(fileURLWithPath: "/a/x.txt"), URL(fileURLWithPath: "/b/y.txt")],
                                                   root: apart.root), "Archive")
    }

    func testSafeComponentsNeverLeaveTheDestination() {
        XCTAssertEqual(ArchivePlan.safeComponents("a/b.txt"), ["a", "b.txt"])
        XCTAssertEqual(ArchivePlan.safeComponents("/etc/passwd"), ["etc", "passwd"])
        XCTAssertEqual(ArchivePlan.safeComponents("../../x.txt"), ["x.txt"])
        XCTAssertEqual(ArchivePlan.safeComponents("a/./../b"), ["a", "b"])
        XCTAssertEqual(ArchivePlan.safeComponents("win\\path\\f.txt"), ["win", "path", "f.txt"])
        XCTAssertEqual(ArchivePlan.safeComponents("a:b.txt"), ["a-b.txt"])
        XCTAssertNil(ArchivePlan.safeComponents("__MACOSX/a/._b.txt"))
        XCTAssertNil(ArchivePlan.safeComponents("a/._b.txt"))
        XCTAssertNil(ArchivePlan.safeComponents("a/.DS_Store"))
        XCTAssertNil(ArchivePlan.safeComponents("../.."))
        XCTAssertNil(ArchivePlan.safeComponents(""))
    }

    func testLinksMustStayInside() {
        XCTAssertTrue(ArchivePlan.linkStaysInside(entry: ["a", "link"], target: "file.txt"))
        XCTAssertTrue(ArchivePlan.linkStaysInside(entry: ["a", "link"], target: "../b/file.txt"))
        XCTAssertTrue(ArchivePlan.linkStaysInside(entry: ["a", "b", "link"], target: "./../../c"))
        XCTAssertFalse(ArchivePlan.linkStaysInside(entry: ["link"], target: "../outside"))
        XCTAssertFalse(ArchivePlan.linkStaysInside(entry: ["a", "link"], target: "../../outside"))
        XCTAssertFalse(ArchivePlan.linkStaysInside(entry: ["a", "link"], target: "/etc/passwd"))
        XCTAssertFalse(ArchivePlan.linkStaysInside(entry: ["a", "link"], target: ""))
        // ".." after a name climbs from wherever that name leads, which another link could move.
        XCTAssertFalse(ArchivePlan.linkStaysInside(entry: ["a", "b", "link"], target: "other/../x"))
    }

    func testCountText() {
        XCTAssertEqual(ArchivePlan.countText(files: 1, folders: 0), "1 file")
        XCTAssertEqual(ArchivePlan.countText(files: 3, folders: 2), "3 files, 2 folders")
    }

    func testSizeOfAFolderCountsItsFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fc-size-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data(count: 100).write(to: dir.appendingPathComponent("a.bin"))
        try Data(count: 50).write(to: dir.appendingPathComponent("sub/b.bin"))
        XCTAssertEqual(ByteSize.ofItem(dir), 150)
        XCTAssertEqual(ByteSize.ofItem(dir.appendingPathComponent("a.bin")), 100)
    }
}

final class DuplicateFinderTests: XCTestCase {
    func file(_ path: String, _ size: Int64, day: Double, id: String? = nil) -> DuplicateFinder.File {
        DuplicateFinder.File(url: URL(fileURLWithPath: path), size: size, date: Date(timeIntervalSince1970: day * 86_400), identity: id)
    }

    func testGroupsOnlyIdenticalContentsAndHashesAsLittleAsPossible() throws {
        // Contents stand in as "hashes": same text, same file.
        let contents: [String: String] = [
            "/p/a.jpg": "AAAA", "/p/sub/a copy.jpg": "AAAA", "/p/a (1).jpg": "AAAA",
            "/p/b.txt": "BBBB", // same size as the a's, different contents
            "/p/c.mov": "CCCCCCCC", "/p/old/c.mov": "CCCCCCCC",
            "/p/near.bin": "AAAB", // same start as a's but a different end
            "/p/lonely.pdf": "123",
            "/p/empty1": "", "/p/empty2": "",
        ]
        let files = [
            file("/p/a.jpg", 4, day: 3), file("/p/sub/a copy.jpg", 4, day: 1), file("/p/a (1).jpg", 4, day: 2),
            file("/p/b.txt", 4, day: 1), file("/p/c.mov", 8, day: 5), file("/p/old/c.mov", 8, day: 4),
            file("/p/near.bin", 4, day: 9), file("/p/lonely.pdf", 3, day: 1),
            file("/p/empty1", 0, day: 1), file("/p/empty2", 0, day: 1),
        ]
        var partialCalls: [String] = []
        var fullCalls: [String] = []
        let groups = try DuplicateFinder.groups(files, keep: .oldest, partialHash: { url in
            partialCalls.append(url.path)
            let c = contents[url.path]!
            return String(c.prefix(2)) // start only: a's, b's and near.bin differ by start or not
        }, fullHash: { url in
            fullCalls.append(url.path)
            return contents[url.path]!
        })

        XCTAssertEqual(groups.count, 2)
        // Biggest waste first: c.mov (8 bytes wasted) before the a's (2 × 4 = 8, ties by path).
        let a = try XCTUnwrap(groups.first { $0.size == 4 })
        XCTAssertEqual(a.kept.url.path, "/p/sub/a copy.jpg", "oldest stays")
        XCTAssertEqual(Set(a.extras.map(\.url.path)), ["/p/a.jpg", "/p/a (1).jpg"])
        XCTAssertEqual(a.wasted, 8)
        let c = try XCTUnwrap(groups.first { $0.size == 8 })
        XCTAssertEqual(c.kept.url.path, "/p/old/c.mov")
        XCTAssertFalse(partialCalls.contains("/p/lonely.pdf"), "a file with a unique size is never read")
        XCTAssertFalse(partialCalls.contains("/p/empty1"), "empty files are left out")
        XCTAssertFalse(fullCalls.contains("/p/b.txt"), "a different start rules it out before the full hash")
        XCTAssertTrue(fullCalls.contains("/p/near.bin"), "same start: needs the full hash")
        XCTAssertEqual(DuplicateFinder.headline(groups), "2 sets of duplicates: 3 extra copies taking 16 bytes")
    }

    func testHardLinksAndRepeatsAreNotDuplicates() throws {
        let links = [file("/p/a", 10, day: 1, id: "1:5"), file("/p/hardlink", 10, day: 1, id: "1:5")]
        XCTAssertTrue(try DuplicateFinder.groups(links, partialHash: { _ in "x" }, fullHash: { _ in "x" }).isEmpty)
        let repeated = [file("/p/a", 10, day: 1), file("/p/./a", 10, day: 1)]
        XCTAssertTrue(try DuplicateFinder.groups(repeated, partialHash: { _ in "x" }, fullHash: { _ in "x" }).isEmpty)
        let real = [file("/p/a", 10, day: 1, id: "1:5"), file("/p/b", 10, day: 2, id: "1:6")]
        XCTAssertEqual(try DuplicateFinder.groups(real, partialHash: { _ in "x" }, fullHash: { _ in "x" }).count, 1)
    }

    func testKeepRules() {
        let set = [file("/p/Photo copy.jpg", 1, day: 1), file("/p/Photo.jpg", 1, day: 2), file("/p/deep/Photo.jpg", 1, day: 3)]
        XCTAssertEqual(DuplicateFinder.order(set, keep: .oldest)[0].url.path, "/p/Photo copy.jpg")
        XCTAssertEqual(DuplicateFinder.order(set, keep: .newest)[0].url.path, "/p/deep/Photo.jpg")
        XCTAssertEqual(DuplicateFinder.order(set, keep: .shortestName)[0].url.path, "/p/Photo.jpg")
        // Same order whatever order they came in.
        XCTAssertEqual(DuplicateFinder.order(set.reversed(), keep: .shortestName).map(\.url), DuplicateFinder.order(set, keep: .shortestName).map(\.url))
    }

    func testReportLines() {
        let g = DuplicateFinder.Group(files: [file("/r/keep.txt", 2048, day: 1), file("/r/sub/x.txt", 2048, day: 2), file("/r/y.txt", 2048, day: 3)])
        let preview = DuplicateFinder.report([g], root: URL(fileURLWithPath: "/r"), moved: [], failed: [:], previewOnly: true)
        XCTAssertTrue(preview.contains("Keep: keep.txt"), preview)
        XCTAssertTrue(preview.contains("Would move to the Trash: sub/x.txt"), preview)
        let done = DuplicateFinder.report([g], root: nil, moved: [URL(fileURLWithPath: "/r/sub/x.txt")],
                                          failed: [URL(fileURLWithPath: "/r/y.txt"): "it's locked"], previewOnly: false)
        XCTAssertTrue(done.contains("Moved to the Trash: /r/sub/x.txt"), done)
        XCTAssertTrue(done.contains("Not moved (it's locked): /r/y.txt"), done)
    }

    func testSimilarGroupsChainNearMatches() {
        // 0~1 and 1~2 are close (a chain), 3 is alone, 4~5 close.
        let d: [[Float]] = [
            [0, 0.2, 0.6, 0.9, 0.9, 0.9],
            [0.2, 0, 0.3, 0.9, 0.9, 0.9],
            [0.6, 0.3, 0, 0.9, 0.9, 0.9],
            [0.9, 0.9, 0.9, 0, 0.9, 0.9],
            [0.9, 0.9, 0.9, 0.9, 0, 0.1],
            [0.9, 0.9, 0.9, 0.9, 0.1, 0],
        ]
        var pairs = 0
        let groups = DuplicateFinder.similarGroups(count: 6, threshold: 0.35) { i, j -> Float? in
            XCTAssertLessThan(i, j)
            pairs += 1
            return d[i][j]
        }
        XCTAssertEqual(groups, [[0, 1, 2], [4, 5]])
        XCTAssertEqual(pairs, 15)
        XCTAssertEqual(DuplicateFinder.similarGroups(count: 3, threshold: 0.35) { _, _ in nil }, [])
        XCTAssertEqual(DuplicateFinder.similarGroups(count: 0, threshold: 0.35) { _, _ in 0 }, [])
    }
}

final class FolderWatchStateTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func stamp(_ size: Int64, id: String, added: Double? = nil, modified: Double = 0) -> FolderWatchState.Stamp {
        FolderWatchState.Stamp(size: size, modified: t0.addingTimeInterval(modified), identity: id,
                               added: added.map { t0.addingTimeInterval($0) })
    }

    func testFilesRunOnceAfterTheySettle() {
        var state = FolderWatchState(settle: 2)
        let since = t0.addingTimeInterval(10)
        // Already there when watching began: left alone.
        XCTAssertEqual(state.update(["old.png": stamp(5, id: "1", added: 0)], now: t0.addingTimeInterval(20), since: since), [])
        XCTAssertFalse(state.isWaiting)

        // A new file still growing.
        var files = ["old.png": stamp(5, id: "1", added: 0), "new.png": stamp(100, id: "2", added: 21, modified: 21)]
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(21), since: since), [])
        XCTAssertTrue(state.isWaiting)
        files["new.png"] = stamp(200, id: "2", added: 21, modified: 22)
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(22), since: since), [], "changed, so the wait starts again")
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(23), since: since), [], "only 1 s unchanged")
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(24.5), since: since), ["new.png"])
        XCTAssertFalse(state.isWaiting)
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(30), since: since), [], "never twice")

        // Renamed in place (same inode): still handled.
        files["renamed.png"] = files.removeValue(forKey: "new.png")
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(31), since: since), [])
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(40), since: since), [])
    }

    func testFilesAddedWhileClosedRunOnTheFirstLook() {
        var state = FolderWatchState(settle: 2)
        let since = t0
        let files = ["before.jpg": stamp(1, id: "a", added: -50), "while-closed.jpg": stamp(1, id: "b", added: 30)]
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(100), since: since), [])
        XCTAssertEqual(state.update(files, now: t0.addingTimeInterval(103), since: since), ["while-closed.jpg"])
    }

    func testFilesThatGoAwayAreForgotten() {
        var state = FolderWatchState(settle: 2)
        XCTAssertEqual(state.update([:], now: t0, since: t0), [])
        XCTAssertEqual(state.update(["x.pdf": stamp(1, id: "x", added: 1)], now: t0.addingTimeInterval(1), since: t0), [])
        XCTAssertTrue(state.isWaiting)
        XCTAssertEqual(state.update([:], now: t0.addingTimeInterval(2), since: t0), [])
        XCTAssertFalse(state.isWaiting)
        state.markHandled(["y"])
        XCTAssertEqual(state.update(["y.pdf": stamp(1, id: "y", added: 5)], now: t0.addingTimeInterval(5), since: t0), [])
        XCTAssertFalse(state.isWaiting, "handled files aren't waited on")
    }

    func testCandidates() {
        XCTAssertTrue(FolderWatchState.isCandidate(name: "IMG_0001.HEIC"))
        XCTAssertFalse(FolderWatchState.isCandidate(name: ".DS_Store"))
        XCTAssertFalse(FolderWatchState.isCandidate(name: "film.mp4.download"))
        XCTAssertFalse(FolderWatchState.isCandidate(name: "big.iso.crdownload"))
        XCTAssertFalse(FolderWatchState.isCandidate(name: "~$Report.docx"))
    }

    func testWatchedFolderRoundTripsAndDefaultsItsResultsFolder() throws {
        let folder = WatchedFolder(path: "/Users/me/Inbox", toolID: "compress-images", options: Data("{\"level\":\"strong\"}".utf8),
                                   presetName: "Strong", since: t0)
        XCTAssertEqual(folder.resultsURL.path, "/Users/me/Inbox/FileCaddy")
        let back = try JSONDecoder().decode(WatchedFolder.self, from: JSONEncoder().encode(folder))
        XCTAssertEqual(back, folder)
    }
}
