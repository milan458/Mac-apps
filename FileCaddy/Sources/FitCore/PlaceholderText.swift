import Foundation

/// Lorem ipsum and placeholder sizes for Lorem Ipsum & Placeholders.
public enum LoremIpsum {
    public enum Unit: String, Codable, Sendable, CaseIterable {
        case paragraphs, sentences, words
    }

    /// The classic opening, used when `startWithLorem` is on.
    public static let opening = "Lorem ipsum dolor sit amet, consectetur adipiscing elit"

    /// The usual lorem ipsum vocabulary (from Cicero's De finibus, as typesetters scrambled it).
    public static let vocabulary: [String] = """
    lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore \
    magna aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo \
    consequat duis aute irure in reprehenderit voluptate velit esse cillum fugiat nulla pariatur excepteur sint \
    occaecat cupidatat non proident sunt culpa qui officia deserunt mollit anim id est laborum curabitur pretium \
    tincidunt lacus nunc vitae augue integer nec odio praesent libero mauris massa vestibulum lacinia arcu eget \
    nulla class aptent taciti sociosqu litora torquent per conubia nostra inceptos himenaeos morbi lectus risus \
    iaculis vel suscipit quis luctus non felis maecenas mattis donec fermentum pellentesque malesuada ultrices \
    sapien quisque cursus metus semper porta viverra nibh sagittis accumsan purus mi ornare
    """.split(separator: " ").map(String.init)

    /// A small seeded generator, so tests (and a "same text again" seed) are repeatable.
    public struct Generator: RandomNumberGenerator, Sendable {
        private var state: UInt64
        public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        public mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// `count` paragraphs, sentences or words. Words come back as one paragraph; sentences as
    /// paragraphs of up to five. Seed 0 means different text every time.
    public static func make(_ unit: Unit, count: Int, startWithLorem: Bool, seed: UInt64 = 0) -> [String] {
        var rng = Generator(seed: seed == 0 ? UInt64.random(in: 1...UInt64.max) : seed)
        let n = max(1, count)
        switch unit {
        case .words:
            var words: [String] = []
            if startWithLorem { words = opening.replacingOccurrences(of: ",", with: "").lowercased().split(separator: " ").map(String.init) }
            while words.count < n { words.append(vocabulary[Int.random(in: 0..<vocabulary.count, using: &rng)]) }
            words = Array(words.prefix(n))
            return [capitalised(words.joined(separator: " ")) + "."]
        case .sentences:
            var sentences: [String] = []
            for i in 0..<n { sentences.append(i == 0 && startWithLorem ? opening + "." : sentence(using: &rng)) }
            var paragraphs: [String] = []
            var i = 0
            while i < sentences.count {
                paragraphs.append(sentences[i..<min(i + 5, sentences.count)].joined(separator: " "))
                i += 5
            }
            return paragraphs
        case .paragraphs:
            var paragraphs: [String] = []
            for p in 0..<n {
                let length = Int.random(in: 4...7, using: &rng)
                var sentences: [String] = []
                for s in 0..<length { sentences.append(p == 0 && s == 0 && startWithLorem ? opening + "." : sentence(using: &rng)) }
                paragraphs.append(sentences.joined(separator: " "))
            }
            return paragraphs
        }
    }

    static func sentence<G: RandomNumberGenerator>(using rng: inout G) -> String {
        let length = Int.random(in: 6...14, using: &rng)
        var words: [String] = []
        var previous = ""
        while words.count < length {
            let w = vocabulary[Int.random(in: 0..<vocabulary.count, using: &rng)]
            if w == previous { continue }
            words.append(w)
            previous = w
        }
        // A comma in longer sentences, as real text has.
        if length >= 9 {
            let at = Int.random(in: 3...(length - 4), using: &rng)
            words[at] += ","
        }
        return capitalised(words.joined(separator: " ")) + "."
    }

    static func capitalised(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }

    public static func wordCount(_ paragraphs: [String]) -> Int {
        paragraphs.reduce(0) { $0 + $1.split(whereSeparator: { $0 == " " || $0 == "\n" }).count }
    }

    /// A plain HTML page with one <p> per paragraph.
    public static func html(_ paragraphs: [String], title: String) -> String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        var out = "<!DOCTYPE html>\n<html lang=\"la\">\n<head>\n<meta charset=\"utf-8\">\n<title>\(escape(title))</title>\n</head>\n<body>\n"
        for p in paragraphs { out += "<p>\(escape(p))</p>\n" }
        return out + "</body>\n</html>\n"
    }
}

/// Image sizes typed as "1200x630, 1080×1080; 64" (a single number is a square).
public enum PlaceholderSizes {
    public static let maxSide = 10_000

    public struct Size: Sendable, Hashable {
        public var width: Int
        public var height: Int
        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }

        /// "1200 × 630".
        public var label: String { "\(width) × \(height)" }
    }

    /// Every size in `text`, in order, without repeats. Throws for a size that is out of range or
    /// a part that isn't a size at all.
    public static func parse(_ text: String) throws -> [Size] {
        var sizes: [Size] = []
        let parts = text.lowercased().split(whereSeparator: { ",;\t".contains($0) || $0.isNewline })
        for raw in parts {
            var part = raw.trimmingCharacters(in: .whitespaces)
            if part.isEmpty { continue }
            part = part.replacingOccurrences(of: "px", with: "").replacingOccurrences(of: "×", with: "x")
                .replacingOccurrences(of: "*", with: "x").replacingOccurrences(of: " ", with: "")
            let numbers = part.split(separator: "x", omittingEmptySubsequences: false)
            let size: Size
            if numbers.count == 1, let side = Int(numbers[0]) {
                size = Size(width: side, height: side)
            } else if numbers.count == 2, let w = Int(numbers[0]), let h = Int(numbers[1]) {
                size = Size(width: w, height: h)
            } else {
                throw ToolFailure("“\(raw.trimmingCharacters(in: .whitespaces))” isn't an image size.",
                                  suggestion: "Write sizes like 1200x630, separated by commas.")
            }
            guard (1...maxSide).contains(size.width), (1...maxSide).contains(size.height) else {
                throw ToolFailure("\(size.label) is too big for a placeholder image.",
                                  suggestion: "Each side can be 1 to \(maxSide) pixels.")
            }
            if !sizes.contains(size) { sizes.append(size) }
        }
        return sizes
    }
}
