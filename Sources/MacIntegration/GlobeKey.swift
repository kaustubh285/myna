import AppKit
import Foundation

/// What macOS itself does when the fn / Globe key is pressed (System Settings, Keyboard,
/// "Press 🌐 key to"). Anything but "Do Nothing" competes with using fn to dictate.
public enum GlobeKey {
    public enum SystemAction: Sendable, Equatable {
        case doNothing, changeInputSource, showEmoji, startDictation
        /// Not set explicitly, so macOS uses its own default, which is not "Do Nothing".
        case notSet
    }

    public static var systemAction: SystemAction {
        let value = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int
        switch value {
        case 0: return .doNothing
        case 1: return .changeInputSource
        case 2: return .showEmoji
        case 3: return .startDictation
        default: return .notSet
        }
    }

    public static var conflictsWithDictation: Bool { systemAction != .doNothing }

    public static var actionDescription: String {
        switch systemAction {
        case .doNothing: "Do Nothing"
        case .changeInputSource: "Change Input Source"
        case .showEmoji: "Show Emoji & Symbols"
        case .startDictation: "Start Dictation"
        case .notSet: "its default action"
        }
    }

    @MainActor
    public static func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
}
