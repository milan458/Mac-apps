import CryptoKit
import CoreGraphics
import Foundation
import FitCore
import FitTools
import ImageIO
import XCTest

/// Launch batch E (Files): Batch Rename, File Checksums, Split & Join Files, Fix File & Photo
/// Dates, Organize Files into Folders and Merge CSV Files, run through the real job pipeline.
final class FileToolsTests: XCTestCase {
    var inDir: URL!
    var outDir: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        inDir = try Fixtures.folder()
        outDir = try Fixtures.folder()
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: inDir)
        try? fm.removeItem(at: outDir)
    }

    @discardableResult
    func write(_ name: String, _ text: String, in dir: URL? = nil) throws -> URL {
        let url = (dir ?? inDir).appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }

    func listing(_ dir: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    func data(bytes: Int, seed: UInt8 = 7) -> Data {
        var d = Data(count: bytes)
        d.withUnsafeMutableBytes { raw in
            var x = UInt32(seed)
            for i in 0..<bytes {
                x = x &* 1_103_515_245 &+ 12_345
                raw[i] = UInt8(truncatingIfNeeded: x >> 16)
            }
        }
        return d
    }

    // MARK: Batch Rename

    func testBatchRenameRenamesInPlaceInOrder() async throws {
        for n in ["b.txt", "a.txt", "c.txt"] { try write(n, n) }
        let files = ["b.txt", "a.txt", "c.txt"].map { inDir.appendingPathComponent($0) }
        let out = try await runTool("batch-rename", files, into: outDir, set: ["template=Trip {n:2}", "caseStyle=kebab"])
        XCTAssertEqual(out.count, 1, "all files run as one item")
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertTrue(r.saved.isEmpty, "renames in place, saves nothing new")
        XCTAssertEqual(listing(inDir), ["trip-01.txt", "trip-02.txt", "trip-03.txt"])
        XCTAssertEqual(read(inDir.appendingPathComponent("trip-01.txt")), "a.txt")
        XCTAssertEqual(read(inDir.appendingPathComponent("trip-03.txt")), "c.txt")
        XCTAssertTrue(r.text?.contains("a.txt → trip-01.txt") ?? false, r.text ?? "")
        XCTAssertTrue(listing(outDir).isEmpty)
    }

    func testBatchRenameRefusesCollisionsAndChangesNothing() async throws {
        let a = try write("a.txt", "A")
        let b = try write("b.txt", "B")
        try write("taken.txt", "keep me")

        let clash = try await runTool("batch-rename", [a], into: outDir, set: ["template=taken"])
        XCTAssertTrue(clash[0].isFailed, "\(clash[0])")
        XCTAssertEqual(read(inDir.appendingPathComponent("taken.txt")), "keep me")

        let same = try await runTool("batch-rename", [a, b], into: outDir, set: ["template=same"])
        XCTAssertTrue(same[0].isFailed, "\(same[0])")
        XCTAssertTrue(same[0].failure?.message.contains("Nothing was renamed") ?? false)

        let invalid = try await runTool("batch-rename", [a], into: outDir, set: ["template=a/b"])
        XCTAssertTrue(invalid[0].isFailed)

        XCTAssertEqual(listing(inDir), ["a.txt", "b.txt", "taken.txt"])
        XCTAssertEqual(read(a), "A")
        XCTAssertEqual(read(b), "B")
    }

    func testBatchRenameSwapAndPreview() async throws {
        let one = try write("1.txt", "one")
        let two = try write("2.txt", "two")
        let preview = try await runTool("batch-rename", [one, two], into: outDir,
                                        set: ["template={n}", "sortBy=name", "startNumber=2", "numberStep=-1", "previewOnly=true"])
        let p = try XCTUnwrap(preview[0].report, "\(preview[0])")
        XCTAssertTrue(p.text?.contains("Would rename 2 files") ?? false, p.text ?? "")
        XCTAssertEqual(read(one), "one")

        // 1 → 2 and 2 → 1: a swap, done through temporary names.
        let swap = try await runTool("batch-rename", [one, two], into: outDir, set: ["template={n}", "startNumber=2", "numberStep=-1"])
        XCTAssertNotNil(swap[0].report, "\(swap[0])")
        XCTAssertEqual(read(inDir.appendingPathComponent("2.txt")), "one")
        XCTAssertEqual(read(inDir.appendingPathComponent("1.txt")), "two")
        XCTAssertEqual(listing(inDir), ["1.txt", "2.txt"])
    }

    // MARK: File Checksums

    let abcSHA256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    let abcSHA1 = "a9993e364706816aba3e25717850c26c9cd0d89d"
    let abcMD5 = "900150983cd24fb0d6963f7d28e17f72"

    func testChecksumsKnownValuesAndChecksumFile() async throws {
        let file = try write("abc.txt", "abc")
        let one = try await runTool("file-checksums", [file], into: outDir)
        let r = try XCTUnwrap(one[0].report, "\(one[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["abc.txt.sha256"])
        XCTAssertEqual(read(r.saved[0]), "\(abcSHA256)  abc.txt\n")
        XCTAssertTrue(r.text?.contains("SHA-256: \(abcSHA256)") ?? false)

        let all = try await runTool("file-checksums", [file], into: outDir, preset: "MD5, SHA-1 and SHA-256")
        let a = try XCTUnwrap(all[0].report, "\(all[0])")
        XCTAssertEqual(a.saved.map(\.lastPathComponent), ["abc.txt-checksums.txt"])
        XCTAssertEqual(read(a.saved[0]), "MD5 (abc.txt) = \(abcMD5)\nSHA1 (abc.txt) = \(abcSHA1)\nSHA256 (abc.txt) = \(abcSHA256)\n")
        XCTAssertEqual(read(file), "abc")
    }

    func testChecksumsCompareMatchAndMismatch() async throws {
        let file = try write("abc.txt", "abc")
        let match = try await runTool("file-checksums", [file], into: outDir,
                                      set: ["compareWith=SHA-256: \(abcSHA256.uppercased())", "saveChecksumFile=false"])
        let m = try XCTUnwrap(match[0].report, "\(match[0])")
        XCTAssertTrue(m.notes.contains("Matches the expected SHA-256."), "\(m.notes)")
        XCTAssertTrue(m.saved.isEmpty)

        // An MD5 is checked even when only SHA-256 is ticked.
        let md5 = try await runTool("file-checksums", [file], into: outDir, set: ["compareWith=\(abcMD5)", "saveChecksumFile=false"])
        XCTAssertTrue(md5[0].report?.notes.contains("Matches the expected MD5.") ?? false, "\(md5[0])")

        let wrong = String(repeating: "0", count: 64)
        let mismatch = try await runTool("file-checksums", [file], into: outDir, set: ["compareWith=\(wrong)"])
        let f = try XCTUnwrap(mismatch[0].failure, "\(mismatch[0])")
        XCTAssertTrue(f.message.contains("doesn't match"), f.message)
        XCTAssertTrue(f.suggestion?.contains(abcSHA256) ?? false)
        XCTAssertTrue(listing(outDir).isEmpty, "nothing saved for a mismatch")

        let garbage = try await runTool("file-checksums", [file], into: outDir, set: ["compareWith=hello"])
        XCTAssertTrue(garbage[0].isFailed)
    }

    func testChecksumsStreamBigFiles() async throws {
        let bytes = data(bytes: 9 * 1024 * 1024 + 123)
        let file = inDir.appendingPathComponent("big.bin")
        try bytes.write(to: file)
        let out = try await runTool("file-checksums", [file], into: outDir, set: ["md5=true", "saveChecksumFile=false"])
        let text = try XCTUnwrap(out[0].report?.text, "\(out[0])")
        let sha = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let md5 = Insecure.MD5.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        XCTAssertTrue(text.contains("SHA-256: \(sha)"), text)
        XCTAssertTrue(text.contains("MD5: \(md5)"), text)
    }

    // MARK: Split & Join

    func testSplitThenJoinRebuildsTheOriginal() async throws {
        let original = data(bytes: 2_500_000)
        let file = inDir.appendingPathComponent("data.bin")
        try original.write(to: file)

        let split = try await runTool("split-join-files", [file], into: outDir, set: ["partSize=1MB"])
        let s = try XCTUnwrap(split[0].report, "\(split[0])")
        XCTAssertEqual(s.saved.map(\.lastPathComponent), ["data.bin.001", "data.bin.002", "data.bin.003", "data.bin.sha256"])
        XCTAssertEqual(s.saved.prefix(3).map { ByteSize.of($0) }, [1_000_000, 1_000_000, 500_000])
        XCTAssertEqual(try Data(contentsOf: file), original, "the original is untouched")

        // Join from the whole folder of parts (the checksum file is used, not joined).
        let joinDir = try Fixtures.folder()
        defer { try? fm.removeItem(at: joinDir) }
        let join = try await runTool("split-join-files", s.saved, into: joinDir)
        let j = try XCTUnwrap(join[0].report, "\(join[0])")
        XCTAssertEqual(j.saved.map(\.lastPathComponent), ["data.bin"])
        XCTAssertEqual(try Data(contentsOf: j.saved[0]), original)
        XCTAssertTrue(j.notes.joined().contains("match the original"), "\(j.notes)")

        // Just part 002 is enough: the rest are found next to it.
        let joinDir2 = try Fixtures.folder()
        defer { try? fm.removeItem(at: joinDir2) }
        let one = try await runTool("split-join-files", [s.saved[1]], into: joinDir2, set: ["mode=join"])
        XCTAssertEqual(try one[0].report.map { try Data(contentsOf: $0.saved[0]) }, original)
    }

    func testJoinRefusesDamagedOrMissingParts() async throws {
        let file = inDir.appendingPathComponent("data.bin")
        try data(bytes: 2_500_000).write(to: file)
        let split = try await runTool("split-join-files", [file], into: outDir, set: ["partSize=1MB"])
        let parts = try XCTUnwrap(split[0].report?.saved, "\(split[0])")

        // Flip one byte in part 2.
        var part2 = try Data(contentsOf: parts[1])
        part2[10] ^= 0xFF
        try part2.write(to: parts[1])
        let joinDir = try Fixtures.folder()
        defer { try? fm.removeItem(at: joinDir) }
        let damaged = try await runTool("split-join-files", [parts[0]], into: joinDir)
        XCTAssertTrue(damaged[0].failure?.message.contains("doesn't match the checksum") ?? false, "\(damaged[0])")
        XCTAssertTrue(listing(joinDir).isEmpty)

        // Remove the last part.
        try fm.removeItem(at: parts[2])
        let missing = try await runTool("split-join-files", [parts[0]], into: joinDir)
        XCTAssertTrue(missing[0].failure?.message.contains("split into 3") ?? false, "\(missing[0])")
        XCTAssertTrue(listing(joinDir).isEmpty)
    }

    func testSplitSkipsSmallFilesAndJoinRejectsNonParts() async throws {
        let small = try write("note.txt", "tiny")
        let split = try await runTool("split-join-files", [small], into: outDir)
        XCTAssertTrue(split[0].isSkipped, "\(split[0])")
        let join = try await runTool("split-join-files", [small], into: outDir, set: ["mode=join"])
        XCTAssertTrue(join[0].isFailed, "\(join[0])")
        XCTAssertTrue(listing(outDir).isEmpty)
    }

    // MARK: Fix File & Photo Dates

    func local(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    func dates(_ url: URL) -> (Date?, Date?) {
        let a = try? fm.attributesOfItem(atPath: url.path)
        return (a?[.creationDate] as? Date, a?[.modificationDate] as? Date)
    }

    func testFixDatesFromPhotoDateTaken() async throws {
        let photo = try Fixtures.image(in: inDir, name: "photo.jpg", width: 200, height: 150) // taken 2024:07:14 10:30:00
        let out = try await runTool("fix-file-dates", [photo], into: outDir)
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        let want = local(2024, 7, 14, 10, 30, 0)
        let (created, modified) = dates(photo)
        XCTAssertEqual(modified?.timeIntervalSince1970 ?? 0, want.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(created?.timeIntervalSince1970 ?? 0, want.timeIntervalSince1970, accuracy: 1)
        XCTAssertTrue(r.text?.contains("→") ?? false)
        XCTAssertTrue(r.saved.isEmpty)

        let again = try await runTool("fix-file-dates", [photo], into: outDir)
        XCTAssertTrue(again[0].isSkipped, "already right: \(again[0])")
    }

    func testFixDatesFromNamePreviewAndChosen() async throws {
        let file = try write("IMG_20240512_143015.txt", "x")
        let before = dates(file).1

        let preview = try await runTool("fix-file-dates", [file], into: outDir, set: ["previewOnly=true"])
        XCTAssertNotNil(preview[0].report, "\(preview[0])")
        XCTAssertEqual(dates(file).1, before, "preview changes nothing")

        let out = try await runTool("fix-file-dates", [file], into: outDir)
        XCTAssertNotNil(out[0].report, "\(out[0])")
        XCTAssertEqual(dates(file).1?.timeIntervalSince1970 ?? 0, local(2024, 5, 12, 14, 30, 15).timeIntervalSince1970, accuracy: 1)

        let chosen = try await runTool("fix-file-dates", [file], into: outDir,
                                       set: ["source=chosen", "chosenDate=2020-01-02 03:04", "setCreated=false"])
        XCTAssertNotNil(chosen[0].report, "\(chosen[0])")
        XCTAssertEqual(dates(file).1?.timeIntervalSince1970 ?? 0, local(2020, 1, 2, 3, 4, 0).timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(read(file), "x", "contents untouched")

        let none = try await runTool("fix-file-dates", [try write("notes.txt", "n")], into: outDir)
        XCTAssertTrue(none[0].isSkipped, "\(none[0])")
        let bad = try await runTool("fix-file-dates", [file], into: outDir, set: ["source=chosen", "chosenDate=soon"])
        XCTAssertTrue(bad[0].isFailed)
    }

    func testFixDatesAddsDateTakenInsideACopyOnly() async throws {
        // A JPEG with no EXIF date, named the way WhatsApp names photos.
        let url = inDir.appendingPathComponent("IMG-20240512-WA0001.jpg")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, Fixtures.cgImage(width: 160, height: 120), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        XCTAssertNil(ImageIOSupport.captureDate(url))
        let originalBytes = try Data(contentsOf: url)

        let out = try await runTool("fix-file-dates", [url], into: outDir, preset: "Messaged photos")
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["IMG-20240512-WA0001-dated.jpg"])
        let taken = try XCTUnwrap(ImageIOSupport.captureDate(r.saved[0]))
        XCTAssertEqual(taken.timeIntervalSince1970, local(2024, 5, 12, 12, 0, 0).timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(ImageIOSupport.pixelSize(r.saved[0])?.width, 160)
        XCTAssertEqual(try Data(contentsOf: url), originalBytes, "the original image isn't rewritten")
        XCTAssertNil(ImageIOSupport.captureDate(url))
    }

    // MARK: Organize Files into Folders

    func testOrganizeByKindNeverOverwrites() async throws {
        let photo = try Fixtures.image(in: inDir, name: "a.jpg", width: 120, height: 90)
        let pdf = try Fixtures.pdf(in: inDir, name: "b.pdf", pages: 1)
        let zip = try write("c.zip", "zip")
        let other = try write("d.xyz", "xyz")
        try write("Images/a.jpg", "older photo")
        let inputs = [photo, pdf, zip, other]

        let preview = try await runTool("organize-files", inputs, into: outDir, set: ["previewOnly=true"])
        XCTAssertTrue(preview[0].report?.text?.contains("Would move 4 files") ?? false, "\(preview[0])")
        XCTAssertTrue(fm.fileExists(atPath: photo.path))

        let out = try await runTool("organize-files", inputs, into: outDir)
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertTrue(r.text?.contains("a.jpg → Images/a 2.jpg") ?? false, r.text ?? "")
        XCTAssertEqual(read(inDir.appendingPathComponent("Images/a.jpg")), "older photo")
        XCTAssertNotNil(ImageIOSupport.pixelSize(inDir.appendingPathComponent("Images/a 2.jpg")))
        XCTAssertTrue(fm.fileExists(atPath: inDir.appendingPathComponent("Documents/b.pdf").path))
        XCTAssertEqual(read(inDir.appendingPathComponent("Archives/c.zip")), "zip")
        XCTAssertEqual(read(inDir.appendingPathComponent("Other/d.xyz")), "xyz")
        XCTAssertEqual(listing(inDir), ["Archives", "Documents", "Images", "Other"])
        XCTAssertTrue(listing(outDir).isEmpty)

        // A second run over everything finds it all in place.
        let all = ["Images/a.jpg", "Images/a 2.jpg", "Documents/b.pdf", "Archives/c.zip", "Other/d.xyz"].map { inDir.appendingPathComponent($0) }
        let again = try await runTool("organize-files", all, into: outDir)
        XCTAssertTrue(again[0].isSkipped, "\(again[0])")
    }

    func testOrganizeByDateTaken() async throws {
        let photo = try Fixtures.image(in: inDir, name: "photo.jpg", width: 120, height: 90) // taken July 2024
        let out = try await runTool("organize-files", [photo], into: outDir, preset: "By year and month")
        XCTAssertNotNil(out[0].report, "\(out[0])")
        XCTAssertTrue(fm.fileExists(atPath: inDir.appendingPathComponent("2024/07/photo.jpg").path))
    }

    // MARK: Merge CSV Files

    func testMergeCSVLinesUpColumns() async throws {
        let a = try write("a.csv", "Name,Email\r\nAnn,ann@x.com\r\n")
        let b = inDir.appendingPathComponent("b.csv")
        try (Data([0xEF, 0xBB, 0xBF]) + Data("email;name;Phone\nbob@x.com;Bob;123\n".utf8)).write(to: b)
        let c = try write("c.csv", "name,notes\n\"Cy\",\"two\nlines, with comma\"\n")
        let out = try await runTool("merge-csv", [a, b, c], into: outDir, preset: "With file names")
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["Merged.csv"])
        let text = try XCTUnwrap(read(r.saved[0]))
        let table = CSV.parse(text)
        XCTAssertEqual(table.header, ["Source file", "Name", "Email", "Phone", "notes"])
        XCTAssertEqual(table.rows, [
            ["a.csv", "Ann", "ann@x.com", "", ""],
            ["b.csv", "Bob", "bob@x.com", "123", ""],
            ["c.csv", "Cy", "", "", "two\nlines, with comma"],
        ])
        XCTAssertTrue(r.notes.first?.contains("3 rows") ?? false, "\(r.notes)")
    }

    func testMergeCSVRejectsOtherFilesAndNeedsTwo() async throws {
        let a = try write("a.csv", "x\n1\n")
        let t = try write("t.txt", "x\n2\n")
        let wrong = try await runTool("merge-csv", [a, t], into: outDir)
        XCTAssertTrue(wrong[0].failure?.message.contains("only takes .csv and .tsv") ?? false, "\(wrong[0])")
        let one = try await runTool("merge-csv", [a], into: outDir)
        XCTAssertTrue(one[0].isSkipped)

        let tsv = try write("b.tsv", "x\ty\n3\t4\n")
        let out = try await runTool("merge-csv", [a, tsv], into: outDir, preset: "Tab separated")
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.first?.pathExtension, "tsv")
        XCTAssertEqual(read(r.saved[0]), "x\ty\r\n1\t\r\n3\t4\r\n")
    }
}
