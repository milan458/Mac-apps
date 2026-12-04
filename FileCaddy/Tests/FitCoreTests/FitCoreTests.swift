import Foundation
import XCTest
@testable import FitCore

final class ByteSizeTests: XCTestCase {
    func testFormatLikeFinder() {
        XCTAssertEqual(ByteSize.format(512), "512 bytes")
        XCTAssertEqual(ByteSize.format(820_400), "820 KB")
        XCTAssertEqual(ByteSize.format(58_200_000), "58.2 MB")
        XCTAssertEqual(ByteSize.format(10_000_000), "10 MB")
        XCTAssertEqual(ByteSize.format(1_240_000_000), "1.24 GB")
    }

    func testParse() {
        XCTAssertEqual(ByteSize.parse("10MB"), 10_000_000)
        XCTAssertEqual(ByteSize.parse("10 mb"), 10_000_000)
        XCTAssertEqual(ByteSize.parse("1.5GB"), 1_500_000_000)
        XCTAssertEqual(ByteSize.parse("800k"), 800_000)
        XCTAssertEqual(ByteSize.parse("25", defaultUnit: ByteSize.mb), 25_000_000)
        XCTAssertNil(ByteSize.parse("big"))
        XCTAssertNil(ByteSize.parse("-3MB"))
    }

    func testPercentChange() {
        XCTAssertEqual(ByteSize.percentChange(from: 100, to: 21), "−79%")
        XCTAssertEqual(ByteSize.percentChange(from: 100, to: 103), "+3%")
        XCTAssertEqual(ByteSize.change(from: 58_200_000, to: 12_100_000), "58.2 MB → 12.1 MB (−79%)")
    }
}

final class SizeTargetTests: XCTestCase {
    func testResolvePresetsAndSizes() {
        XCTAssertEqual(SizeTargets.resolve("discord")?.bytes, 20_000_000)
        XCTAssertEqual(SizeTargets.resolve("8MB")?.bytes, 8_000_000)
        XCTAssertEqual(SizeTargets.resolve("8")?.bytes, 8_000_000)
        XCTAssertNil(SizeTargets.resolve("nonsense"))
    }

    func testBudgetLeavesHeadroom() {
        let b = SizeTargets.budget(for: 10_000_000)
        XCTAssertLessThan(b, 10_000_000)
        XCTAssertGreaterThan(b, 9_700_000)
        XCTAssertGreaterThan(SizeTargets.budget(for: 20_000), 0)
    }

    func testIdsUnique() {
        let ids = SizeTargets.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }
}

final class OutputNamingTests: XCTestCase {
    func testFileName() {
        let input = URL(fileURLWithPath: "/tmp/My Clip.mov")
        XCTAssertEqual(OutputNaming.fileName(for: input, suffix: "-compressed", ext: "mp4"), "My Clip-compressed.mp4")
        XCTAssertEqual(OutputNaming.fileName(for: input, suffix: "-small"), "My Clip-small.mov")
    }

    func testUniqueFinderStyle() {
        let dir = URL(fileURLWithPath: "/x")
        let existing: Set<String> = ["/x/a.jpg", "/x/a 2.jpg"]
        let url = OutputNaming.uniqueURL(in: dir, preferredName: "a.jpg", exists: { existing.contains($0.path) })
        XCTAssertEqual(url.lastPathComponent, "a 3.jpg")
        let reserved = OutputNaming.uniqueURL(in: dir, preferredName: "b.jpg", taken: ["/x/b.jpg"], exists: { _ in false })
        XCTAssertEqual(reserved.lastPathComponent, "b 2.jpg")
    }

    func testSanitize() {
        XCTAssertEqual(OutputNaming.sanitize("a/b:c"), "a-b-c")
        XCTAssertEqual(OutputNaming.sanitize("  .hidden"), "hidden")
        XCTAssertEqual(OutputNaming.sanitize(""), "Untitled")
    }
}

final class OptionsCodingTests: XCTestCase {
    struct Opts: ToolOptions {
        struct Inner: Codable, Equatable, Sendable { var longEdge = 1600 }
        var quality = 0.8
        var format = "jpeg"
        var strip = false
        var fitUnder: String? = nil
        var inner = Inner()
        init() {}
    }

