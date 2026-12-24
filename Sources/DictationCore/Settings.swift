import Foundation
import Observation

/// Which modifier key is held to dictate.
public enum HotkeyChoice: String, Codable, CaseIterable, Sendable, Identifiable {
    case fn, rightOption, rightCommand, rightControl

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fn: "fn"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .rightControl: "Right Control"
        }
    }
}

/// Everything the user can change in Settings. Launch at login is not here: macOS holds that state.
public struct MynaSettings: Codable, Equatable, Sendable {
    public var hotkey: HotkeyChoice = .fn
    public var languageIdentifier: String = "en-US"
    /// Core Audio UID of the chosen microphone, or nil for the system default.
    public var microphoneUID: String?
    public var keepHistoryOnDisk = false
    public var vocabulary: [String] = []
    public var replacements: [Replacement] = []

    public init() {}

    // Missing or unknown keys fall back to defaults, so older files keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hotkey = (try? c.decodeIfPresent(HotkeyChoice.self, forKey: .hotkey)) ?? .fn
        languageIdentifier = try c.decodeIfPresent(String.self, forKey: .languageIdentifier) ?? "en-US"
        microphoneUID = try c.decodeIfPresent(String.self, forKey: .microphoneUID)
        keepHistoryOnDisk = try c.decodeIfPresent(Bool.self, forKey: .keepHistoryOnDisk) ?? false
        vocabulary = try c.decodeIfPresent([String].self, forKey: .vocabulary) ?? []
        replacements = try c.decodeIfPresent([Replacement].self, forKey: .replacements) ?? []
    }

    /// Vocabulary as the engine should see it: trimmed, no blanks, no duplicates.
    public var cleanVocabulary: [String] {
        var seen = Set<String>()
        return vocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

public protocol SettingsStore: Sendable {
    /// Nil when nothing has been saved yet.
    func load() throws -> MynaSettings?
    func save(_ settings: MynaSettings) throws
}

/// Settings as one JSON file, readable only by the user.
public struct FileSettingsStore: SettingsStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> MynaSettings? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(MynaSettings.self, from: Data(contentsOf: url))
    }

    public func save(_ settings: MynaSettings) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Holds the settings, saves every change, and tells the app so it can apply them.
@MainActor @Observable
public final class SettingsModel {
    public private(set) var value: MynaSettings
    /// Set when the saved file existed but could not be read, so the app can say so.
    public private(set) var loadFailed = false
    public private(set) var saveFailed = false

    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored public var onChange: (@MainActor (MynaSettings) -> Void)?

    /// - Parameter legacyFolder: if there is no settings file yet, `vocabulary.txt` and
    ///   `replacements.txt` in this folder are imported once, then renamed to `*.imported`.
    public init(store: SettingsStore, legacyFolder: URL? = nil) {
        self.store = store
        var loaded: MynaSettings?
        do {
            loaded = try store.load()
        } catch {
            loadFailed = true
        }
        if let loaded {
            value = loaded
        } else {
            value = MynaSettings()
            if !loadFailed, let legacyFolder, let imported = Self.importLegacy(from: legacyFolder) {
                value.vocabulary = imported.vocabulary
                value.replacements = imported.replacements
                saveFailed = (try? store.save(value)) == nil
            }
        }
    }

    public func update(_ change: (inout MynaSettings) -> Void) {
        var next = value
        change(&next)
        guard next != value else { return }
        value = next
        do {
            try store.save(next)
            saveFailed = false
        } catch {
            saveFailed = true
        }
        onChange?(next)
    }

    private static func importLegacy(from folder: URL) -> (vocabulary: [String], replacements: [Replacement])? {
        let fm = FileManager.default
        let vocabURL = folder.appendingPathComponent("vocabulary.txt")
        let replURL = folder.appendingPathComponent("replacements.txt")
        guard fm.fileExists(atPath: vocabURL.path) || fm.fileExists(atPath: replURL.path) else { return nil }
        let loaded = UserDictionary.load(from: folder)
        for url in [vocabURL, replURL] where fm.fileExists(atPath: url.path) {
            try? fm.moveItem(at: url, to: url.appendingPathExtension("imported"))
        }
        return loaded
    }
}
