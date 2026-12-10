import AVFoundation
import CoreMedia
import Foundation
import FitCore

/// BPM & Key Finder: the tempo and key of songs, in one report or CSV for all the files added.
/// Each file's sound is decoded to mono at 22.05 kHz and fed to `TempoDetector` (onset envelope and
/// autocorrelation) and `KeyDetector` (chroma and Krumhansl-Schmuckler key profiles), both in FitCore.
/// Optionally writes the BPM into a tagged copy of MP3 and M4A files with Edit Audio Tags' code;
/// the original is never changed.
public struct BPMKeyFinderTool: FileTool {
    public struct Options: ToolOptions {
        /// "txt" (a report) or "csv" (a spreadsheet).
        public var saveAs: String = "txt"
        /// "both", "standard" (C major) or "camelot" (8B).
        public var keyNotation: String = "both"
        /// Seconds of each song to listen to; 0 for all of it.
        public var listenSeconds: Int = 0
        /// Save a copy of each MP3 or M4A with the BPM in its tags.
        public var writeBPMTag: Bool = false
        /// Name of the report; empty = "BPM and Key".
        public var outputName: String = ""

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var csv = Options(); csv.saveAs = "csv"
            var tags = Options(); tags.writeBPMTag = true
            var quick = Options(); quick.listenSeconds = 90
            var camelot = Options(); camelot.keyNotation = "camelot"; camelot.saveAs = "csv"
            return [
                ToolPreset("Report", detail: "Tempo and key of each song, in a text file", Options()),
                ToolPreset("Spreadsheet", detail: "One row per song, for many files", csv),
                ToolPreset("DJ (Camelot)", detail: "Keys as 8A, 11B…, in a spreadsheet", camelot),
                ToolPreset("Write BPM into tags", detail: "Also a tagged copy of each MP3 and M4A", tags),
                ToolPreset("Quick", detail: "Listen to the first 90 seconds only", quick),
            ]
        }
    }

    static let analysisRate = 22_050.0

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "bpm-key-finder",
        name: "BPM & Key Finder",
        summary: "Find the tempo (BPM) and musical key of songs, with Camelot codes for DJs, in a report or spreadsheet.",
        categories: [.audio],
        accepts: [.audio, .video],
        mode: .combine,
        keywords: ["bpm", "bpm finder", "tempo", "beats per minute", "key finder", "song key", "musical key", "camelot",
                   "harmonic mixing", "dj", "tap tempo", "analyse", "analyze"],
        pickerRank: 60
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let o = job.options
        let saveAs = o.saveAs.lowercased()
        guard ["txt", "csv"].contains(saveAs) else {
            throw ToolFailure("“\(o.saveAs)” isn't a report format.", suggestion: "Use txt or csv.")
        }
        let notation = o.keyNotation.lowercased()
        guard ["both", "standard", "camelot"].contains(notation) else {
            throw ToolFailure("“\(o.keyNotation)” isn't a key notation.", suggestion: "Use both, standard or camelot.")
        }
        guard o.listenSeconds >= 0 else { throw ToolFailure("Listen for can't be negative.") }

        var rows: [MusicAnalysisRow] = []
        var files: [ProducedFile] = []
        var notes: [String] = []
        var failures: [String] = []
        let count = Double(job.inputs.count)
        for (index, url) in job.inputs.enumerated() {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            job.status("Listening to “\(name)”…")
            do {
                let row = try await Self.analyse(url, seconds: o.listenSeconds) { job.progress((Double(index) + $0 * 0.95) / count) }
                rows.append(row)
                if o.writeBPMTag, let tempo = row.tempo {
                    if let tagged = try await Self.tagged(url, bpm: Int(tempo.bpm.rounded()), job: job) {
                        files.append(tagged)
                    } else {
                        notes.append("“\(name)”: only MP3 and M4A files can carry a BPM tag, so no tagged copy was made.")
                    }
                }
            } catch let skip as ToolSkip {
                failures.append("“\(name)”: \(skip.reason)")
            } catch let failure as ToolFailure {
                failures.append("“\(name)”: \(failure.message)")
            }
            job.progress(Double(index + 1) / count)
        }
        guard !rows.isEmpty else {
            if job.inputs.count == 1, let first = failures.first { throw ToolFailure(first) }
            throw ToolFailure("None of these files could be analysed.", suggestion: failures.prefix(3).joined(separator: " "))
        }

        let typed = o.outputName.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = typed.isEmpty ? (rows.count == 1 ? "\((rows[0].file as NSString).deletingPathExtension) BPM and key" : "BPM and Key")
            : OutputNaming.sanitize(typed)
        if name.lowercased().hasSuffix(".\(saveAs)") { name = String(name.dropLast(saveAs.count + 1)) }
        let report = saveAs == "csv" ? MusicAnalysisRow.csv(rows, notation: notation) : MusicAnalysisRow.text(rows, notation: notation)
        let out = job.output(named: "\(name).\(saveAs)")
        do { try Data(report.utf8).write(to: out) } catch {
            throw ToolFailure("Couldn't write the report.", suggestion: "Check your disk has free space.")
        }
        files.insert(ProducedFile(url: out), at: 0)

        if rows.count == 1 {
            let r = rows[0]
            var summary: [String] = []
            if let t = r.tempo { summary.append("\(t.text) BPM") }
            if let k = r.key { summary.append(MusicAnalysisRow.keyText(k.key, notation: notation)) }
            notes.insert(summary.isEmpty ? "No steady beat or clear key was found." : summary.joined(separator: " · "), at: 0)
        } else {
            notes.insert("Analysed \(rows.count) songs.", at: 0)
        }
        if rows.contains(where: { $0.tempo == nil }) {
            notes.append("No steady beat was found in some files (speech, ambient music or very free tempo).")
        }
        notes.append("Tempo can be read as half or double (a slow song counted in eighths, or drum and bass at 87 or 174); the report gives the other reading.")
        notes += failures
        let text = MusicAnalysisRow.text(rows, notation: notation)
        return ToolProduct(files: files, notes: notes, text: text, detail: "Onsets and autocorrelation · chroma key profiles")
    }

    /// Decodes `url` to mono and runs both detectors.
    static func analyse(_ url: URL, seconds: Int, progress: @escaping ProgressSink) async throws -> MusicAnalysisRow {
        let source = try await MediaSource.load(url)
        guard !source.audioTracks.isEmpty else { throw ToolSkip("it has no sound.") }
        try source.requireDuration()
        var tempo = TempoDetector(sampleRate: analysisRate)
        var key = KeyDetector(sampleRate: analysisRate)
        var range: CMTimeRange?
        if seconds > 0, source.duration > Double(seconds) {
            range = CMTimeRange(start: .zero, duration: CMTime(seconds: Double(seconds), preferredTimescale: 600))
        }
        try PCMDecoder.read(source, sampleRate: analysisRate, channels: 1, timeRange: range, progress: progress) { block in
            tempo.process(block[0])
            key.process(block[0])
        }
        let length = range.map { $0.duration.seconds } ?? source.duration
        return MusicAnalysisRow(file: url.lastPathComponent, duration: length, tempo: tempo.estimate(), key: key.estimate())
    }

    /// A copy of an MP3 or M4A with `bpm` in its tags (Edit Audio Tags' writers), or nil for other formats.
    static func tagged(_ url: URL, bpm: Int, job: ToolJob<Options>) async throws -> ProducedFile? {
        let ext = url.pathExtension.lowercased()
        guard EditAudioTagsTool.editable.contains(ext) else { return nil }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ToolFailure.unreadable(url) }
        var changes = AudioTagChanges()
        changes.bpm = bpm
        let scratch = job.scratchFile(ext: ext)
        let written: AudioTags
        if ext == "mp3" {
            let result = try ID3Tag.rewrite(mp3: data, changes: changes)
            do { try result.data.write(to: scratch) } catch { throw ToolFailure("Couldn't save the tagged copy of “\(url.lastPathComponent)”.") }
            written = ID3Tag.tags(ofMP3: result.data)
        } else {
            var file: MP4File
            do { file = try MP4File(data: data) } catch let failure as ToolFailure {
                throw failure
            } catch {
                throw ToolFailure("Couldn't read the tags of “\(url.lastPathComponent)”.", suggestion: "Check it plays in Music or QuickTime Player.")
            }
            file.apply(changes)
            try file.write(to: scratch)
            written = try MP4File(contentsOf: scratch).tags
        }
        // The copy must still play, and say the right BPM.
        let check = try await MediaSource.load(scratch)
        guard !check.audioTracks.isEmpty, check.duration > 0, written.bpm == bpm else {
            throw ToolFailure("The tagged copy of “\(url.lastPathComponent)” didn't check out, so it wasn't saved.",
                              suggestion: "Please send us this file's name and where it came from.")
        }
        return ProducedFile(url: scratch, preferredName: OutputNaming.fileName(for: url, suffix: "-bpm"))
    }
}
