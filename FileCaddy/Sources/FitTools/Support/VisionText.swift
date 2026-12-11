import CoreGraphics
import Foundation
import FitCore
import Vision

/// On-device text recognition (Vision). Used by Extract Text and Make PDF Searchable.
public enum VisionText {
    public struct Line: Sendable {
        public let text: String
        /// Normalised to the image (0…1), origin bottom-left, as Vision reports it.
        public let box: CGRect
        public let confidence: Float
    }

    /// Recognises text lines in reading order. `languages` are BCP-47 codes ("en-US", "de-DE");
    /// empty means detect automatically.
    public static func recognize(_ image: CGImage, languages: [String] = [], fast: Bool = false) throws -> [Line] {
        try observations(image, languages: languages, fast: fast).compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            return Line(text: top.string, box: obs.boundingBox, confidence: top.confidence)
        }
    }

    /// Vision's own results, for callers that need where part of a line is (Redact Image).
    /// `languageCorrection` nil = on unless `fast`.
    static func observations(_ image: CGImage, languages: [String] = [], fast: Bool = false,
                             languageCorrection: Bool? = nil) throws -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = languageCorrection ?? !fast
        if languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = languages
        }
        let handler = VNImageRequestHandler(cgImage: onWhite(image), options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ToolFailure("Text recognition failed: \(error.localizedDescription)")
        }
        return request.results ?? []
    }

    /// Text recognition reads transparent pixels as black, so dark text on a transparent background
    /// (PNG exports, screenshots of documents) comes out invisible. Put such images on white first.
    static func onWhite(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage() ?? image
    }

    /// Joins lines into plain text, starting a new paragraph where there's a large vertical gap.
    public static func plainText(_ lines: [Line]) -> String {
        var out = ""
        var previous: Line?
        for line in lines {
            if let p = previous {
                let gap = p.box.minY - line.box.maxY
                out += gap > p.box.height * 1.2 ? "\n\n" : "\n"
            }
            out += line.text
            previous = line
        }
        return out
    }

    /// Languages this Mac can recognise.
    public static func supportedLanguages() -> [String] {
        (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? ["en-US"]
    }
}
