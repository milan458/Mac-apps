import Foundation
import FitCore

/// The words and built-in patterns (emails, phone numbers, card numbers) to redact, compiled
/// once. Shared by Redact PDF and Redact Image.
struct RedactionMatcher {
    var expressions: [NSRegularExpression] = []
    var cardExpression: NSRegularExpression?
    var phoneDetector: NSDataDetector?
    /// Plain terms for PDFKit's own search, used as a second check (not with whole words).
    var plainTerms: [String] = []
    var findOptions: NSString.CompareOptions = []

    /// `terms` are separated by commas, semicolons or new lines.
    init(terms text: String, matchCase: Bool, wholeWords: Bool, emails: Bool, phoneNumbers: Bool, cardNumbers: Bool) throws {
        let terms = text
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == "\r" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let caseOption: NSRegularExpression.Options = matchCase ? [] : [.caseInsensitive]
        for term in terms {
            // Any run of spaces in a phrase also matches a line break in the text.
            var pattern = term.split(whereSeparator: { $0.isWhitespace })
                .map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: "\\s+")
            if wholeWords { pattern = "(?<![\\p{L}\\p{N}_])" + pattern + "(?![\\p{L}\\p{N}_])" }
            expressions.append(try NSRegularExpression(pattern: pattern, options: caseOption))
        }
        if !wholeWords { plainTerms = terms }
        findOptions = matchCase ? [] : [.caseInsensitive]
        if emails {
            expressions.append(try NSRegularExpression(pattern: "[A-Z0-9._%+-]+@[A-Z0-9-]+(?:\\.[A-Z0-9-]+)*\\.[A-Z]{2,}",
                                                       options: [.caseInsensitive]))
        }
        if cardNumbers {
            cardExpression = try NSRegularExpression(pattern: "(?<!\\d)\\d(?:[ -]?\\d){12,18}(?!\\d)")
        }
        if phoneNumbers {
            phoneDetector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
        }
        guard !expressions.isEmpty || cardExpression != nil || phoneDetector != nil else {
            throw ToolFailure("Nothing to look for.", suggestion: "Type words to redact, or turn on emails, phone numbers or card numbers.")
        }
    }

    func ranges(in text: String) -> [NSRange] {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var result: [NSRange] = []
        for expression in expressions {
            result += expression.matches(in: text, range: all).map(\.range)
        }
        if let cardExpression {
            for m in cardExpression.matches(in: text, range: all) {
                let digits = ns.substring(with: m.range).filter(\.isNumber).compactMap { $0.wholeNumberValue }
                if (13...19).contains(digits.count) && Self.luhn(digits) { result.append(m.range) }
            }
        }
        if let phoneDetector {
            for m in phoneDetector.matches(in: text, range: all) {
                let digits = ns.substring(with: m.range).filter(\.isNumber).count
                if digits >= 7 { result.append(m.range) }
            }
        }
        return result.filter { $0.length > 0 }
    }

    static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            if i % 2 == 1 {
                let x = d * 2
                sum += x > 9 ? x - 9 : x
            } else {
                sum += d
            }
        }
        return sum % 10 == 0
    }
}
