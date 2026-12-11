import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import FitCore
@testable import FitTools
import FitObjC
import ImageIO
import XCTest

/// Generated audio/video fixtures (no binary files in the repo).
enum AVFixtures {
    /// A short plain grey-blue movie (320×180, made with x264 from a PNG). It carries the PNG's colour
    /// profile but not the usual video colour labels, which Apple's encoder would always add.
    static func withColourProfileOnly(in dir: URL) throws -> URL {
        let text = """
        AAAAFGZ0eXBxdCAgAAACAHF0ICAAAAAId2lkZQAAA1htZGF0AAACrQYF//+p3EXpvebZSLeWLNgg2SPu73gyNjQgLSBjb3JlIDE2NSByMzIyMiBiMzU2MDVh
        IC0gSC4yNjQvTVBFRy00IEFWQyBjb2RlYyAtIENvcHlsZWZ0IDIwMDMtMjAyNSAtIGh0dHA6Ly93d3cudmlkZW9sYW4ub3JnL3gyNjQuaHRtbCAtIG9wdGlv
        bnM6IGNhYmFjPTEgcmVmPTMgZGVibG9jaz0xOjA6MCBhbmFseXNlPTB4MzoweDExMyBtZT1oZXggc3VibWU9NyBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1p
        eGVkX3JlZj0xIG1lX3JhbmdlPTE2IGNocm9tYV9tZT0xIHRyZWxsaXM9MSA4eDhkY3Q9MSBjcW09MCBkZWFkem9uZT0yMSwxMSBmYXN0X3Bza2lwPTEgY2hy
        b21hX3FwX29mZnNldD0tMiB0aHJlYWRzPTYgbG9va2FoZWFkX3RocmVhZHM9MSBzbGljZWRfdGhyZWFkcz0wIG5yPTAgZGVjaW1hdGU9MSBpbnRlcmxhY2Vk
        PTAgYmx1cmF5X2NvbXBhdD0wIGNvbnN0cmFpbmVkX2ludHJhPTAgYmZyYW1lcz0zIGJfcHlyYW1pZD0yIGJfYWRhcHQ9MSBiX2JpYXM9MCBkaXJlY3Q9MSB3
        ZWlnaHRiPTEgb3Blbl9nb3A9MCB3ZWlnaHRwPTIga2V5aW50PTI1MCBrZXlpbnRfbWluPTUgc2NlbmVjdXQ9NDAgaW50cmFfcmVmcmVzaD0wIHJjX2xvb2th
        aGVhZD00MCByYz1jcmYgbWJ0cmVlPTEgY3JmPTIzLjAgcWNvbXA9MC42MCBxcG1pbj0wIHFwbWF4PTY5IHFwc3RlcD00IGlwX3JhdGlvPTEuNDAgYXE9MTox
        LjAwAIAAAAA8ZYiEABP//urj/MrwSsWB1y51WXj7zlQMdJSOAIOM9dnrAAj/g979egSZMs9qBHwAACnBNrLAQmU140uBAAAADUGaJGxBH/61KoAAQsAAAAAK
        QZ5CeIIfAABUwQAAAAoBnmF0Q/8AALuAAAAACgGeY2pD/wAAu4EAAAASQZpmSahBaJlMFPD//qmWAAIHAAAACgGehWpD/wAAu4EAABACbW9vdgAAAGxtdmhk
        AAAAAAAAAAAAAAAAAAAD6AAABXgAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAgAAD250cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAABXgAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAA
        AAAAAAAAAABAAAAAAUAAAAC0AAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAV4AAAQAAABAAAAAA6ibWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAoAAAA
        OAB//wAAAAAALWhkbHIAAAAAbWhscnZpZGUAAAAAAAAAAAAAAAAMVmlkZW9IYW5kbGVyAAAOTW1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACxoZGxyAAAA
        AGRobHJ1cmwgAAAAAAAAAAAAAAAAC0RhdGFIYW5kbGVyAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAN4XN0YmwAAA0Fc3RzZAAAAAAA
        AAABAAAM9WF2YzEAAAAAAAAAAQAAAABGRk1QAAACAAAAAgABQAC0AEgAAABIAAAAAAAAAAEUTGF2YzYzLjEuMTAyIGxpYngyNjQAAAAAAAAAAAAAAAAY//8A
        AAA7YXZjQwFkAAz/4QAeZ2QADKzZQUGfn/8BaAGrEAAAAwAQAAADAKDxQplgAQAGaOvjyyLA/fj4AAAADFRjb2xycHJvZgAADEhMaW5vAhAAAG1udHJSR0Ig
        WFlaIAfOAAIACQAGADEAAGFjc3BNU0ZUAAAAAElFQyBzUkdCAAAAAAAAAAAAAAAAAAD21gABAAAAANMtSFAgIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAEWNwcnQAAAFQAAAAM2Rlc2MAAAGEAAAAbHd0cHQAAAHwAAAAFGJrcHQAAAIEAAAAFHJYWVoAAAIYAAAAFGdYWVoAAAIs
        AAAAFGJYWVoAAAJAAAAAFGRtbmQAAAJUAAAAcGRtZGQAAALEAAAAiHZ1ZWQAAANMAAAAhnZpZXcAAAPUAAAAJGx1bWkAAAP4AAAAFG1lYXMAAAQMAAAAJHRl
        Y2gAAAQwAAAADHJUUkMAAAQ8AAAIDGdUUkMAAAQ8AAAIDGJUUkMAAAQ8AAAIDHRleHQAAAAAQ29weXJpZ2h0IChjKSAxOTk4IEhld2xldHQtUGFja2FyZCBD
        b21wYW55AABkZXNjAAAAAAAAABJzUkdCIElFQzYxOTY2LTIuMQAAAAAAAAAAAAAAEnNSR0IgSUVDNjE5NjYtMi4xAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABYWVogAAAAAAAA81EAAQAAAAEWzFhZWiAAAAAAAAAAAAAAAAAAAAAAWFlaIAAAAAAAAG+iAAA49QAAA5BYWVog
        AAAAAAAAYpkAALeFAAAY2lhZWiAAAAAAAAAkoAAAD4QAALbPZGVzYwAAAAAAAAAWSUVDIGh0dHA6Ly93d3cuaWVjLmNoAAAAAAAAAAAAAAAWSUVDIGh0dHA6
        Ly93d3cuaWVjLmNoAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGRlc2MAAAAAAAAALklFQyA2MTk2Ni0yLjEgRGVmYXVs
        dCBSR0IgY29sb3VyIHNwYWNlIC0gc1JHQgAAAAAAAAAAAAAALklFQyA2MTk2Ni0yLjEgRGVmYXVsdCBSR0IgY29sb3VyIHNwYWNlIC0gc1JHQgAAAAAAAAAA
        AAAAAAAAAAAAAAAAAABkZXNjAAAAAAAAACxSZWZlcmVuY2UgVmlld2luZyBDb25kaXRpb24gaW4gSUVDNjE5NjYtMi4xAAAAAAAAAAAAAAAsUmVmZXJlbmNl
        IFZpZXdpbmcgQ29uZGl0aW9uIGluIElFQzYxOTY2LTIuMQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAdmlldwAAAAAAE6T+ABRfLgAQzxQAA+3MAAQTCwAD
        XJ4AAAABWFlaIAAAAAAATAlWAFAAAABXH+dtZWFzAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAACjwAAAAJzaWcgAAAAAENSVCBjdXJ2AAAAAAAABAAAAAAF
        AAoADwAUABkAHgAjACgALQAyADcAOwBAAEUASgBPAFQAWQBeAGMAaABtAHIAdwB8AIEAhgCLAJAAlQCaAJ8ApACpAK4AsgC3ALwAwQDGAMsA0ADVANsA4ADl
        AOsA8AD2APsBAQEHAQ0BEwEZAR8BJQErATIBOAE+AUUBTAFSAVkBYAFnAW4BdQF8AYMBiwGSAZoBoQGpAbEBuQHBAckB0QHZAeEB6QHyAfoCAwIMAhQCHQIm
        Ai8COAJBAksCVAJdAmcCcQJ6AoQCjgKYAqICrAK2AsECywLVAuAC6wL1AwADCwMWAyEDLQM4A0MDTwNaA2YDcgN+A4oDlgOiA64DugPHA9MD4APsA/kEBgQT
        BCAELQQ7BEgEVQRjBHEEfgSMBJoEqAS2BMQE0wThBPAE/gUNBRwFKwU6BUkFWAVnBXcFhgWWBaYFtQXFBdUF5QX2BgYGFgYnBjcGSAZZBmoGewaMBp0GrwbA
        BtEG4wb1BwcHGQcrBz0HTwdhB3QHhgeZB6wHvwfSB+UH+AgLCB8IMghGCFoIbgiCCJYIqgi+CNII5wj7CRAJJQk6CU8JZAl5CY8JpAm6Cc8J5Qn7ChEKJwo9
        ClQKagqBCpgKrgrFCtwK8wsLCyILOQtRC2kLgAuYC7ALyAvhC/kMEgwqDEMMXAx1DI4MpwzADNkM8w0NDSYNQA1aDXQNjg2pDcMN3g34DhMOLg5JDmQOfw6b
        DrYO0g7uDwkPJQ9BD14Peg+WD7MPzw/sEAkQJhBDEGEQfhCbELkQ1xD1ERMRMRFPEW0RjBGqEckR6BIHEiYSRRJkEoQSoxLDEuMTAxMjE0MTYxODE6QTxRPl
        FAYUJxRJFGoUixStFM4U8BUSFTQVVhV4FZsVvRXgFgMWJhZJFmwWjxayFtYW+hcdF0EXZReJF64X0hf3GBsYQBhlGIoYrxjVGPoZIBlFGWsZkRm3Gd0aBBoq
        GlEadxqeGsUa7BsUGzsbYxuKG7Ib2hwCHCocUhx7HKMczBz1HR4dRx1wHZkdwx3sHhYeQB5qHpQevh7pHxMfPh9pH5Qfvx/qIBUgQSBsIJggxCDwIRwhSCF1
        IaEhziH7IiciVSKCIq8i3SMKIzgjZiOUI8Ij8CQfJE0kfCSrJNolCSU4JWgllyXHJfcmJyZXJocmtyboJxgnSSd6J6sn3CgNKD8ocSiiKNQpBik4KWspnSnQ
        KgIqNSpoKpsqzysCKzYraSudK9EsBSw5LG4soizXLQwtQS12Last4S4WLkwugi63Lu4vJC9aL5Evxy/+MDUwbDCkMNsxEjFKMYIxujHyMioyYzKbMtQzDTNG
        M38zuDPxNCs0ZTSeNNg1EzVNNYc1wjX9Njc2cjauNuk3JDdgN5w31zgUOFA4jDjIOQU5Qjl/Obw5+To2OnQ6sjrvOy07azuqO+g8JzxlPKQ84z0iPWE9oT3g
        PiA+YD6gPuA/IT9hP6I/4kAjQGRApkDnQSlBakGsQe5CMEJyQrVC90M6Q31DwEQDREdEikTORRJFVUWaRd5GIkZnRqtG8Ec1R3tHwEgFSEtIkUjXSR1JY0mp
        SfBKN0p9SsRLDEtTS5pL4kwqTHJMuk0CTUpNk03cTiVObk63TwBPSU+TT91QJ1BxULtRBlFQUZtR5lIxUnxSx1MTU19TqlP2VEJUj1TbVShVdVXCVg9WXFap
        VvdXRFeSV+BYL1h9WMtZGllpWbhaB1pWWqZa9VtFW5Vb5Vw1XIZc1l0nXXhdyV4aXmxevV8PX2Ffs2AFYFdgqmD8YU9homH1YklinGLwY0Njl2PrZEBklGTp
        ZT1lkmXnZj1mkmboZz1nk2fpaD9olmjsaUNpmmnxakhqn2r3a09rp2v/bFdsr20IbWBtuW4SbmtuxG8eb3hv0XArcIZw4HE6cZVx8HJLcqZzAXNdc7h0FHRw
        dMx1KHWFdeF2Pnabdvh3VnezeBF4bnjMeSp5iXnnekZ6pXsEe2N7wnwhfIF84X1BfaF+AX5ifsJ/I3+Ef+WAR4CogQqBa4HNgjCCkoL0g1eDuoQdhICE44VH
        hauGDoZyhteHO4efiASIaYjOiTOJmYn+imSKyoswi5aL/IxjjMqNMY2Yjf+OZo7OjzaPnpAGkG6Q1pE/kaiSEZJ6kuOTTZO2lCCUipT0lV+VyZY0lp+XCpd1
        l+CYTJi4mSSZkJn8mmia1ZtCm6+cHJyJnPedZJ3SnkCerp8dn4uf+qBpoNihR6G2oiailqMGo3aj5qRWpMelOKWpphqmi6b9p26n4KhSqMSpN6mpqhyqj6sC
        q3Wr6axcrNCtRK24ri2uoa8Wr4uwALB1sOqxYLHWskuywrM4s660JbSctRO1irYBtnm28Ldot+C4WbjRuUq5wro7urW7LrunvCG8m70VvY++Cr6Evv+/er/1
        wHDA7MFnwePCX8Lbw1jD1MRRxM7FS8XIxkbGw8dBx7/IPci8yTrJuco4yrfLNsu2zDXMtc01zbXONs62zzfPuNA50LrRPNG+0j/SwdNE08bUSdTL1U7V0dZV
        1tjXXNfg2GTY6Nls2fHadtr724DcBdyK3RDdlt4c3qLfKd+v4DbgveFE4cziU+Lb42Pj6+Rz5PzlhOYN5pbnH+ep6DLovOlG6dDqW+rl63Dr++yG7RHtnO4o
        7rTvQO/M8Fjw5fFy8f/yjPMZ86f0NPTC9VD13vZt9vv3ivgZ+Kj5OPnH+lf65/t3/Af8mP0p/br+S/7c/23//wAAABBwYXNwAAABaAAAAasAAAAYc3R0cwAA
        AAAAAAABAAAABwAACAAAAAAUc3RzcwAAAAAAAAABAAAAAQAAAEhjdHRzAAAAAAAAAAcAAAABAAAQAAAAAAEAACgAAAAAAQAAEAAAAAABAAAAAAAAAAEAAAgA
        AAAAAQAAGAAAAAABAAAIAAAAABxzdHNjAAAAAAAAAAEAAAABAAAABwAAAAEAAAAwc3RzegAAAAAAAAAAAAAABwAAAvEAAAARAAAADgAAAA4AAAAOAAAAFgAA
        AA4AAAAUc3RjbwAAAAAAAAABAAAAJAAAAER0YXB0AAAAFGNsZWYAAAAAAQ4AAAC0AAAAAAAUcHJvZgAAAAABDgAAALQAAAAAABRlbm9mAAAAAAFAAAAAtAAA
        AAAAIHVkdGEAAAAYqXN3cgAMVcRMYXZmNjMuMS4xMDI=
        """
        let out = dir.appendingPathComponent("profile.mov")
        try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters)).write(to: out)
        return out
    }

    /// Average red, green and blue of the frame at one second.
    static func averageColour(_ url: URL) async throws -> [Double] {
        let image = try await AVAssetImageGenerator(asset: AVURLAsset(url: url)).image(at: CMTime(value: 1, timescale: 1)).image
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return px.prefix(3).map(Double.init)
    }

    /// A 1280×720, 30 fps H.264 movie with a moving pattern and (optionally) a mono AAC sine tone.
    /// `marked` draws a white left half and a black right half instead (to check rotations and flips);
    /// `keyFrameInterval` sets the frames between keyframes (passthrough cuts snap to them).
    static func movie(in dir: URL, name: String = "clip.mov", seconds: Double = 3, width: Int = 1280, height: Int = 720,
                      fps: Int32 = 30, audio: Bool = true, marked: Bool = false, keyFrameInterval: Int? = nil) async throws -> URL {
        // Once a movie with sound has stalled, later ones will too: skip at once instead of waiting again.
        if audio, let reason = audioStall { throw XCTSkip(reason) }
        let url = dir.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: name.hasSuffix(".mp4") ? .mp4 : .mov)
        var compression: [String: Any] = [AVVideoAverageBitRateKey: 8_000_000]
        if let keyFrameInterval { compression[AVVideoMaxKeyFrameIntervalKey] = keyFrameInterval }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
        ])
        videoIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(videoIn)

        var audioIn: AVAssetWriterInput?
        if audio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
            ])
            a.expectsMediaDataInRealTime = false
            writer.add(a)
            audioIn = a
        }

        XCTAssertTrue(writer.startWriting(), "fixture writer: \(String(describing: writer.error))")
        writer.startSession(atSourceTime: .zero)

        let totalFrames = Int(seconds * Double(fps))
        let sampleRate = 44_100
        let audioChunk = sampleRate / 10 // 0.1 s
        let totalAudio = Int(seconds * Double(sampleRate))
        var audioWritten = 0
        var frame = 0
        let deadline = Date().addingTimeInterval(45)

        // Interleave: audio up to the next frame's time, then the frame; whichever input is ready.
        while frame < totalFrames || (audioIn != nil && audioWritten < totalAudio) {
            if writer.status == .failed {
                // CI macOS VMs have no working video encoder; skip there rather than hang.
                throw XCTSkip("Video encoding isn't available on this machine: \(writer.error?.localizedDescription ?? "writer failed")")
            }
            guard Date() < deadline else {
                let reason = "Writing the sample video stalled (writer status \(writer.status.rawValue)); this machine likely can't encode video."
                if audio { audioStall = reason }
                throw XCTSkip(reason)
            }
            let frameTime = Double(frame) / Double(fps)
            let audioLeft = audioIn != nil && audioWritten < totalAudio
            let audioDue = audioLeft && (Double(audioWritten) / Double(sampleRate) <= frameTime || frame >= totalFrames)
            var progressed = false
            if audioDue, let audioIn, audioIn.isReadyForMoreMediaData {
                let count = min(audioChunk, totalAudio - audioWritten)
                XCTAssertTrue(audioIn.append(try sineBuffer(startFrame: audioWritten, count: count, sampleRate: sampleRate)))
                audioWritten += count
                progressed = true
            } else if frame < totalFrames, videoIn.isReadyForMoreMediaData {
                var buffer: CVPixelBuffer?
                if let pool = adaptor.pixelBufferPool {
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                } else {
                    // Some VMs never create the adaptor's pool; make the buffer directly.
                    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                        [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
                }
                guard let pb = buffer else { throw ToolFailure("fixture pixel buffer") }
                if marked { fillMarked(pb) } else { fill(pb, frame: frame) }
                XCTAssertTrue(adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)))
                frame += 1
                progressed = true
            } else if audioLeft, let audioIn, audioIn.isReadyForMoreMediaData {
                let count = min(audioChunk, totalAudio - audioWritten)
                XCTAssertTrue(audioIn.append(try sineBuffer(startFrame: audioWritten, count: count, sampleRate: sampleRate)))
                audioWritten += count
                progressed = true
            }
            if !progressed { try await Task.sleep(nanoseconds: 2_000_000) }
        }
        videoIn.markAsFinished()
        audioIn?.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "fixture writer: \(String(describing: writer.error))")
        return url
    }

    /// Set when a movie with sound stalled (CI VMs); movies without sound still work there.
    static var audioStall: String?

    /// A noisy BGRA strip two frames wide, built once. Rows are copied from it at shifting offsets,
    /// which keeps frames hard to compress (like real video) while staying fast in debug builds.
    static let noiseStrip: [UInt8] = {
        let pixels = 1280 * 2 * 2
        var out = [UInt8](repeating: 255, count: pixels * 4)
        var rng: UInt32 = 12_345
        for i in 0..<pixels {
            for c in 0..<3 {
                rng = rng &* 1_664_525 &+ 1_013_904_223
                out[i * 4 + c] = UInt8(truncatingIfNeeded: rng >> 24)
            }
        }
        return out
    }()

    static func fill(_ pb: CVPixelBuffer, frame: Int) {
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let width = CVPixelBufferGetWidth(pb), height = CVPixelBufferGetHeight(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        let rowBytes = width * 4
        let stripPixels = noiseStrip.count / 4
        noiseStrip.withUnsafeBytes { strip in
            for y in 0..<height {
                let offset = ((y &* 37 &+ frame &* 101) % max(1, stripPixels - width)) * 4
                memcpy(base + y * bytesPerRow, strip.baseAddress! + offset, min(rowBytes, strip.count - offset))
            }
        }
    }

    /// White left half, black right half.
    static func fillMarked(_ pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let width = CVPixelBufferGetWidth(pb), height = CVPixelBufferGetHeight(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        for y in 0..<height {
            let row = (base + y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let v: UInt8 = x < width / 2 ? 255 : 0
                row[x * 4] = v
                row[x * 4 + 1] = v
                row[x * 4 + 2] = v
                row[x * 4 + 3] = 255
            }
        }
    }

    /// 16-bit mono PCM sine tone (440 Hz) as a CMSampleBuffer.
    static func sineBuffer(startFrame: Int, count: Int, sampleRate: Int) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Float64(sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        var samples = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(startFrame + i) / Double(sampleRate)
            samples[i] = Int16(sin(2 * .pi * 440 * t) * 12_000)
        }
        let bytes = count * 2
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
                                           blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                           dataLength: bytes, flags: 0, blockBufferOut: &block)
        guard let block, let format else { throw ToolFailure("fixture audio buffer") }
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
        }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: count,
            presentationTimeStamp: CMTime(value: CMTimeValue(startFrame), timescale: CMTimeScale(sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &sample)
        guard let sample else { throw ToolFailure("fixture audio sample") }
        return sample
    }

    /// A 3-second stereo 44.1 kHz 16-bit WAV with a sine tone.
    static func wav(in dir: URL, name: String = "tone.wav", seconds: Double = 3,
                    sampleRate: Double = 44_100, channels: Int = 2) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let frames = AVAudioFrameCount(seconds * sampleRate)
        do {
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
            buffer.frameLength = frames
            let channels = buffer.floatChannelData!
            for c in 0..<Int(file.processingFormat.channelCount) {
                for i in 0..<Int(frames) {
                    channels[c][i] = Float(sin(2 * .pi * 440 * Double(i) / sampleRate) * 0.4)
                }
            }
            try file.write(from: buffer)
        } // file closes when it goes out of scope
        return url
    }

    static func duration(_ url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }
}

