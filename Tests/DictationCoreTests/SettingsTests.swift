import Foundation
import Testing
@testable import DictationCore

@MainActor @Suite struct SettingsTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("myna-settings-\(UUID().uuidString)")
    }

    @Test func defaultsMatchTheSpec() {
        let s = MynaSettings()
        #expect(s.hotkey == .rightOption)
        #expect(s.languageIdentifier == "en-US")
        #expect(s.microphoneUID == nil)
        #expect(s.keepHistoryOnDisk == false)
        #expect(s.vocabulary.isEmpty && s.replacements.isEmpty)
    }

    @Test func choicesSurviveARestart() {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.json")

        let first = SettingsModel(store: FileSettingsStore(url: url))
        first.update {
            $0.hotkey = .rightCommand
            $0.languageIdentifier = "en-GB"
            $0.microphoneUID = "BuiltInMicrophoneDevice"
            $0.keepHistoryOnDisk = true
            $0.vocabulary = ["Sentry", "Postgres"]
            $0.replacements = [Replacement(from: "type script", to: "TypeScript")]
        }

        let second = SettingsModel(store: FileSettingsStore(url: url))
        #expect(second.value == first.value)
        #expect(second.value.hotkey == .rightCommand)
        #expect(second.value.replacements.first?.to == "TypeScript")
    }

    @Test func fileIsOwnerOnly() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.json")
        let model = SettingsModel(store: FileSettingsStore(url: url))
        model.update { $0.vocabulary = ["x"] }
        let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(perms == 0o600)
    }

    @Test func onChangeFiresOnlyForRealChanges() {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = SettingsModel(store: FileSettingsStore(url: dir.appendingPathComponent("s.json")))
        var count = 0
        model.onChange = { _ in count += 1 }
        model.update { $0.keepHistoryOnDisk = true }
        model.update { $0.keepHistoryOnDisk = true } // same value
        #expect(count == 1)
    }

    @Test func missingKeysAndUnknownHotkeyFallBackToDefaults() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("settings.json")
        try #"{"hotkey":"leftBanana","vocabulary":["Fastify"],"futureThing":1}"#.write(to: url, atomically: true, encoding: .utf8)
        let model = SettingsModel(store: FileSettingsStore(url: url))
        #expect(!model.loadFailed)
        #expect(model.value.hotkey == .rightOption)
        #expect(model.value.vocabulary == ["Fastify"])
        #expect(model.value.languageIdentifier == "en-US")
    }

    @Test func corruptFileIsReportedAndDoesNotCrash() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("settings.json")
        try "not json".write(to: url, atomically: true, encoding: .utf8)
        let model = SettingsModel(store: FileSettingsStore(url: url))
        #expect(model.loadFailed)
        #expect(model.value == MynaSettings())
    }

    @Test func importsTheOldTextFilesOnceThenRenamesThem() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "# terms\nSentry\nPostgres\n".write(to: dir.appendingPathComponent("vocabulary.txt"), atomically: true, encoding: .utf8)
        try "cube ctl => kubectl\n".write(to: dir.appendingPathComponent("replacements.txt"), atomically: true, encoding: .utf8)
        let url = dir.appendingPathComponent("settings.json")

        let model = SettingsModel(store: FileSettingsStore(url: url), legacyFolder: dir)
        #expect(model.value.vocabulary == ["Sentry", "Postgres"])
        #expect(model.value.replacements.map(\.to) == ["kubectl"])
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("vocabulary.txt").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("vocabulary.txt.imported").path))
        #expect(FileManager.default.fileExists(atPath: url.path))

        // A second launch reads settings.json and does not import again.
        let again = SettingsModel(store: FileSettingsStore(url: url), legacyFolder: dir)
        #expect(again.value == model.value)
    }

    @Test func cleanVocabularyTrimsAndDedupes() {
        var s = MynaSettings()
        s.vocabulary = [" Sentry ", "", "Sentry", "  ", "Redis"]
        #expect(s.cleanVocabulary == ["Sentry", "Redis"])
    }
}