    func testOverlayTypesAndNesting() throws {
        let base = try OptionsCoding.encode(Opts())
        let data = try OptionsCoding.overlay(base, assignments: ["quality=0.5", "format=png", "strip=true", "inner.longEdge=800", "fitUnder=\"10MB\""])
        let o = try JSONDecoder().decode(Opts.self, from: data)
        XCTAssertEqual(o.quality, 0.5)
        XCTAssertEqual(o.format, "png")
        XCTAssertTrue(o.strip)
        XCTAssertEqual(o.inner.longEdge, 800)
        XCTAssertEqual(o.fitUnder, "10MB")
    }

    func testStringOptionsStayStrings() throws {
        let base = try OptionsCoding.encode(Opts())
        let data = try OptionsCoding.overlay(base, assignments: ["format=7", "fitUnder=8MB"])
        let o = try JSONDecoder().decode(Opts.self, from: data)
        XCTAssertEqual(o.format, "7")
        XCTAssertEqual(o.fitUnder, "8MB")
    }

    func testMerge() throws {
        let base = try OptionsCoding.encode(Opts())
        let merged = try OptionsCoding.merge(base, with: Data(#"{"inner":{"longEdge":1024},"quality":0.3}"#.utf8))
        let o = try JSONDecoder().decode(Opts.self, from: merged)
        XCTAssertEqual(o.inner.longEdge, 1024)
        XCTAssertEqual(o.quality, 0.3)
        XCTAssertEqual(o.format, "jpeg")
    }

    func testBadAssignment() throws {
        let base = try OptionsCoding.encode(Opts())
        XCTAssertThrowsError(try OptionsCoding.overlay(base, assignments: ["quality"]))
    }
}

final class FitUnderSearchTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("fitsearch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// Fake encoder: size = f(parameter), written as a real file so discards are observable.
    func encoder(_ size: @escaping (Double) -> Int64) -> (Double) async throws -> FitCandidate {
        { [dir] p in
            let url = dir!.appendingPathComponent("attempt-\(UUID().uuidString)")
            try Data(count: Int(size(p))).write(to: url)
            return FitCandidate(url: url, bytes: size(p), parameter: p)
        }
    }

    func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: dir.path) }

    func testFindsLargestFitAndCleansUp() async throws {
        // Size grows linearly with "bitrate".
        let out = try await FitUnderSearch.run(limit: 100_000, range: 0...1_000, initialGuess: 900,
                                               encode: encoder { Int64($0 * 200) })
        XCTAssertTrue(out.fits)
        XCTAssertLessThanOrEqual(out.best.bytes, 100_000)
        XCTAssertGreaterThanOrEqual(out.best.bytes, 90_000)
        XCTAssertLessThanOrEqual(out.attempts, 6)
        XCTAssertEqual(try files(), [out.best.url.lastPathComponent], "losing attempts must be deleted")
    }

    func testNonLinearQualityCurve() async throws {
        // JPEG-ish: size explodes near quality 1.
        let out = try await FitUnderSearch.run(limit: 50_000, range: 0.3...0.95,
                                               encode: encoder { q in Int64(20_000 + 400_000 * pow(q, 6)) })
        XCTAssertTrue(out.fits)
        XCTAssertLessThanOrEqual(out.best.bytes, 50_000)
        XCTAssertEqual(try files().count, 1)
    }

    func testReportsMissWithSmallestAttempt() async throws {
        let out = try await FitUnderSearch.run(limit: 1_000, range: 0.3...0.95, encode: encoder { q in Int64(5_000 + 10_000 * q) })
        XCTAssertFalse(out.fits)
        XCTAssertEqual(out.best.parameter, 0.3, accuracy: 0.0001)
        XCTAssertEqual(try files().count, 1)
    }

    func testFirstAttemptFitsAtTop() async throws {
        let out = try await FitUnderSearch.run(limit: 1_000_000, range: 0...1, encode: encoder { _ in 10 })
        XCTAssertTrue(out.fits)
        XCTAssertEqual(out.attempts, 1)
    }

