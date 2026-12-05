import AppKit
import CoreGraphics
import Foundation
import FitCore
@testable import FitTools
import ImageIO
import Vision
import XCTest

/// Batch "files": Zip & Unzip (system libarchive), Find Duplicate Files and the engine behind
/// Optimise Copied Images, run on real files through the real job pipeline.
final class BatchFilesToolsTests: XCTestCase {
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
    func writeData(_ name: String, _ data: Data, in dir: URL? = nil) throws -> URL {
        let url = (dir ?? inDir).appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    @discardableResult
    func write(_ name: String, _ text: String, in dir: URL? = nil) throws -> URL {
        try writeData(name, Data(text.utf8), in: dir)
    }

    func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }

    func noise(_ bytes: Int, seed: UInt32 = 3) -> Data {
        var out = [UInt8](repeating: 0, count: bytes)
        var x = seed
        for i in 0..<bytes {
            x = x &* 1_103_515_245 &+ 12_345
            out[i] = UInt8(truncatingIfNeeded: x >> 16)
        }
        return Data(out)
    }

    func fresh() throws -> URL {
        let dir = try Fixtures.folder()
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Runs a command-line tool and returns what it printed.
    func shell(_ path: String, _ args: [String]) throws -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    // MARK: Zip & Unzip

    func testZipThenUnzipKeepsFoldersAndUnicodeNames() async throws {
        let trip = inDir.appendingPathComponent("Trip", isDirectory: true)
        let a = try write("day1/a.txt", "first day", in: trip)
        let b = try write("b.txt", "second", in: trip)
        let c = try write("Café ünï 日本.txt", "unicode", in: trip)
        let big = try writeData("day2/photo.bin", noise(300_000), in: trip)

        let zipped = try await runTool("zip-unzip", [a, b, c, big], into: outDir)
        let r = try XCTUnwrap(zipped[0].report, "\(zipped[0])")
        XCTAssertEqual(zipped.count, 1, "everything goes into one archive")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["Trip.zip"])
        XCTAssertEqual(r.detail, "ZIP")
        let archive = r.saved[0]

        // A standard ZIP: macOS's own zipinfo lists it.
        let listing = try shell("/usr/bin/zipinfo", ["-1", archive.path])
        XCTAssertEqual(listing.status, 0)
        XCTAssertTrue(listing.out.contains("day1/a.txt"), listing.out)
        XCTAssertTrue(listing.out.contains("day2/photo.bin"), listing.out)

        let unzipDir = try fresh()
        let unzipped = try await runTool("zip-unzip", [archive], into: unzipDir)
        let u = try XCTUnwrap(unzipped[0].report, "\(unzipped[0])")
        XCTAssertEqual(u.saved.map(\.lastPathComponent), ["Trip"], "several items come out in a folder named after the archive")
        let folder = u.saved[0]
        XCTAssertEqual(read(folder.appendingPathComponent("day1/a.txt")), "first day")
        XCTAssertEqual(read(folder.appendingPathComponent("b.txt")), "second")
        XCTAssertEqual(read(folder.appendingPathComponent("Café ünï 日本.txt")), "unicode")
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("day2/photo.bin")), try Data(contentsOf: big))
        XCTAssertTrue(u.notes.contains { $0.contains("4 files, 2 folders") || $0.contains("4 files") }, "\(u.notes)")
        XCTAssertEqual(read(a), "first day", "originals untouched")
    }

    func testOneFileUnzipsToJustThatFile() async throws {
        let file = try write("report.txt", "hello")
        let zipped = try await runTool("zip-unzip", [file], into: outDir, set: ["archiveName=Mine"])
        let archive = try XCTUnwrap(zipped[0].report?.saved.first, "\(zipped[0])")
        XCTAssertEqual(archive.lastPathComponent, "Mine.zip")
        let unzipDir = try fresh()
        let out = try await runTool("zip-unzip", [archive], into: unzipDir)
        let saved = try XCTUnwrap(out[0].report?.saved, "\(out[0])")
        XCTAssertEqual(saved.map(\.lastPathComponent), ["report.txt"])
        XCTAssertEqual(read(saved[0]), "hello")
    }

    func testPasswordWithAESAndZipCrypto() async throws {
        let secret = try write("secret.txt", "the plans")
        for encryption in ["aes256", "zipcrypto"] {
            let zipDir = try fresh()
            let zipped = try await runTool("zip-unzip", [secret], into: zipDir, set: ["password=open sesame", "encryption=\(encryption)"])
            let r = try XCTUnwrap(zipped[0].report, "\(encryption): \(zipped[0])")
            let archive = r.saved[0]
            XCTAssertTrue(r.detail?.contains(encryption == "aes256" ? "AES-256" : "ZipCrypto") ?? false, r.detail ?? "")
            XCTAssertFalse((try Data(contentsOf: archive)).range(of: Data("the plans".utf8)) != nil, "contents are encrypted")

            let none = try await runTool("zip-unzip", [archive], into: try fresh())
            XCTAssertTrue(none[0].isFailed, "\(encryption) without a password: \(none[0])")
            XCTAssertTrue(none[0].failure?.message.localizedCaseInsensitiveContains("password") ?? false, "\(none[0])")

            let wrong = try await runTool("zip-unzip", [archive], into: try fresh(), set: ["password=nope"])
            XCTAssertTrue(wrong[0].isFailed, "\(encryption) with the wrong password: \(wrong[0])")

            let right = try await runTool("zip-unzip", [archive], into: try fresh(), set: ["password=open sesame"])
            let saved = try XCTUnwrap(right[0].report?.saved, "\(encryption): \(right[0])")
            XCTAssertEqual(read(saved[0]), "the plans")

            if encryption == "zipcrypto" {
                // Info-ZIP's unzip (what Windows-style tools speak) opens ZipCrypto.
                let p = try shell("/usr/bin/unzip", ["-P", "open sesame", "-p", archive.path, "secret.txt"])
                XCTAssertEqual(p.out, "the plans")
            }
        }
    }

    func testSevenZipRoundTripAndNoPassword() async throws {
        let files = [try write("x/one.txt", "1"), try write("x/two.txt", String(repeating: "two ", count: 5000))]
        let zipped = try await runTool("zip-unzip", files, into: outDir, preset: "7z")
        let r = try XCTUnwrap(zipped[0].report, "\(zipped[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["x.7z"])
        XCTAssertLessThan(r.outputBytes, 5000, "text compresses")
        let back = try await runTool("zip-unzip", r.saved, into: try fresh())
        let folder = try XCTUnwrap(back[0].report?.saved.first, "\(back[0])")
        XCTAssertEqual(read(folder.appendingPathComponent("two.txt")), String(repeating: "two ", count: 5000))
        XCTAssertEqual(back[0].report?.detail, "7z")

        let locked = try await runTool("zip-unzip", files, into: try fresh(), set: ["format=7z", "password=pw"])
        XCTAssertTrue(locked[0].isFailed, "\(locked[0])")
    }

    func testSplitIntoPartsThenUnzipFromTheFirstPart() async throws {
        let big = try writeData("film.bin", noise(2_500_000))
        let zipped = try await runTool("zip-unzip", [big], into: outDir, set: ["splitSize=custom", "customSplitMB=1"])
        let parts = try XCTUnwrap(zipped[0].report?.saved, "\(zipped[0])")
        XCTAssertEqual(parts.map(\.lastPathComponent), ["film.zip.001", "film.zip.002", "film.zip.003"])
        XCTAssertTrue(parts.dropLast().allSatisfy { ByteSize.of($0) == 1_000_000 })

        let out = try await runTool("zip-unzip", [parts[0]], into: try fresh())
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        XCTAssertEqual(r.saved.map(\.lastPathComponent), ["film.bin"])
        XCTAssertEqual(try Data(contentsOf: r.saved[0]), try Data(contentsOf: big))

        let small = try await runTool("zip-unzip", [try write("tiny.txt", "x")], into: try fresh(), preset: "Email parts")
        let s = try XCTUnwrap(small[0].report, "\(small[0])")
        XCTAssertEqual(s.saved.map(\.lastPathComponent), ["tiny.zip"], "under the part size: one file")
    }

    func testRARFromLibarchivesTestSuite() async throws {
        // RAR5 with one file, and RAR4 with a folder, an empty folder and a link (libarchive test suite, BSD).
        let rar5 = try writeData("hello.rar", Data(base64Encoded: Self.rar5)!)
        let five = try await runTool("zip-unzip", [rar5], into: outDir)
        let f = try XCTUnwrap(five[0].report, "\(five[0])")
        XCTAssertEqual(f.saved.map(\.lastPathComponent), ["helloworld.txt"])
        XCTAssertEqual(read(f.saved[0]), "hello libarchive test suite!\n")
        XCTAssertEqual(f.detail, "RAR5")

        let rar4 = try writeData("sample.rar", Data(base64Encoded: Self.rar4)!)
        let four = try await runTool("zip-unzip", [rar4], into: try fresh())
        let r = try XCTUnwrap(four[0].report, "\(four[0])")
        let folder = try XCTUnwrap(r.saved.first)
        XCTAssertEqual(folder.lastPathComponent, "sample")
        XCTAssertEqual(read(folder.appendingPathComponent("test.txt")), "test text document\r\n")
        XCTAssertEqual(read(folder.appendingPathComponent("testdir/test.txt")), "test text document\r\n")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: folder.appendingPathComponent("testlink").path), "test.txt")
        var isDir: ObjCBool = false
        XCTAssertTrue(fm.fileExists(atPath: folder.appendingPathComponent("testemptydir").path, isDirectory: &isDir) && isDir.boolValue)
        XCTAssertEqual(r.detail, "RAR")
    }

    func testTarGzAndSingleGzip() async throws {
        let src = try fresh()
        try write("proj/a.txt", "alpha", in: src)
        try write("proj/b/c.txt", "gamma", in: src)
        let tgz = inDir.appendingPathComponent("proj.tar.gz")
        XCTAssertEqual(try shell("/usr/bin/tar", ["-czf", tgz.path, "-C", src.path, "proj"]).status, 0)
        let t = try await runTool("zip-unzip", [tgz], into: outDir)
        let folder = try XCTUnwrap(t[0].report?.saved.first, "\(t[0])")
        XCTAssertEqual(folder.lastPathComponent, "proj")
        XCTAssertEqual(read(folder.appendingPathComponent("b/c.txt")), "gamma")

        let notes = try write("notes.txt", String(repeating: "note ", count: 200))
        XCTAssertEqual(try shell("/usr/bin/gzip", ["-k", notes.path]).status, 0)
        let g = try await runTool("zip-unzip", [inDir.appendingPathComponent("notes.txt.gz")], into: try fresh())
        let file = try XCTUnwrap(g[0].report?.saved.first, "\(g[0])")
        XCTAssertEqual(file.lastPathComponent, "notes.txt")
        XCTAssertEqual(read(file), String(repeating: "note ", count: 200))
    }

    func testUnsafePathsAndLinksStayInside() async throws {
        let tar = Self.tar([
            .init(name: "../escape.txt", body: "up"),
            .init(name: "/abs.txt", body: "abs"),
            .init(name: "ok/fine.txt", body: "fine"),
            .init(name: "ok/out", link: "../../outside"),
            .init(name: "ok/in", link: "fine.txt"),
        ])
        let url = try writeData("evil.tar", tar)
        let dest = try fresh()
        let out = try await runTool("zip-unzip", [url], into: dest)
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        let folder = try XCTUnwrap(r.saved.first)
        XCTAssertFalse(fm.fileExists(atPath: dest.deletingLastPathComponent().appendingPathComponent("escape.txt").path))
        XCTAssertEqual(read(folder.appendingPathComponent("escape.txt")), "up", "“..” is dropped, not followed")
        XCTAssertEqual(read(folder.appendingPathComponent("abs.txt")), "abs")
        XCTAssertEqual(read(folder.appendingPathComponent("ok/in")), "fine")
        XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: folder.appendingPathComponent("ok/out").path))
        XCTAssertTrue(r.notes.contains { $0.contains("1 link") }, "\(r.notes)")
    }

    func testNotAnArchive() async throws {
        let fake = try Fixtures.broken(in: inDir, name: "fake.zip")
        let out = try await runTool("zip-unzip", [fake], into: outDir)
        XCTAssertTrue(out[0].isFailed, "\(out[0])")
        XCTAssertTrue(out[0].failure?.message.contains("isn't an archive") ?? false, "\(out[0])")

        let text = try write("plain.txt", "hi")
        let unzip = try await runTool("zip-unzip", [text], into: outDir, preset: "Unzip")
        XCTAssertTrue(unzip[0].isFailed, "\(unzip[0])")
        XCTAssertTrue(listing(outDir).isEmpty)
    }

    func listing(_ dir: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    // MARK: Find Duplicate Files

    func testDuplicatesListedThenExtrasMovedToTheTrash() async throws {
        let photo = noise(200_000, seed: 9)
        let original = try writeData("Photos/IMG_1.jpg", photo)
        let copy = try writeData("Photos/IMG_1 copy.jpg", photo)
        let elsewhere = try writeData("Backup/old/IMG_1.jpg", photo)
        var different = photo
        different[different.count - 1] ^= 0xFF
        let lookalike = try writeData("Photos/IMG_2.jpg", different)
        let unique = try write("notes.txt", "just me")
        try fm.setAttributes([.creationDate: Date(timeIntervalSince1970: 1_000), .modificationDate: Date(timeIntervalSince1970: 1_000)],
                             ofItemAtPath: original.path)
        let all = [original, copy, elsewhere, lookalike, unique]

        let preview = try await runTool("find-duplicate-files", all, into: outDir)
        let p = try XCTUnwrap(preview[0].report, "\(preview[0])")
        XCTAssertTrue(p.saved.isEmpty)
        let text = try XCTUnwrap(p.text)
        XCTAssertTrue(text.contains("1 set of duplicates: 2 extra copies"), text)
        XCTAssertTrue(text.contains("Keep: Photos/IMG_1.jpg"), text)
        XCTAssertTrue(text.contains("Would move to the Trash: Photos/IMG_1 copy.jpg"), text)
        XCTAssertFalse(text.contains("IMG_2"), "same size, different last byte: not a duplicate")
        XCTAssertTrue(all.allSatisfy { fm.fileExists(atPath: $0.path) }, "List only moves nothing")

        let moved = try await runTool("find-duplicate-files", all, into: outDir, preset: "Move extras to the Trash")
        let m = try XCTUnwrap(moved[0].report, "\(moved[0])")
        XCTAssertTrue(m.text?.contains("Moved to the Trash: Photos/IMG_1 copy.jpg") ?? false, m.text ?? "")
        XCTAssertTrue(fm.fileExists(atPath: original.path), "the oldest copy stays")
        XCTAssertFalse(fm.fileExists(atPath: copy.path))
        XCTAssertFalse(fm.fileExists(atPath: elsewhere.path))
        XCTAssertTrue(fm.fileExists(atPath: lookalike.path))
        XCTAssertTrue(fm.fileExists(atPath: unique.path))
    }

    func testNoDuplicatesAndSimilarPhotos() async throws {
        let a = try write("a.txt", "a")
        let none = try await runTool("find-duplicate-files", [a, try write("b.txt", "b")], into: outDir)
        XCTAssertTrue(none[0].report?.text?.hasPrefix("No duplicates among 2 files") ?? false, "\(none[0])")

        // One scene saved as a JPG, as a PNG and as a small, rougher JPG: alike, not identical.
        let jpg = inDir.appendingPathComponent("beach.jpg")
        let png = inDir.appendingPathComponent("beach.png")
        let small = inDir.appendingPathComponent("beach small.jpg")
        let other = inDir.appendingPathComponent("stripes.png")
        let otherScene = inDir.appendingPathComponent("city.jpg")
        try ImageIOSupport.write(Self.scene(variant: 0), to: jpg, format: .jpeg, quality: 0.9)
        try ImageIOSupport.write(Self.scene(variant: 0), to: png, format: .png)
        try ImageIOSupport.write(Self.scene(variant: 0, width: 400, height: 300), to: small, format: .jpeg, quality: 0.5)
        try ImageIOSupport.write(Self.stripes(), to: other, format: .png)
        try ImageIOSupport.write(Self.scene(variant: 1), to: otherScene, format: .jpeg, quality: 0.9)
        let noisyJPG = try Fixtures.image(in: inDir, name: "noisy.jpg", width: 800, height: 600)
        let noisyPNG = try Fixtures.image(in: inDir, name: "noisy.png", width: 800, height: 600)
        let all = [jpg, png, small, other, otherScene, noisyJPG, noisyPNG]

        // Vision's feature prints need hardware some virtual Macs don't have.
        let prints: [VNFeaturePrintObservation]
        do {
            prints = try all.map { url in
                guard let fp = try FindDuplicateFilesTool.featurePrint(url) else { throw CocoaError(.featureUnsupported) }
                return fp
            }
        } catch {
            let out = try await runTool("find-duplicate-files", [jpg, png], into: outDir, preset: "Similar photos too")
            XCTAssertTrue(out[0].report?.text?.contains("Couldn't compare the photos") ?? false, "\(out[0])")
            throw XCTSkip("Vision can't make feature prints on this Mac: \(error)")
        }
        func distance(_ i: Int, _ j: Int) throws -> Float {
            var d: Float = 0
            try prints[i].computeDistance(&d, to: prints[j])
            return d
        }
        var table: [String] = []
        for i in all.indices {
            for j in all.indices where j > i {
                let d = try distance(i, j)
                table.append("\(all[i].lastPathComponent) ~ \(all[j].lastPathComponent): \(d)")
            }
        }
        let report = table.joined(separator: "\n")
        print("Feature print distances (revision 2):\n" + report)
        let t = FindDuplicateFilesTool.similarThreshold
        XCTAssertLessThan(try distance(0, 1), t, report)
        XCTAssertLessThan(try distance(0, 2), t, report)
        XCTAssertGreaterThan(try distance(0, 3), t, report)
        XCTAssertGreaterThan(try distance(0, 4), t, report)

        let out = try await runTool("find-duplicate-files", [jpg, png, small, other, otherScene], into: outDir, preset: "Similar photos too")
        let r = try XCTUnwrap(out[0].report, "\(out[0])")
        let text = try XCTUnwrap(r.text)
        XCTAssertTrue(text.contains("look alike") && text.contains("beach.jpg, beach.png, beach small.jpg"), text)
        XCTAssertFalse(text.contains("stripes.png") || text.contains("city.jpg"), text)
        XCTAssertTrue([jpg, png, small].allSatisfy { fm.fileExists(atPath: $0.path) }, "look-alikes are never moved")
    }

    /// A simple drawn landscape: sky, sun, hills and a house (variant 1 is a night city instead).
    static func scene(variant: Int, width: Int = 800, height: Int = 600) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.scaleBy(x: CGFloat(width) / 800, y: CGFloat(height) / 600)
        func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ rect: CGRect, oval: Bool = false) {
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
            if oval { ctx.fillEllipse(in: rect) } else { ctx.fill(rect) }
        }
        if variant == 0 {
            for y in 0..<60 {
                let f = CGFloat(y) / 60
                fill(0.35 + 0.5 * f, 0.6 + 0.3 * f, 0.95, CGRect(x: 0, y: 200 + y * 7, width: 800, height: 7))
            }
            fill(1, 0.85, 0.3, CGRect(x: 560, y: 430, width: 110, height: 110), oval: true)
            fill(0.25, 0.6, 0.3, CGRect(x: -200, y: -300, width: 900, height: 620), oval: true)
            fill(0.2, 0.5, 0.25, CGRect(x: 300, y: -350, width: 900, height: 600), oval: true)
            fill(0.85, 0.3, 0.25, CGRect(x: 180, y: 200, width: 160, height: 110))
            fill(0.95, 0.9, 0.8, CGRect(x: 240, y: 200, width: 40, height: 60))
            fill(0.9, 0.95, 1, CGRect(x: 100, y: 470, width: 140, height: 40), oval: true)
        } else {
            fill(0.05, 0.05, 0.15, CGRect(x: 0, y: 0, width: 800, height: 600))
            for (i, h) in [220, 340, 180, 400, 260, 300, 150].enumerated() {
                fill(0.15, 0.15, 0.2 + CGFloat(i) * 0.03, CGRect(x: i * 115, y: 0, width: 100, height: h))
                for w in stride(from: 20, to: h - 20, by: 40) {
                    fill(1, 0.9, 0.5, CGRect(x: i * 115 + 20, y: w, width: 18, height: 14))
                    fill(1, 0.9, 0.5, CGRect(x: i * 115 + 60, y: w, width: 18, height: 14))
                }
            }
            fill(0.95, 0.95, 0.85, CGRect(x: 640, y: 470, width: 70, height: 70), oval: true)
        }
        return ctx.makeImage()!
    }

    // MARK: Optimise Copied Images engine

    func testClipboardShrinkerTIFFBecomesSmallerPNG() async throws {
        let tiff = try Data(contentsOf: Fixtures.image(in: inDir, name: "copied.tiff", width: 1200, height: 900))
        let result = try await ClipboardImageShrinker.shrink(tiff, type: "public.tiff")
        let r = try XCTUnwrap(result)
        XCTAssertEqual(r.type, "public.png")
        XCTAssertEqual(r.before, tiff.count)
        XCTAssertLessThan(r.data.count, tiff.count)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(r.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
    }

    func testClipboardShrinkerJPEGAndLargestSide() async throws {
        let jpeg = try Data(contentsOf: Fixtures.image(in: inDir, name: "copied.jpg", width: 1600, height: 1200, quality: 1.0))
        let shrunk = try await ClipboardImageShrinker.shrink(jpeg, type: "public.jpeg", strength: "strong", maxSide: 800)
        let r = try XCTUnwrap(shrunk)
        XCTAssertEqual(r.type, "public.jpeg")
        XCTAssertLessThan(r.data.count, jpeg.count)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(r.data as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 800)

        let unknown = try await ClipboardImageShrinker.shrink(jpeg, type: "com.compuserve.gif")
        XCTAssertNil(unknown)
        let empty = try await ClipboardImageShrinker.shrink(Data(), type: "public.png")
        XCTAssertNil(empty)
    }

    // MARK: Samples

    /// Bold black and white stripes: nothing like the fixture photo.
    static func stripes() -> CGImage {
        let ctx = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for i in stride(from: 0, to: 800, by: 80) { ctx.fill(CGRect(x: i, y: 0, width: 40, height: 600)) }
        return ctx.makeImage()!
    }

    /// libarchive test suite: test_read_format_rar5_stored.rar (helloworld.txt).
    static let rar5 = "UmFyIRoHAQAzkrXlCgEFBgAFAQGAgAA4MAZjLAIDC50ABJ0ApIMCtEOglYAAAQ5oZWxsb3dvcmxkLnR4dAoDE34Oq1tW6Q4aaGVsbG8gbGliYXJjaGl2ZSB0ZXN0IHN1aXRlIQodd1ZRAwUEAA=="

    /// libarchive test suite: test_read_format_rar.rar (test.txt, testlink, testdir/test.txt, testemptydir).
    static let rar4 = "UmFyIRoHAM+QcwAADQAAAAAAAACEUnQgkDIAFAAAABQAAAADQqLIvrd22j4UMAgApIEAAHRlc3QudHh0gAi3dto+t3baPnRlc3QgdGV4dCBkb2N1bWVudA0KnS90IJAyAAgAAAAIAAAAA3tEybbRTNg+FDAIAP+hAAB0ZXN0bGlua8AI0UzYPlBf2j50ZXN0LnR4dM3gdCCQOgAUAAAAFAAAAANCosi+Y3faPhQwEACkgQAAdGVzdGRpclx0ZXN0LnR4dMDMY3faPmN32j50ZXN0IHRleHQgZG9jdW1lbnQNCqHIdOCQMQAAAAAAAAAAAAMAAAAAY3faPhQwBwDtQQAAdGVzdGRpcsDMY3faPmR32j7m53TgkDYAAAAAAAAAAAADAAAAAJ2r1T4UMAwA7UEAAHRlc3RlbXB0eWRpcoDMnavVPsVd2j7EPXsAQAcA"

    struct TarEntry {
        var name: String
        var body: String = ""
        var link: String?
    }

    /// A minimal ustar archive, so tests can include paths no tool would write.
    static func tar(_ entries: [TarEntry]) -> Data {
        var out = Data()
        func field(_ s: String, _ length: Int) -> [UInt8] {
            var b = Array(s.utf8.prefix(length))
            b += [UInt8](repeating: 0, count: length - b.count)
            return b
        }
        func octal(_ n: Int, _ length: Int) -> [UInt8] {
            field(String(String(n, radix: 8).suffix(length - 1)).leftPadded(to: length - 1), length)
        }
        for e in entries {
            let body = Array(e.body.utf8)
            var h = field(e.name, 100) + octal(e.link == nil ? 0o644 : 0o777, 8) + octal(0, 8) + octal(0, 8)
            h += octal(e.link == nil ? body.count : 0, 12) + octal(1_700_000_000, 12)
            h += [UInt8](repeating: 0x20, count: 8)
            h += [e.link == nil ? UInt8(ascii: "0") : UInt8(ascii: "2")]
            h += field(e.link ?? "", 100) + field("ustar", 6) + field("00", 2)
            h += [UInt8](repeating: 0, count: 512 - h.count)
            let sum = h.reduce(0) { $0 + Int($1) }
            let chk = Array(String(sum, radix: 8).leftPadded(to: 6).utf8) + [0, 0x20]
            h.replaceSubrange(148..<156, with: chk)
            out.append(contentsOf: h)
            if e.link == nil {
                out.append(contentsOf: body)
                out.append(contentsOf: [UInt8](repeating: 0, count: (512 - body.count % 512) % 512))
            }
        }
        out.append(contentsOf: [UInt8](repeating: 0, count: 1024))
        return out
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}
