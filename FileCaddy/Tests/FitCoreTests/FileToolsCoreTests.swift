import Foundation
import XCTest
@testable import FitCore

// Launch batch E (Files): the plain-Foundation parts, tested on Linux too.

final class CSVTests: XCTestCase {
    func testQuotedFieldsLineBreaksAndDoubledQuotes() {
        let text = "name,note,amount\r\n\"Smith, Jo\",\"said \"\"hi\"\"\nthen left\",3\r\n\r\nAnn,,4\n"
        let t = CSV.parse(text)
        XCTAssertEqual(t.delimiter, ",")
        XCTAssertEqual(t.header, ["name", "note", "amount"])
        XCTAssertEqual(t.rows, [["Smith, Jo", "said \"hi\"\nthen left", "3"], ["Ann", "", "4"]])
    }

    func testNoTrailingNewlineAndEmptyLastField() {
        XCTAssertEqual(CSV.parse("a,b\n1,").rows, [["1", ""]])
        XCTAssertEqual(CSV.parse("a,b\n1,\"\"").rows, [["1", ""]])
    }

    func testDetectsDelimiters() {
        XCTAssertEqual(CSV.detectDelimiter("a;b;c\n1,5;2;3\n"), ";")
        XCTAssertEqual(CSV.detectDelimiter("a\tb\n1\t2\n"), "\t")
        XCTAssertEqual(CSV.detectDelimiter("a,b\n1,2\n"), ",")
        XCTAssertEqual(CSV.detectDelimiter("\"x;y\",b\n1,2\n"), ",")
        XCTAssertEqual(CSV.detectDelimiter("single\n1\n", fallback: "\t"), "\t")
    }

    func testDecodesBOMAndWindowsText() throws {
        let withBOM = Data([0xEF, 0xBB, 0xBF]) + Data("id,name\n1,Zoë\n".utf8)
        let d = try XCTUnwrap(CSV.decode(withBOM))
        XCTAssertTrue(d.hadBOM)
        XCTAssertEqual(CSV.parse(d.text).header, ["id", "name"])
        XCTAssertEqual(CSV.parse(d.text).rows, [["1", "Zoë"]])

        let windows = Data([0x69, 0x64, 0x0A, 0x5A, 0x6F, 0xEB, 0x0A]) // "id\nZoë\n" in Windows Latin 1
        let w = try XCTUnwrap(CSV.decode(windows))
        XCTAssertFalse(w.hadBOM)
        XCTAssertEqual(w.text, "id\nZoë\n")
    }

    func testFormatQuotesOnlyWhenNeededAndRoundTrips() {
        let rows = [["a", "b,c", "say \"x\"", "line\nbreak", " pad", ""]]
        XCTAssertEqual(CSV.format(rows, lineEnding: "\n"), "a,\"b,c\",\"say \"\"x\"\"\",\"line\nbreak\",\" pad\",\n")
        let table = [["h1", "h2"], ["x;y", "1\r\n2"], ["\"q\"", ""]]
        for d in CSV.delimiters {
            let again = CSV.parse(CSV.format(table, delimiter: d), delimiter: d)
            XCTAssertEqual([again.header] + again.rows, table, "delimiter \(d)")
        }
    }

    func testMergeLinesColumnsUpByName() {
        let a = CSV.Table(header: ["Name", "Email"], rows: [["Ann", "ann@x.com"]])
        let b = CSV.Table(header: ["email", " NAME ", "Phone"], rows: [["bob@x.com", "Bob", "123"], ["cy@x.com", "Cy"]])
        let m = CSVMerge.merge([.init(name: "a.csv", table: a), .init(name: "b.csv", table: b)], addSourceColumn: true)
        XCTAssertEqual(m.header, ["Source file", "Name", "Email", "Phone"])
        XCTAssertEqual(m.rows, [["a.csv", "Ann", "ann@x.com", ""],
                                ["b.csv", "Bob", "bob@x.com", "123"],
                                ["b.csv", "Cy", "cy@x.com", ""]])
        XCTAssertEqual(m.missing.map { $0.column }, ["Phone"])
        XCTAssertEqual(m.missing.map { $0.files }, [1])
        XCTAssertTrue(m.unmatchedFiles.isEmpty)
    }

