import AVFoundation
import CoreMedia
import Foundation
import FitCore
import UniformTypeIdentifiers

/// Media Info: a plain-text report of what's inside a video or audio file (format, codecs,
/// resolution, frame rate, bitrates, audio, dates, location) and, when it's big, why.
/// Read-only: it never changes the file.
public struct MediaInfoTool: FileTool {
    public struct Options: ToolOptions {
        /// Also save the report as "<name>-info.txt" next to the file. Off = show it only.
        public var saveReport: Bool = true

        public init() {}

        public static var presets: [ToolPreset<Options>] {
            var show = Options(); show.saveReport = false
            return [
                ToolPreset("Save a report", detail: "Show it and save a .txt", Options()),
                ToolPreset("Just show it", detail: "Nothing is saved", show),
            ]
        }
    }

    public init() {}

    public let descriptor = ToolDescriptor(
        id: "media-info",
        name: "Media Info",
        summary: "See a video's or song's codec, resolution, frame rate and bitrate, and why it's so big.",
        categories: [.video, .audio],
        accepts: [.video, .audio],
        keywords: ["info", "details", "properties", "codec", "bitrate", "resolution", "frame rate", "fps", "metadata",
                   "mediainfo", "inspect", "why so big", "file size"],
        pickerRank: 60
    )

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let input = job.input
        let source = try await MediaSource.load(input)
        let report = try await Self.report(for: source)
        job.progress(0.9)
        var files: [ProducedFile] = []
        if job.options.saveReport {
            let url = job.output(for: input, suffix: "-info", ext: "txt")
            do {
                try report.text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                throw ToolFailure("Couldn't save the report: \(error.localizedDescription)")
            }
            files.append(ProducedFile(url: url))
        }
        return ToolProduct(files: files, notes: [report.summary], text: report.text, detail: "Read only: the file wasn't changed")
    }

    struct Report {
        var text: String
        /// One line for the result row: "H.264 · 1280×720 · 30 fps · 0:03".
        var summary: String
    }

    static func report(for source: MediaSource) async throws -> Report {
        let asset = source.asset
        let url = source.url
        let bytes = ByteSize.of(url)
        let duration = source.duration
        let overall = duration > 0 ? Double(bytes) * 8 / duration : 0

        var lines: [String] = [url.lastPathComponent, ""]
        lines.append("Format: \(containerName(url))")
        lines.append("Duration: \(TimeCode.format(duration))")
        lines.append("Size: \(ByteSize.format(bytes))")
        if overall > 0 { lines.append("Overall bitrate: \(rate(overall))") }

        // Dates, location and the recording device from the file's own metadata.
        let metadata = (try? await asset.load(.metadata)) ?? []
        var created = "Not in the file"
        if let item = try? await asset.load(.creationDate) {
            if let date = try? await item.load(.dateValue) {
                let f = DateFormatter()
                f.dateStyle = .medium
                f.timeStyle = .short
                created = f.string(from: date)
            } else if let s = try? await item.load(.stringValue), !s.isEmpty {
                created = s
            }
        }
        lines.append("Created: \(created)")
        lines.append("Location: \(hasLocation(metadata) ? "Yes (the file says where it was recorded)" : "No")")
        let make = await string(metadata, [.quickTimeMetadataMake, .commonIdentifierMake])
        let model = await string(metadata, [.quickTimeMetadataModel, .commonIdentifierModel])
        let device = [make, model].compactMap { $0 }.joined(separator: " ")
        if !device.isEmpty { lines.append("Recorded with: \(device)") }
        if let software = await string(metadata, [.quickTimeMetadataSoftware, .commonIdentifierSoftware]) {
            lines.append("Software: \(software)")
        }

        let tracks = (try? await asset.load(.tracks)) ?? []
        var videoCount = 0, audioCount = 0
        var others: [String] = []
        var summary: [String] = []
        var why: String?

        for track in tracks {
            let type = track.mediaType
            let (formats, dataRate) = try await track.load(.formatDescriptions, .estimatedDataRate)
            let fourCC = formats.first.map { CMFormatDescriptionGetMediaSubType($0) }
            let codec = fourCC.map(codecName) ?? "Unknown"
            let bitrate = Double(dataRate)

            if type == .video {
                videoCount += 1
                let (natural, transform, fps) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
                let characteristics = (try? await track.load(.mediaCharacteristics)) ?? []
                let rect = CGRect(origin: .zero, size: natural).applying(transform)
                let w = Int(abs(rect.width).rounded()), h = Int(abs(rect.height).rounded())
                lines += ["", videoCount == 1 ? "Video" : "Video \(videoCount)"]
                lines.append("  Codec: \(codec)")
                lines.append("  Resolution: \(w)×\(h)\(resolutionName(w, h))")
                let degrees = Int((atan2(Double(transform.b), Double(transform.a)) * 180 / .pi).rounded())
                if degrees != 0 { lines.append("  Rotation: \(degrees < 0 ? degrees + 360 : degrees)° (stored as \(Int(natural.width))×\(Int(natural.height)))") }
                if fps > 0 { lines.append("  Frame rate: \(frameRate(Double(fps)))") }
                if bitrate > 0 { lines.append("  Bitrate: \(rate(bitrate))") }
                lines.append("  HDR: \(characteristics.contains(.containsHDRVideo) ? "Yes" : "No")")
                if videoCount == 1 {
                    summary += [codec, "\(w)×\(h)"]
                    if fps > 0 { summary.append(frameRate(Double(fps))) }
                    why = why ?? videoWhy(codec: codec, bitrate: bitrate, width: w, height: h, fps: Double(fps))
                }
            } else if type == .audio {
                audioCount += 1
                lines += ["", audioCount == 1 ? "Audio" : "Audio \(audioCount)"]
                lines.append("  Codec: \(codec)")
                var bitDepth = 0
                var bitrate = bitrate
                if let fd = formats.first, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee {
                    if asbd.mChannelsPerFrame > 0 { lines.append("  Channels: \(channels(Int(asbd.mChannelsPerFrame)))") }
                    if asbd.mSampleRate > 0 { lines.append("  Sample rate: \(String(format: "%g", asbd.mSampleRate / 1000)) kHz") }
                    bitDepth = Int(asbd.mBitsPerChannel)
                    // WAV and AIFF often report no data rate; for PCM it follows from the format.
                    if bitrate <= 0 && codec.hasPrefix("PCM") && bitDepth > 0 {
                        bitrate = asbd.mSampleRate * Double(asbd.mChannelsPerFrame) * Double(bitDepth)
                    }
                }
                // A file with one audio track and nothing else: its rate is the file's.
                if bitrate <= 0 && tracks.count == 1 { bitrate = overall }
                let lossless = codec.hasPrefix("PCM") || codec == "Apple Lossless" || codec == "FLAC"
                if lossless && bitDepth > 0 { lines.append("  Bit depth: \(bitDepth)-bit") }
                if bitrate > 0 { lines.append("  Bitrate: \(rate(bitrate))") }
                if videoCount == 0 && audioCount == 1 { summary.append(codec) }
                if audioCount == 1 && why == nil && bitrate >= 700_000 && lossless {
                    why = codec.hasPrefix("PCM")
                        ? "The audio is uncompressed (\(rate(bitrate))); as AAC (M4A) it would be about 5 to 10 times smaller."
                        : "The audio is lossless (\(rate(bitrate))); as AAC (M4A) it would be about 3 to 5 times smaller."
                }
            } else {
                others.append(trackTypeName(type))
            }
        }
        if !others.isEmpty { lines += ["", "Other tracks: \(others.joined(separator: ", "))"] }
        if let why { lines += ["", "Why it's large: \(why)"] }
        summary.append(TimeCode.format(duration))
        return Report(text: lines.joined(separator: "\n") + "\n", summary: summary.joined(separator: " · "))
    }

    /// One plain sentence when the video spends far more bits than it needs to look good.
    static func videoWhy(codec: String, bitrate: Double, width: Int, height: Int, fps: Double) -> String? {
        if codec.hasPrefix("ProRes") {
            return "It's \(codec), an editing format many times bigger than H.264 or HEVC. Compress Video makes a much smaller copy for sharing."
        }
        guard bitrate > 0, width > 0, height > 0 else { return nil }
        let bpp = bitrate / (Double(width * height) * max(1, fps))
        let efficient = codec.hasPrefix("HEVC") || codec == "AV1" || codec == "VP9"
        guard bpp > (efficient ? 0.14 : 0.2) else { return nil }
        return "The video bitrate (\(rate(bitrate))) is high for \(width)×\(height) at \(frameRate(fps)); Compress Video can make it several times smaller with little visible change."
    }

    // MARK: Formatting

    static func rate(_ bps: Double) -> String {
        bps >= 1_000_000 ? String(format: "%.1f Mbps", bps / 1_000_000) : "\(Int((bps / 1000).rounded())) kbps"
    }

    static func frameRate(_ fps: Double) -> String {
        abs(fps - fps.rounded()) < 0.01 ? "\(Int(fps.rounded())) fps" : String(format: "%.2f fps", fps)
    }

    static func channels(_ n: Int) -> String {
        switch n {
        case 1: return "Mono"
        case 2: return "Stereo"
        case 6: return "5.1 surround"
        case 8: return "7.1 surround"
        default: return "\(n) channels"
        }
    }

    static func resolutionName(_ w: Int, _ h: Int) -> String {
        switch min(w, h) {
        case 2160: return " (4K)"
        case 1440: return " (1440p)"
        case 1080: return " (1080p)"
        case 720: return " (720p)"
        case 480: return " (480p)"
        default: return ""
        }
    }

    static func containerName(_ url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        let name = UTType(filenameExtension: ext)?.localizedDescription ?? ext.uppercased()
        return ext.isEmpty ? name : "\(name) (.\(ext))"
    }

    static func trackTypeName(_ type: AVMediaType) -> String {
        switch type {
        case .subtitle: return "Subtitles"
        case .closedCaption: return "Closed captions"
        case .timecode: return "Timecode"
        case .metadata: return "Metadata"
        case .text: return "Text"
        default: return type.rawValue
        }
    }

    static func fourCCString(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((code >> UInt32($0)) & 0xFF) }
        guard bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) else { return String(format: "0x%08X", code) }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func codecName(_ code: FourCharCode) -> String {
        let s = fourCCString(code)
        switch s {
        case "avc1", "avc3": return "H.264"
        case "hvc1", "hev1": return "HEVC (H.265)"
        case "dvh1", "dvhe": return "HEVC (Dolby Vision)"
        case "av01": return "AV1"
        case "vp09": return "VP9"
        case "mp4v": return "MPEG-4 Part 2"
        case "mp1v", "mp2v": return "MPEG-2"
        case "jpeg", "mjpa", "mjpb": return "Motion JPEG"
        case "apch": return "ProRes 422 HQ"
        case "apcn": return "ProRes 422"
        case "apcs": return "ProRes 422 LT"
        case "apco": return "ProRes 422 Proxy"
        case "ap4h": return "ProRes 4444"
        case "ap4x": return "ProRes 4444 XQ"
        case "aprn", "aprh": return "ProRes RAW"
        case "aac ": return "AAC"
        case "aach": return "HE-AAC"
        case "aacp": return "HE-AAC v2"
        case ".mp3": return "MP3"
        case ".mp2": return "MP2"
        case "lpcm", "sowt", "twos", "in24", "in32", "fl32", "fl64", "raw ": return "PCM (uncompressed)"
        case "alac": return "Apple Lossless"
        case "flac": return "FLAC"
        case "ac-3": return "Dolby Digital (AC-3)"
        case "ec-3": return "Dolby Digital Plus (E-AC-3)"
        case "opus": return "Opus"
        case "samr": return "AMR"
        case "ulaw", "alaw": return "G.711 (\(s))"
        case "ima4": return "IMA ADPCM"
        default: return s.trimmingCharacters(in: .whitespaces)
        }
    }

    // MARK: Metadata

    static func hasLocation(_ items: [AVMetadataItem]) -> Bool {
        items.contains { item in
            if item.commonKey == .commonKeyLocation { return true }
            let id = item.identifier?.rawValue.lowercased() ?? ""
            return id.contains("location") || id.contains("6709") || id.contains("xyz")
        }
    }

    /// The first non-empty string value among these identifiers.
    static func string(_ items: [AVMetadataItem], _ ids: [AVMetadataIdentifier]) async -> String? {
        for id in ids {
            for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id) {
                if let s = try? await item.load(.stringValue), !s.trimmingCharacters(in: .whitespaces).isEmpty {
                    return s.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        return nil
    }
}