    func testCleansUpWhenEncoderThrows() async throws {
        var calls = 0
        do {
            _ = try await FitUnderSearch.run(limit: 100, range: 0...1) { p in
                calls += 1
                if calls == 2 { throw ToolFailure("boom") }
                let url = self.dir.appendingPathComponent("a\(calls)")
                try Data(count: 500).write(to: url)
                return FitCandidate(url: url, bytes: 500, parameter: p)
            }
            XCTFail("should throw")
        } catch {}
        XCTAssertEqual(try files().count, 0)
    }
}

final class PageSelectionTests: XCTestCase {
    func testRanges() throws {
        XCTAssertEqual(try PageSelection.ranges("1-3, 7", pageCount: 10), [1...3, 7...7])
        XCTAssertEqual(try PageSelection.ranges("8-", pageCount: 10), [8...10])
        XCTAssertEqual(try PageSelection.ranges("-2", pageCount: 10), [1...2])
        XCTAssertEqual(try PageSelection.ranges("last", pageCount: 10), [10...10])
        XCTAssertEqual(try PageSelection.ranges("4-last", pageCount: 5), [4...5])
        XCTAssertEqual(try PageSelection.ranges("", pageCount: 4), [1...4])
        XCTAssertEqual(try PageSelection.pages("3, 1-2", pageCount: 4), [3, 1, 2])
    }

    func testErrorsArePlain() {
        XCTAssertThrowsError(try PageSelection.ranges("12", pageCount: 10)) { e in
            XCTAssertEqual((e as? ToolFailure)?.message, "Page 12 doesn't exist: this PDF has 10 pages.")
        }
        XCTAssertThrowsError(try PageSelection.ranges("5-2", pageCount: 10))
        XCTAssertThrowsError(try PageSelection.ranges("abc", pageCount: 10))
    }

    func testChunks() {
        XCTAssertEqual(PageSelection.chunks(pageCount: 5, every: 2), [1...2, 3...4, 5...5])
        XCTAssertEqual(PageSelection.label(3...3), "3")
        XCTAssertEqual(PageSelection.label(1...3), "1-3")
    }
}

final class TimeCodeTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(TimeCode.parse("90"), 90)
        XCTAssertEqual(TimeCode.parse("1:30"), 90)
        XCTAssertEqual(TimeCode.parse("01:02:03.5"), 3723.5)
        XCTAssertEqual(TimeCode.parse("1m30s"), 90)
        XCTAssertEqual(TimeCode.parse("2.5s"), 2.5)
        XCTAssertNil(TimeCode.parse("1:75"))
        XCTAssertNil(TimeCode.parse("soon"))
        XCTAssertNil(TimeCode.parse(""))
    }

    func testFormat() {
        XCTAssertEqual(TimeCode.format(65), "1:05")
        XCTAssertEqual(TimeCode.format(3723), "1:02:03")
        XCTAssertEqual(TimeCode.format(7.25), "0:07.25")
    }

    func testSubtitles() {
        let cues = [SubtitleCue(start: 0, end: 1.5, text: "Hello"), SubtitleCue(start: 3723.45, end: 3725, text: " world ")]
        XCTAssertEqual(Subtitles.srt(cues), "1\n00:00:00,000 --> 00:00:01,500\nHello\n\n2\n01:02:03,450 --> 01:02:05,000\nworld\n")
        XCTAssertTrue(Subtitles.vtt(cues).hasPrefix("WEBVTT\n\n00:00:00.000 --> 00:00:01.500\nHello\n"))
        XCTAssertEqual(Subtitles.plainText(cues), "Hello\nworld")
    }
}

