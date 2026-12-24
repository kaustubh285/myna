import Foundation

public struct Replacement: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var from: String
    public var to: String
    public init(id: UUID = UUID(), from: String, to: String) {
        self.id = id
        self.from = from
        self.to = to
    }
}

public enum Replacements {
    /// Applies replacements in a single pass. Matching is case-insensitive, whole-word, tolerant of
    /// extra whitespace, and prefers longer phrases. Replaced text is never matched again.
    public static func apply(_ rules: [Replacement], to text: String) -> String {
        var byKey: [String: String] = [:]
        var patterns: [(length: Int, pattern: String)] = []
        for rule in rules {
            let words = rule.from.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { continue }
            let key = words.joined(separator: " ").lowercased()
            if byKey[key] == nil { // first rule wins
                byKey[key] = rule.to
                patterns.append((key.count, words.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "\\s+")))
            }
        }
        guard !patterns.isEmpty else { return text }
        let alternation = patterns.sorted { $0.length > $1.length }.map(\.pattern).joined(separator: "|")
        let pattern = "(?<![\\p{L}\\p{N}])(?:\(alternation))(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }

        let source = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let matched = source.substring(with: match.range)
            let key = matched.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
            result += byKey[key] ?? matched
            cursor = match.range.location + match.range.length
        }
        result += source.substring(from: cursor)
        return result
    }
}
