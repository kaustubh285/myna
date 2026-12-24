import Testing
@testable import DictationCore

@Suite struct UserDictionaryTests {
    @Test func vocabularySkipsCommentsBlanksAndDuplicates() {
        let text = "# my terms\n\nSentry\n  Postgres  \nSentry\n"
        #expect(UserDictionary.parseVocabulary(text) == ["Sentry", "Postgres"])
    }

    @Test func replacementsParseArrowLines() {
        let text = "# comment\ntype script => TypeScript\n  cube ctl=>kubectl \nbroken line\n => nothing\nremove me =>\n"
        let rules = UserDictionary.parseReplacements(text)
        #expect(rules.map(\.from) == ["type script", "cube ctl", "remove me"])
        #expect(rules.map(\.to) == ["TypeScript", "kubectl", ""])
    }

    @Test func handlesWindowsLineEndings() {
        #expect(UserDictionary.parseVocabulary("A\r\nB\r\n") == ["A", "B"])
    }
}
