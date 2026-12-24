import Foundation
import Testing
@testable import DictationCore

@MainActor @Suite struct HistoryTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("myna-test-\(UUID().uuidString)")
            .appendingPathComponent("history.json")
    }

    @Test func newestFirstAndCapped() {
        let history = TranscriptHistory(capacity: 20)
        for i in 1...25 { history.add("item \(i)") }
        #expect(history.entries.count == 20)
        #expect(history.entries.first?.text == "item 25")
        #expect(history.entries.last?.text == "item 6")
    }

    @Test func ignoresBlankText() {
        let history = TranscriptHistory()
        history.add("   \n")
        #expect(history.entries.isEmpty)
    }

    @Test func staysOffDiskByDefault() {
        let url = tempURL()
        let history = TranscriptHistory(store: FileHistoryStore(url: url))
        history.add("secret")
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func savesAndReloadsWhenEnabled() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = TranscriptHistory(store: FileHistoryStore(url: url), keepOnDisk: true)
        first.add("one")
        first.add("two")
        let second = TranscriptHistory(store: FileHistoryStore(url: url), keepOnDisk: true)
        #expect(second.entries.map(\.text) == ["two", "one"])
    }

    @Test func turningOffDeletesStoredCopy() {
        let url = tempURL()
        let history = TranscriptHistory(store: FileHistoryStore(url: url), keepOnDisk: true)
        history.add("one")
        #expect(FileManager.default.fileExists(atPath: url.path))
        history.keepOnDisk = false
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(history.entries.count == 1) // still in memory this session
    }

    @Test func turningOnWritesCurrentEntries() {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let history = TranscriptHistory(store: FileHistoryStore(url: url))
        history.add("one")
        history.keepOnDisk = true
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func clearRemovesEverything() {
        let url = tempURL()
        let history = TranscriptHistory(store: FileHistoryStore(url: url), keepOnDisk: true)
        history.add("one")
        history.clear()
        #expect(history.entries.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