final class AVToolsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = try Fixtures.folder()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func movie(audio: Bool = true) async throws -> URL {
        try await AVFixtures.movie(in: dir, audio: audio)
    }

    func testCompressVideoStrongIsSmaller() async throws {
        let input = try await movie()
        let outcomes = try await runTool("compress-video", [input], into: dir, set: ["quality=strong"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThan(report.outputBytes, report.inputBytes)
        let tracks = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertNotNil(report.detail)
    }

    func testCompressVideoFitsUnderTarget() async throws {
        let input = try await movie()
        let outcomes = try await runTool("compress-video", [input], into: dir, set: ["fitUnder=300KB"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertLessThanOrEqual(report.outputBytes, 300_000, "notes: \(report.notes)")
    }

    func testReencodingKeepsColoursWithOnlyAColourProfile() async throws {
        _ = try await movie(audio: false) // skips where this machine can't encode video
        let source = try await MediaSource.load(AVFixtures.withColourProfileOnly(in: dir))
        XCTAssertEqual(source.video?.hasOnlyColorProfile, true)
        let output = dir.appendingPathComponent("out.mp4")
        let settings = VideoEncodeSettings(videoBitrate: 1_000_000, outputSize: CGSize(width: 320, height: 180), frameRate: 5, audioBitrate: nil)
        try await VideoTranscoder.transcode(source, to: output, settings: settings) { _ in }
        let before = try await AVFixtures.averageColour(source.url)
        let after = try await AVFixtures.averageColour(output)
        for (b, a) in zip(before, after) { XCTAssertEqual(b, a, accuracy: 8, "\(before) became \(after)") }
    }

    func testCompressVideoSkipsWhenAlreadyUnderTarget() async throws {
        let input = try await movie()
        let outcomes = try await runTool("compress-video", [input], into: dir, set: ["fitUnder=imessage"])
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    func testConvertToCompatibleMP4() async throws {
        let input = try await movie()
        let outcomes = try await runTool("convert-video", [input], into: dir, preset: "Make compatible (H.264 MP4)")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "mp4")
        let asset = AVURLAsset(url: report.saved[0])
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let playable = try await asset.load(.isPlayable)
        XCTAssertTrue(playable)
    }

    func testFastConvertRewrapsLosslessly() async throws {
        let input = try await movie()
        let outcomes = try await runTool("convert-video", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "mp4")
    }

    func testTrimKeepsSection() async throws {
        let input = try await movie()
        let outcomes = try await runTool("trim", [input], into: dir, set: ["start=1", "end=2"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertGreaterThan(d, 0.8)
        XCTAssertLessThanOrEqual(d, 1.5) // passthrough may keep up to a keyframe extra
    }

    func testTrimWholeFileIsSkipped() async throws {
        let input = try await movie()
        let outcomes = try await runTool("trim", [input], into: dir)
        XCTAssertTrue(outcomes.first?.isSkipped ?? false, "\(outcomes)")
    }

    func testTrimWav() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("trim", [input], into: dir, set: ["trimStart=1"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 2, accuracy: 0.05)
    }

    func testResizeCropSquare() async throws {
        let input = try await movie(audio: false)
        let outcomes = try await runTool("resize-crop-video", [input], into: dir, preset: "Square 1:1")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        let tracks = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, size.height)
        XCTAssertEqual(size.height, 720)
    }

    func testResizeToVerticalKeepsWholePicture() async throws {
        // A 1280×720 landscape clip becomes 720×1280: the whole picture across the middle, blurred copy above and below.
        let input = try await movie(audio: false)
        let outcomes = try await runTool("resize-crop-video", [input], into: dir, preset: "Vertical 9:16")
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertTrue(report.saved[0].lastPathComponent.contains("-vertical"), report.saved[0].lastPathComponent)
        let asset = AVURLAsset(url: report.saved[0])
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, 720)
        XCTAssertEqual(size.height, 1280)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3, accuracy: 0.2)

        // Cropped and black-bar versions still work.
        let cropped = try await runTool("resize-crop-video", [input], into: dir, preset: "Vertical 9:16, cropped")
        let croppedURL = try XCTUnwrap(cropped.first?.report, "\(cropped)").saved[0]
        let croppedTracks = try await AVURLAsset(url: croppedURL).loadTracks(withMediaType: .video)
        let croppedTrack = try XCTUnwrap(croppedTracks.first)
        let croppedSize = try await croppedTrack.load(.naturalSize)
        XCTAssertEqual(croppedSize.height, 720)
        XCTAssertLessThan(croppedSize.width, 410)
        let bars = try await runTool("resize-crop-video", [input], into: dir, set: ["aspect=1:1", "fill=bars"])
        let barsURL = try XCTUnwrap(bars.first?.report, "\(bars)").saved[0]
        let barsTracks = try await AVURLAsset(url: barsURL).loadTracks(withMediaType: .video)
        let barsTrack = try XCTUnwrap(barsTracks.first)
        let barsSize = try await barsTrack.load(.naturalSize)
        XCTAssertEqual(barsSize.width, 720)
        XCTAssertEqual(barsSize.height, 720)
    }

    func testWholePictureFrameSize() throws {
        var o = ResizeCropVideoTool.Options()
        o.aspect = .vertical; o.fill = .blur
        let display = CGSize(width: 1920, height: 1080)
        let crop = try ResizeCropVideoTool.cropRect(display: display, options: o)
        XCTAssertEqual(crop, CGRect(origin: .zero, size: display), "nothing is cut off")
        XCTAssertEqual(ResizeCropVideoTool.outputSize(display: display, options: o, crop: crop), CGSize(width: 1080, height: 1920))
        o.maxShortSide = 720
        XCTAssertEqual(ResizeCropVideoTool.outputSize(display: display, options: o, crop: crop), CGSize(width: 720, height: 1280))
        o.aspect = .widescreen; o.maxShortSide = nil
        let tall = CGSize(width: 1080, height: 1920)
        XCTAssertEqual(ResizeCropVideoTool.outputSize(display: tall, options: o, crop: CGRect(origin: .zero, size: tall)),
                       CGSize(width: 1920, height: 1080))
    }

    func testCropFollowsShapePositionAndZoom() throws {
        let display = CGSize(width: 1920, height: 1080)
        var o = ResizeCropVideoTool.Options()
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(origin: .zero, size: display))
        o.aspect = .vertical
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(x: 656.25, y: 0, width: 607.5, height: 1080))
        o.focusX = 0
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o).minX, 0)
        o.focusX = 1
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o).maxX, 1920)
        o.focusX = 0.5; o.zoom = 0.5
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(x: 808.125, y: 270, width: 303.75, height: 540))
        // A free rectangle left over from before is ignored by fixed shapes.
        o.cropX = 0; o.cropY = 0; o.cropWidth = 0.25; o.cropHeight = 0.25
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o).width, 303.75)
        o.aspect = .free
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(x: 0, y: 0, width: 480, height: 270))
        XCTAssertEqual(ResizeCropVideoTool.outputSize(display: display, options: o, crop: CGRect(x: 0, y: 0, width: 480, height: 270)),
                       CGSize(width: 480, height: 270), "never upscaled")
        o.cropX = nil
        XCTAssertEqual(try ResizeCropVideoTool.cropRect(display: display, options: o), CGRect(origin: .zero, size: display))
        o.aspect = .square; o.zoom = 0
        XCTAssertThrowsError(try ResizeCropVideoTool.cropRect(display: display, options: o))
    }

    func testVideoToGIF() async throws {
        let input = try await movie(audio: false)
        let outcomes = try await runTool("video-to-gif", [input], into: dir, set: ["width=480"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "gif")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(report.saved[0] as CFURL, nil))
        XCTAssertGreaterThan(CGImageSourceGetCount(source), 1)
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        XCTAssertEqual((props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 480)
    }

    func testExtractAudioM4A() async throws {
        let input = try await movie()
        let outcomes = try await runTool("extract-audio", [input], into: dir)
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "m4a")
        let audio = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .audio)
        XCTAssertFalse(audio.isEmpty)
        let video = try await AVURLAsset(url: report.saved[0]).loadTracks(withMediaType: .video)
        XCTAssertTrue(video.isEmpty)
    }

    func testExtractAudioWav() async throws {
        let input = try await movie()
        let outcomes = try await runTool("extract-audio", [input], into: dir, set: ["format=wav"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "wav")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 3, accuracy: 0.2)
    }

    func testConvertAudioWavToFlacAndM4A() async throws {
        let input = try AVFixtures.wav(in: dir)
        for format in ["flac", "m4a"] {
            let outcomes = try await runTool("convert-audio", [input], into: dir, set: ["format=\(format)"])
            let report = try XCTUnwrap(outcomes.first?.report, "\(format): \(outcomes)")
            XCTAssertEqual(report.saved[0].pathExtension, format)
            XCTAssertLessThan(report.outputBytes, report.inputBytes, format)
            let d = try await AVFixtures.duration(report.saved[0])
            XCTAssertEqual(d, 3, accuracy: 0.15, format)
        }
    }

    /// 22 kHz mono (voice recordings, `say` output) can't take 256 kbps AAC; the encoder used to refuse the file.
    func testConvertAudioLowSampleRateMonoToM4A() async throws {
        let input = try AVFixtures.wav(in: dir, name: "voice.wav", sampleRate: 22_050, channels: 1)
        let outcomes = try await runTool("convert-audio", [input], into: dir, set: ["format=m4a"])
        let report = try XCTUnwrap(outcomes.first?.report, "\(outcomes)")
        XCTAssertEqual(report.saved[0].pathExtension, "m4a")
        let d = try await AVFixtures.duration(report.saved[0])
        XCTAssertEqual(d, 3, accuracy: 0.15)
    }

    func testExporterExceptionBecomesAnError() {
        let reason = FCExceptionCatcher.run {
            NSException(name: .invalidArgumentException, reason: "test reason", userInfo: nil).raise()
        }
        XCTAssertEqual(reason, "NSInvalidArgumentException: test reason")
        XCTAssertNil(FCExceptionCatcher.run {})
    }

    func testConvertAudioToMP3ExplainsWhy() async throws {
        let input = try AVFixtures.wav(in: dir)
        let outcomes = try await runTool("convert-audio", [input], into: dir, set: ["format=mp3"])
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("MP3"), failure.message)
    }

    func testBrokenVideoFailsWithReason() async throws {
        let input = try Fixtures.broken(in: dir, name: "broken.mp4")
        let outcomes = try await runTool("compress-video", [input], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertFalse(failure.message.isEmpty)
    }

    func testMKVNeedsFFmpegMessage() async throws {
        let input = try Fixtures.broken(in: dir, name: "movie.mkv")
        let outcomes = try await runTool("convert-video", [input], into: dir)
        let failure = try XCTUnwrap(outcomes.first?.failure, "\(outcomes)")
        XCTAssertTrue(failure.message.contains("ffmpeg"), failure.message)
    }
}
