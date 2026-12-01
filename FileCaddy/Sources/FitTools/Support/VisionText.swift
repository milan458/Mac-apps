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
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = !fast
        if languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.recognitionLanguages = languages
        }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw ToolFailure("Text recognition failed: \(error.localizedDescription)")
        }
        let observations = request.results ?? []
        return observations.compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            return Line(text: top.string, box: obs.boundingBox, confidence: top.confidence)
        }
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