    func testLooseMatchingJoinsSpellingsExactKeepsThemApart() {
        let a = CSV.Table(header: ["First Name"], rows: [["Ann"]])
        let b = CSV.Table(header: ["first_name"], rows: [["Bob"]])
        let loose = CSVMerge.merge([.init(name: "a", table: a), .init(name: "b", table: b)])
        XCTAssertEqual(loose.header, ["First Name"])
        XCTAssertEqual(loose.rows, [["Ann"], ["Bob"]])
        let exact = CSVMerge.merge([.init(name: "a", table: a), .init(name: "b", table: b)], looseHeaders: false)
        XCTAssertEqual(exact.header, ["First Name", "first_name"])
        XCTAssertEqual(exact.rows, [["Ann", ""], ["", "Bob"]])
        XCTAssertEqual(exact.unmatchedFiles, ["b"])
    }

    func testDuplicateHeadersExtraFieldsAndSourceNameClash() {
        let a = CSV.Table(header: ["Note", "Note", "Source file"], rows: [["x", "y", "z", "extra"]])
        let m = CSVMerge.merge([.init(name: "a.csv", table: a), .init(name: "b.csv", table: CSV.Table(header: ["Note"], rows: [["n"]]))],
                               addSourceColumn: true)
        XCTAssertEqual(m.header, ["Source file 2", "Note", "Note 2", "Source file", "Column 4"])
        XCTAssertEqual(m.rows[0], ["a.csv", "x", "y", "z", "extra"])
        XCTAssertEqual(m.rows[1], ["b.csv", "n", "", "", ""])
    }
}

final class FileNameDateTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!

    func parts(_ date: Date?) -> [Int]? {
        guard let date else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return [c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!]
    }

    func testPhoneCameraAndMessengerNames() {
        let cases: [(String, [Int])] = [
            ("IMG_20240512_143015", [2024, 5, 12, 14, 30, 15]),
            ("VID_20240512_143015", [2024, 5, 12, 14, 30, 15]),
            ("PXL_20240512_143015123", [2024, 5, 12, 14, 30, 15]),
            ("WhatsApp Image 2024-05-12 at 14.30.15", [2024, 5, 12, 14, 30, 15]),
            ("WhatsApp Image 2024-05-12 at 14.30.15 (1)", [2024, 5, 12, 14, 30, 15]),
            ("Screenshot 2024-05-12 at 2.30.15 PM", [2024, 5, 12, 14, 30, 15]),
            ("Screen Shot 2024-05-12 at 12.05.00 AM", [2024, 5, 12, 0, 5, 0]),
            ("2024-05-12 09.08.07", [2024, 5, 12, 9, 8, 7]),
            ("Screenshot_20240512-143015", [2024, 5, 12, 14, 30, 15]),
            ("IMG-20240512-WA0001", [2024, 5, 12, 12, 0, 0]),
            ("Scan 2023_01_05", [2023, 1, 5, 12, 0, 0]),
            ("holiday 2019.08.30", [2019, 8, 30, 12, 0, 0]),
        ]
        for (name, want) in cases {
            XCTAssertEqual(parts(FileNameDate.date(in: name, timeZone: utc)), want, name)
        }
    }

    func testNamesWithoutARealDate() {
        for name in ["IMG_1234", "report-v2", "20241332", "2023-02-30", "1234567892024051299", "2024-05_12", "invoice 12-05-2024"] {
            XCTAssertNil(FileNameDate.date(in: name, timeZone: utc), name)
        }
    }

    func testTypedDates() {
        XCTAssertEqual(parts(FileNameDate.typed("2024-05-12 14:30", timeZone: utc)), [2024, 5, 12, 14, 30, 0])
        XCTAssertEqual(parts(FileNameDate.typed(" 2024-05-12 ", timeZone: utc)), [2024, 5, 12, 12, 0, 0])
        XCTAssertNil(FileNameDate.typed("", timeZone: utc))
        XCTAssertNil(FileNameDate.typed("May 12", timeZone: utc))
        XCTAssertNil(FileNameDate.typed("photo 2024-05-12", timeZone: utc))
    }
}

final class ChecksumsTests: XCTestCase {
    let sha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    let md5 = "900150983cd24fb0d6963f7d28e17f72"

