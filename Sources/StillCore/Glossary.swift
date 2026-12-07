import Foundation

public struct Glossary: Sendable {
    public static let template = """
    # Still glossary. One term on each line:
    # Correct term = what Still writes by mistake, another mistake
    # Still replaces whole words only and ignores letter case.
    # The glossary applies to meetings that are transcribed after you save this file.

    """

    private let terms: [String: String]

    public init(_ text: String) {
        var terms: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let sides = line.split(separator: "=", maxSplits: 1)
            guard sides.count == 2 else { continue }
            let term = sides[0].trimmingCharacters(in: .whitespaces)
            for mistake in sides[1].split(separator: ",") {
                let mistake = mistake.trimmingCharacters(in: .whitespaces).lowercased()
                if !mistake.isEmpty, !term.isEmpty { terms[mistake] = term }
            }
        }
        self.terms = terms
    }

    public func corrected(_ text: String) -> String {
        guard !terms.isEmpty else { return text }
        let mistakes = terms.keys
            .sorted { ($0.count, $0) > ($1.count, $1) }
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        guard let pattern = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(?:\(mistakes))(?![\\p{L}\\p{N}])", options: .caseInsensitive)
        else { return text }
        var result = text
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result), let term = terms[result[range].lowercased()] else { continue }
            result.replaceSubrange(range, with: term)
        }
        return result
    }

    public func corrected(_ phrases: [Phrase]) -> [Phrase] {
        phrases.map { Phrase(speaker: $0.speaker, start: $0.start, end: $0.end, text: corrected($0.text)) }
    }
}
