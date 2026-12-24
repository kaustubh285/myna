import Foundation

func words(_ s: String) -> [String] {
    let cleaned = String(s.lowercased().map { (c: Character) -> Character in
        c.isLetter || c.isNumber ? c : " "
    })
    return cleaned.split(separator: " ").map { String($0) }
}

/// Word error rate: edit distance over reference word count.
func wordErrors(reference: String, hypothesis: String) -> (errors: Int, refCount: Int) {
    let r = words(reference), h = words(hypothesis)
    var prev = Array(0...h.count)
    for i in 1...max(r.count, 1) where !r.isEmpty {
        var cur = [i] + Array(repeating: 0, count: h.count)
        for j in 1...max(h.count, 1) where !h.isEmpty {
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (r[i - 1] == h[j - 1] ? 0 : 1))
        }
        prev = cur
    }
    return (r.isEmpty ? h.count : prev[h.count], r.count)
}

/// Counts vocabulary terms that appear with exact spelling and casing.
func termHits(terms: [String], in text: String) -> (hit: Int, missed: [String]) {
    let missed = terms.filter { !text.contains($0) }
    return (terms.count - missed.count, missed)
}

func readLines(_ path: String) throws -> [String] {
    try String(contentsOfFile: path, encoding: .utf8)
        .split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
}
