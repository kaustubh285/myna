import Foundation
import Observation

public struct TranscriptEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var text: String
    public var date: Date
    public init(id: UUID = UUID(), text: String, date: Date = Date()) {
        self.id = id
        self.text = text
        self.date = date
    }
}

public protocol HistoryStore: Sendable {
    func load() throws -> [TranscriptEntry]
    func save(_ entries: [TranscriptEntry]) throws
}

/// Stores history as JSON in one file.
public struct FileHistoryStore: HistoryStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> [TranscriptEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([TranscriptEntry].self, from: Data(contentsOf: url))
    }

    public func save(_ entries: [TranscriptEntry]) throws {
        if entries.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}

/// The most recent transcripts, newest first. Memory only unless `keepOnDisk` is on.
@MainActor @Observable
public final class TranscriptHistory {
    public let capacity: Int
    public private(set) var entries: [TranscriptEntry] = []

    public var keepOnDisk: Bool {
        didSet {
            guard keepOnDisk != oldValue else { return }
            persist()
        }
    }

    @ObservationIgnored private let store: HistoryStore?

    public init(capacity: Int = 20, store: HistoryStore? = nil, keepOnDisk: Bool = false) {
        self.capacity = capacity
        self.store = store
        self.keepOnDisk = keepOnDisk
        if keepOnDisk, let loaded = try? store?.load() {
            entries = Array(loaded.prefix(capacity))
        }
    }

    public func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.insert(TranscriptEntry(text: trimmed), at: 0)
        if entries.count > capacity { entries.removeLast(entries.count - capacity) }
        persist()
    }

    public func clear() {
        entries.removeAll()
        persist()
    }

    /// Writes entries when keeping on disk, and deletes the stored copy otherwise.
    private func persist() {
        try? store?.save(keepOnDisk ? entries : [])
    }
}
