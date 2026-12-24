import Foundation

/// Plain-text vocabulary and replacement lists. One entry per line, `#` starts a comment.
///
/// vocabulary.txt:    `Kubernetes`
/// replacements.txt:  `type script => TypeScript`
public enum UserDictionary {
    public static func parseVocabulary(_ text: String) -> [String] {
        var seen = Set<String>()
        return lines(text).filter { seen.insert($0).inserted }
    }

    public static func parseReplacements(_ text: String) -> [Replacement] {
        lines(text).compactMap { line in
            guard let range = line.range(of: "=>") else { return nil }
            let from = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let to = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            return from.isEmpty ? nil : Replacement(from: from, to: to)
        }
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// Reads both files from `directory`. Missing files mean empty lists.
    public static func load(from directory: URL) -> (vocabulary: [String], replacements: [Replacement]) {
        func read(_ name: String) -> String {
            (try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        return (parseVocabulary(read("vocabulary.txt")), parseReplacements(read("replacements.txt")))
    }
}