final class BatchRenameTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func make(_ names: [String]) throws -> [URL] {
        try names.map { n in
            let u = dir.appendingPathComponent(n)
            try Data(n.utf8).write(to: u)
            return u
        }
    }

    func testTemplateNumberingAndCase() throws {
        let urls = try make(["b.JPG", "a.JPG", "c.JPG"])
        var o = RenameOptions()
        o.template = "Trip {n:3}"
        o.caseStyle = .kebab
        o.lowercaseExtension = true
        let plan = BatchRename.plan(urls, options: o)
        XCTAssertEqual(plan.entries.map(\.newName), ["trip-001.jpg", "trip-002.jpg", "trip-003.jpg"])
        XCTAssertEqual(plan.entries.map(\.source.lastPathComponent), ["a.JPG", "b.JPG", "c.JPG"])
        XCTAssertTrue(plan.canApply)
    }

    func testFindReplaceAndDate() throws {
        let urls = try make(["IMG_0001.jpg"])
        var o = RenameOptions()
        o.find = "img_"
        o.replace = "Holiday "
        o.template = "{date:yyyyMMdd} {name}"
        let date = Date(timeIntervalSince1970: 1_720_953_000) // 2024-07-14
        let plan = BatchRename.plan(urls, options: o, dateFor: { _ in date })
        XCTAssertEqual(plan.entries[0].newName, "20240714 Holiday 0001.jpg")
    }

    func testRegex() throws {
        let urls = try make(["scan 12 final.pdf"])
        var o = RenameOptions()
        o.find = #"\s*final"#
        o.useRegex = true
        XCTAssertEqual(BatchRename.plan(urls, options: o).entries[0].newName, "scan 12.pdf")
        o.find = "(["
        XCTAssertNotNil(BatchRename.plan(urls, options: o).entries[0].problem)
    }

    func testDetectsDuplicatesAndClashes() throws {
        let urls = try make(["a.txt", "b.txt"])
        _ = try make(["taken.txt"])
        var o = RenameOptions()
        o.template = "same"
        XCTAssertEqual(BatchRename.plan(urls, options: o).problems.count, 2)
        o.template = "taken"
        let one = BatchRename.plan([urls[0]], options: o)
        XCTAssertEqual(one.problems.count, 1)
        XCTAssertFalse(one.canApply)
    }

    func testApplySwapAndUndo() throws {
        let urls = try make(["1.txt", "2.txt"])
        var o = RenameOptions()
        o.find = "1"; o.replace = "X"
        // Swap via a three-step trick: rename 1→2 and 2→1 directly.
        let plan = RenamePlan(entries: [
            .init(source: urls[0], newName: "2.txt", problem: nil),
            .init(source: urls[1], newName: "1.txt", problem: nil),
        ])
        let record = try BatchRename.apply(plan)
        XCTAssertEqual(String(decoding: try Data(contentsOf: dir.appendingPathComponent("2.txt")), as: UTF8.self), "1.txt")
        XCTAssertEqual(String(decoding: try Data(contentsOf: dir.appendingPathComponent("1.txt")), as: UTF8.self), "2.txt")
        try BatchRename.undo(record)
        XCTAssertEqual(String(decoding: try Data(contentsOf: dir.appendingPathComponent("1.txt")), as: UTF8.self), "1.txt")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), ["1.txt", "2.txt"])
    }
}

final class ToolSearchTests: XCTestCase {
    let tools = [
        ToolDescriptor(id: "compress-video", name: "Compress Video", summary: "", categories: [.video], accepts: [.video], pickerRank: 10),
        ToolDescriptor(id: "convert-video", name: "Convert Video", summary: "", categories: [.video], accepts: [.video], pickerRank: 20),
        ToolDescriptor(id: "convert-images", name: "Convert Images", summary: "", categories: [.images], accepts: [.image], keywords: ["heic", "jpg"], pickerRank: 20),
        ToolDescriptor(id: "merge-pdfs", name: "Merge PDFs", summary: "", categories: [.pdf], accepts: [.pdf, .image], mode: .combine, pickerRank: 10),
        ToolDescriptor(id: "extract-text", name: "Extract Text (OCR)", summary: "", categories: [.images], accepts: [.image, .pdf], pickerRank: 40),
    ]

    func testSearch() {
        XCTAssertEqual(ToolSearch.search("cv", tools: tools).first?.id, "compress-video")
        XCTAssertEqual(ToolSearch.search("heic", tools: tools).first?.id, "convert-images")
        XCTAssertEqual(ToolSearch.search("merge", tools: tools).first?.id, "merge-pdfs")
        XCTAssertEqual(ToolSearch.search("ocr", tools: tools).first?.id, "extract-text")
        XCTAssertTrue(ToolSearch.search("zzz", tools: tools).isEmpty)
    }

