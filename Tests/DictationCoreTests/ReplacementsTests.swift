import Testing
@testable import DictationCore

@Suite struct ReplacementsTests {
    private func rules(_ pairs: (String, String)...) -> [Replacement] {
        pairs.map { Replacement(from: $0.0, to: $0.1) }
    }

    @Test func replacesPhrase() {
        let out = Replacements.apply(rules(("type script", "TypeScript")), to: "I love type script a lot")
        #expect(out == "I love TypeScript a lot")
    }

    @Test func isCaseInsensitive() {
        let out = Replacements.apply(rules(("type script", "TypeScript")), to: "Type Script is fine")
        #expect(out == "TypeScript is fine")
    }

    @Test func matchesWholeWordsOnly() {
        let out = Replacements.apply(rules(("cat", "dog")), to: "concatenate the cat, not category")
        #expect(out == "concatenate the dog, not category")
    }

    @Test func keepsAdjacentPunctuation() {
        let out = Replacements.apply(rules(("type script", "TypeScript")), to: "We use type script.")
        #expect(out == "We use TypeScript.")
    }

    @Test func toleratesExtraWhitespaceInText() {
        let out = Replacements.apply(rules(("type script", "TypeScript")), to: "type   script")
        #expect(out == "TypeScript")
    }

    @Test func prefersLongerPhrase() {
        let out = Replacements.apply(
            rules(("cube", "Cube"), ("cube control", "kubectl")),
            to: "run cube control now"
        )
        #expect(out == "run kubectl now")
    }

    @Test func doesNotChainReplacements() {
        let out = Replacements.apply(rules(("a", "b"), ("b", "c")), to: "a b")
        #expect(out == "b c")
    }

    @Test func handlesRegexCharactersInRules() {
        let out = Replacements.apply(rules(("node dot js", "Node.js"), ("c++", "C plus plus")), to: "node dot js and c++")
        #expect(out == "Node.js and C plus plus")
    }

    @Test func firstRuleWinsForDuplicates() {
        let out = Replacements.apply(rules(("foo", "one"), ("FOO", "two")), to: "foo")
        #expect(out == "one")
    }

    @Test func ignoresEmptyRulesAndEmptyList() {
        #expect(Replacements.apply([], to: "same") == "same")
        #expect(Replacements.apply(rules(("", "x"), ("  ", "y")), to: "same") == "same")
    }

    @Test func leavesUnrelatedTextAndUnicodeAlone() {
        let out = Replacements.apply(rules(("cafe", "Café")), to: "Zoë met me at the cafe ☕")
        #expect(out == "Zoë met me at the Café ☕")
    }
}