    func testFindsHashesInPastedText() {
        XCTAssertEqual(Checksums.expected(in: "  \(sha.uppercased())  "), [.init(hash: sha)])
        XCTAssertEqual(Checksums.expected(in: "SHA-256: \(sha)"), [.init(hash: sha)])
        XCTAssertEqual(Checksums.expected(in: "\(sha)  movie.mov\n\(md5) *other.zip\n"),
                       [.init(hash: sha, fileName: "movie.mov"), .init(hash: md5, fileName: "other.zip")])
        XCTAssertEqual(Checksums.expected(in: "SHA256 (dir/movie.mov) = \(sha)"), [.init(hash: sha, fileName: "movie.mov")])
        XCTAssertEqual(Checksums.expected(in: "# comment\nnot a hash 1234"), [])
        XCTAssertEqual(Checksums.expected(in: String(repeating: "a", count: 65)), [])
    }

    func testVerdicts() {
        let hashes: [ChecksumAlgorithm: String] = [.sha256: sha, .md5: md5]
        XCTAssertNil(Checksums.verdict(fileName: "abc.txt", hashes: hashes, expected: []))
        XCTAssertEqual(Checksums.verdict(fileName: "abc.txt", hashes: hashes, expected: [.init(hash: sha.uppercased())]), .match(.sha256))
        XCTAssertEqual(Checksums.verdict(fileName: "abc.txt", hashes: hashes, expected: [.init(hash: md5)]), .match(.md5))
        let wrong = String(repeating: "0", count: 64)
        XCTAssertEqual(Checksums.verdict(fileName: "abc.txt", hashes: hashes, expected: [.init(hash: wrong)]),
                       .mismatch(expected: wrong, algorithm: .sha256))
        // A list naming files: only this file's line counts.
        let list = [Checksums.Expected(hash: wrong, fileName: "other.txt"), .init(hash: sha, fileName: "abc.txt")]
        XCTAssertEqual(Checksums.verdict(fileName: "abc.txt", hashes: hashes, expected: list), .match(.sha256))
        XCTAssertEqual(Checksums.verdict(fileName: "new.txt", hashes: hashes, expected: list), .notListed)
    }

    func testChecksumFileContents() {
        XCTAssertEqual(Checksums.fileContents(fileName: "abc.txt", hashes: [.sha256: sha], algorithms: [.sha256]), "\(sha)  abc.txt\n")
        XCTAssertEqual(Checksums.fileContents(fileName: "abc.txt", hashes: [.sha256: sha, .md5: md5], algorithms: [.md5, .sha256]),
                       "MD5 (abc.txt) = \(md5)\nSHA256 (abc.txt) = \(sha)\n")
    }

    func testPartNamesAndManifest() throws {
        XCTAssertEqual(FileParts.parse("movie.mov.003"), FileParts.PartName(base: "movie.mov", number: 3, digits: 3))
        XCTAssertEqual(FileParts.parse("backup.0042")?.digits, 4)
        XCTAssertNil(FileParts.parse("movie.mov"))
        XCTAssertNil(FileParts.parse("photo.12"))
        XCTAssertNil(FileParts.parse(".001"))
        XCTAssertEqual(FileParts.name(base: "x.zip", number: 7, digits: 3), "x.zip.007")
        XCTAssertEqual(FileParts.count(fileSize: 25_000_001, partSize: 25_000_000), 2)
        XCTAssertEqual(FileParts.count(fileSize: 25_000_000, partSize: 25_000_000), 1)
        XCTAssertEqual(FileParts.digits(forCount: 999), 3)
        XCTAssertEqual(FileParts.digits(forCount: 1000), 4)

        let m = FileParts.Manifest(fileName: "movie.mov", bytes: 52_428_800, parts: 3, sha256: sha.uppercased())
        let text = FileParts.manifestText(m)
        XCTAssertEqual(FileParts.parseManifest(text), m)
        XCTAssertTrue(text.contains("\(sha)  movie.mov"))
        let plain = try XCTUnwrap(FileParts.parseManifest("\(sha)  movie.mov\n"))
        XCTAssertEqual(plain.sha256, sha)
        XCTAssertEqual(plain.parts, 0)
    }

    func testSiblingsStopAtTheFirstGap() {
        let dir = URL(fileURLWithPath: "/parts", isDirectory: true)
        let present: Set<String> = ["/parts/a.bin.001", "/parts/a.bin.002", "/parts/a.bin.004"]
        let found = FileParts.siblings(of: "a.bin", digits: 3, in: dir, exists: { present.contains($0.path) })
        XCTAssertEqual(found.map(\.lastPathComponent), ["a.bin.001", "a.bin.002"])
    }
}

final class FileOrganizerTests: XCTestCase {
    var dir: URL!
    let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("organize-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: dir)
    }