    func testSuggestionsForMixedDrop() {
        let urls = [URL(fileURLWithPath: "/a.pdf"), URL(fileURLWithPath: "/b.png")]
        XCTAssertEqual(ToolSearch.suggestions(for: urls, among: tools).map(\.id), ["merge-pdfs", "extract-text"])
        XCTAssertEqual(ToolSearch.suggestions(for: [URL(fileURLWithPath: "/c.mov")], among: tools).map(\.id), ["compress-video", "convert-video"])
        XCTAssertTrue(ToolSearch.suggestions(for: [URL(fileURLWithPath: "/d.xyz")], among: tools).isEmpty)
    }
}

// MARK: - Job runner with fake tools

struct EchoOptions: ToolOptions {
    var outputBytes = 10
    var fail = false
    var skip = false
    var outputs = 1
    init() {}
}

/// Writes `outputBytes` bytes per output; can fail or skip on request.
struct FakeTool: FileTool {
    var descriptor: ToolDescriptor
    func run(_ job: ToolJob<EchoOptions>) async throws -> ToolProduct {
        if job.options.fail { throw ToolFailure("Planned failure.", suggestion: "Do nothing.") }
        if job.options.skip { throw ToolSkip("Nothing to do.") }
        job.progress(0.5)
        var files: [ProducedFile] = []
        for i in 0..<job.options.outputs {
            let url = job.output(for: job.input, suffix: job.options.outputs > 1 ? "-\(i + 1)" : "-out", ext: "bin")
            try Data(count: job.options.outputBytes).write(to: url)
            files.append(ProducedFile(url: url))
        }
        return ToolProduct(files: files, notes: ["inputs: \(job.inputs.count)"])
    }
}

final class JobRunnerTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func inputs(_ n: Int, bytes: Int = 100, ext: String = "png") throws -> [URL] {
        try (1...n).map { i in
            let u = dir.appendingPathComponent("in\(i).\(ext)")
            try Data(count: bytes).write(to: u)
            return u
        }
    }

    func tool(smaller: Bool = false, mode: ToolMode = .eachFile) -> AnyTool {
        AnyTool(FakeTool(descriptor: ToolDescriptor(id: "fake", name: "Fake", summary: "", categories: [.images],
                                                    accepts: [.image], mode: mode, outputMustBeSmaller: smaller)))
    }

    func options(_ set: [String]) throws -> Data {
        try OptionsCoding.overlay(try OptionsCoding.encode(EchoOptions()), assignments: set)
    }

    func testProcessesEachFileAndSavesNextToOriginal() async throws {
        let ins = try inputs(5)
        let outcomes = await JobRunner().runToCompletion(tool: tool(), inputs: ins)
        XCTAssertEqual(outcomes.filter(\.isDone).count, 5)
        for i in 1...5 { XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("in\(i)-out.bin").path)) }
    }

    func testNeverLargerSkipsAndSavesNothing() async throws {
        let ins = try inputs(1, bytes: 100)
        let outcomes = await JobRunner().runToCompletion(tool: tool(smaller: true), inputs: ins, options: try options(["outputBytes=150"]))
        guard case .skipped(let reason) = outcomes[0] else { return XCTFail("expected skip, got \(outcomes[0])") }
        XCTAssertTrue(reason.hasPrefix("Already optimised"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("in1-out.bin").path))
    }

    func testSmallerIsSavedWithReport() async throws {
        let ins = try inputs(1, bytes: 100)
        let outcomes = await JobRunner().runToCompletion(tool: tool(smaller: true), inputs: ins, options: try options(["outputBytes=40"]))
        guard case .done(let r) = outcomes[0] else { return XCTFail("expected done") }
        XCTAssertEqual(r.inputBytes, 100)
        XCTAssertEqual(r.outputBytes, 40)
        XCTAssertEqual(r.sizeSummary, "100 bytes → 40 bytes (−60%)")
    }

    /// Only tools that make files smaller on purpose say "saved"; Extract Audio or Media Info don't.
    func testSavedOnlyForSizeTools() async throws {
        let ins = try inputs(1)
        let outcomes = await JobRunner().runToCompletion(tool: tool(smaller: true), inputs: ins, options: try options(["outputBytes=40"]))
        XCTAssertTrue(JobSummary(outcomes).headline.contains("saved 60 bytes"), JobSummary(outcomes).headline)
        XCTAssertEqual(JobSummary(outcomes, reportsSavings: false).headline, "1 done")
        XCTAssertTrue(ToolDescriptor(id: "compress-pdf", name: "", summary: "", categories: [.pdf], accepts: [.pdf]).reportsSavings)
        XCTAssertFalse(ToolDescriptor(id: "extract-audio", name: "", summary: "", categories: [.audio], accepts: [.video]).reportsSavings)
    }

    func testFailuresAndSkipsCarryReasons() async throws {
        let ins = try inputs(2)
        let failed = await JobRunner().runToCompletion(tool: tool(), inputs: ins, options: try options(["fail=true"]))
        XCTAssertEqual(failed.compactMap { if case .failed(let f) = $0 { return f.message } else { return nil } }, ["Planned failure.", "Planned failure."])
        let skipped = await JobRunner().runToCompletion(tool: tool(), inputs: ins, options: try options(["skip=true"]))
        XCTAssertEqual(JobSummary(skipped).skipped, 2)
    }

    func testEmptyOutputIsAFailureNotASilentSuccess() async throws {
        let outcomes = await JobRunner().runToCompletion(tool: tool(), inputs: try inputs(1), options: try options(["outputBytes=0"]))
        guard case .failed(let f) = outcomes[0] else { return XCTFail("expected failure") }
        XCTAssertTrue(f.message.contains("came out empty"))
    }

    func testMissingAndWrongKindInputs() async throws {
        let missing = dir.appendingPathComponent("nope.png")
        let wrong = try inputs(1, ext: "mp3")[0]
        let outcomes = await JobRunner().runToCompletion(tool: tool(), inputs: [missing, wrong])
        guard case .failed = outcomes[0] else { return XCTFail("missing file should fail") }
        guard case .skipped = outcomes[1] else { return XCTFail("wrong kind should skip") }
    }

    func testCollisionSafeNamesAcrossParallelItems() async throws {
        let ins = try inputs(1)
        _ = await JobRunner().runToCompletion(tool: tool(), inputs: ins)
        _ = await JobRunner().runToCompletion(tool: tool(), inputs: ins)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".bin") }.sorted()
        XCTAssertEqual(names, ["in1-out 2.bin", "in1-out.bin"])
    }

    func testCombineModeIsOneItem() async throws {
        let ins = try inputs(3)
        let outcomes = await JobRunner().runToCompletion(tool: tool(mode: .combine), inputs: ins)
        XCTAssertEqual(outcomes.count, 1)
        XCTAssertEqual(outcomes[0].isDone, true)
        if case .done(let r) = outcomes[0] { XCTAssertEqual(r.notes, ["inputs: 3"]) }
    }

    func testCustomOutputFolderAndOriginalsUntouched() async throws {
        let ins = try inputs(2)
        let out = dir.appendingPathComponent("results")
        let outcomes = await JobRunner().runToCompletion(tool: tool(), inputs: ins, location: .folder(out))
        XCTAssertEqual(JobSummary(outcomes).done, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).count, 2)
        for u in ins { XCTAssertEqual(ByteSize.of(u), 100) }
    }

    func testInvalidOptionsExplained() async throws {
        let outcomes = await JobRunner().runToCompletion(tool: tool(), inputs: try inputs(1), options: Data(#"{"outputBytes":"many"}"#.utf8))
        guard case .failed(let f) = outcomes[0] else { return XCTFail("expected failure") }
        XCTAssertEqual(f.message, "These settings aren't valid for Fake.")
    }

    func testTemporaryFoldersAreCleanedUp() async throws {
        let tmp = FileManager.default.temporaryDirectory
        let before = Set(try FileManager.default.contentsOfDirectory(atPath: tmp.path).filter { $0.hasPrefix("FileCaddy-") })
        _ = await JobRunner().runToCompletion(tool: tool(), inputs: try inputs(3))
        let after = Set(try FileManager.default.contentsOfDirectory(atPath: tmp.path).filter { $0.hasPrefix("FileCaddy-") })
        XCTAssertTrue(after.subtracting(before).isEmpty)
    }
}