    @discardableResult
    func make(_ path: String, _ contents: String? = nil) throws -> URL {
        let url = dir.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((contents ?? path).utf8).write(to: url)
        return url
    }

    func read(_ path: String) -> String? {
        (try? Data(contentsOf: dir.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) }
    }

    func testFolderNames() {
        let names = ["a.jpg", "b.MOV", "c.mp3", "d.pdf", "e.docx", "f.zip", "g.xyz", "h"].map { FileOrganizer.kindFolder(for: URL(fileURLWithPath: "/x/\($0)")) }
        XCTAssertEqual(names, ["Images", "Videos", "Audio", "Documents", "Documents", "Archives", "Other", "Other"])
        XCTAssertEqual(FileOrganizer.extensionFolder(for: URL(fileURLWithPath: "/x/a.jpeg")), "JPEG")
        XCTAssertEqual(FileOrganizer.extensionFolder(for: URL(fileURLWithPath: "/x/README")), "No extension")
        let date = Date(timeIntervalSince1970: 1_715_524_215) // 12 May 2024
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(FileOrganizer.dateFolder(for: date, style: "yearMonth", timeZone: utc), "2024/05")
        XCTAssertEqual(FileOrganizer.dateFolder(for: date, style: "yearMonthFlat", timeZone: utc), "2024-05")
        XCTAssertEqual(FileOrganizer.dateFolder(for: date, style: "year", timeZone: utc), "2024")
    }

    func testMovesWithoutOverwritingAndLeavesSubfoldersAlone() throws {
        let a = try make("a.jpg")
        let b = try make("b.pdf")
        let nested = try make("project/c.jpg")
        try make("Images/a.jpg", "already here")
        let plan = FileOrganizer.plan([a, b, nested], folderFor: FileOrganizer.kindFolder(for:))
        XCTAssertEqual(plan.leftInSubfolders.map(\.lastPathComponent), ["c.jpg"])
        XCTAssertEqual(plan.moves.map { $0.destination.path }, [dir.appendingPathComponent("Images/a 2.jpg").path,
                                                                 dir.appendingPathComponent("Documents/b.pdf").path])
        try FileOrganizer.apply(plan)
        XCTAssertEqual(read("Images/a.jpg"), "already here")
        XCTAssertEqual(read("Images/a 2.jpg"), "a.jpg")
        XCTAssertEqual(read("Documents/b.pdf"), "b.pdf")
        XCTAssertEqual(read("project/c.jpg"), "project/c.jpg")
        XCTAssertFalse(fm.fileExists(atPath: a.path))
    }

    func testNamesDifferingOnlyInCaseDontCollide() throws {
        let one = try make("Photo.jpg")
        let two = try make("photo.JPG")
        let plan = FileOrganizer.plan([one, two], folderFor: { _ in "Images" })
        XCTAssertEqual(plan.moves.map { $0.destination.lastPathComponent }, ["Photo.jpg", "photo 2.JPG"])
    }

    func testFilesAlreadyInPlaceStay() throws {
        let a = try make("Images/a.jpg")
        let b = try make("Documents/b.pdf")
        let plan = FileOrganizer.plan([a, b], folderFor: FileOrganizer.kindFolder(for:))
        XCTAssertTrue(plan.moves.isEmpty)
        XCTAssertEqual(plan.alreadyInPlace.count, 2)
    }

    func testRefusesToOverwriteAFileThatAppearsAndPutsEverythingBack() throws {
        let a = try make("a.jpg")
        let b = try make("b.jpg")
        let plan = FileOrganizer.plan([a, b], folderFor: { _ in "Images" })
        try make("Images/b.jpg", "appeared later")
        XCTAssertThrowsError(try FileOrganizer.apply(plan))
        XCTAssertEqual(read("a.jpg"), "a.jpg")
        XCTAssertEqual(read("b.jpg"), "b.jpg")
        XCTAssertEqual(read("Images/b.jpg"), "appeared later")
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("Images/a.jpg").path))
    }

    func testFailureRollsBackAndRemovesNewFolders() throws {
        let a = try make("a.jpg")
        let b = try make("b.jpg")
        let plan = FileOrganizer.plan([a, b], folderFor: { _ in "2024/05" })
        try fm.removeItem(at: b) // the second move will fail
        XCTAssertThrowsError(try FileOrganizer.apply(plan))
        XCTAssertEqual(read("a.jpg"), "a.jpg")
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("2024").path))
    }
}
