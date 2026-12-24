import AppKit
import ApplicationServices
import AudioCapture
import DictationCore

public enum PermissionStatus: Sendable, Equatable {
    case granted, notDetermined, denied
}

/// Checks permissions and opens the matching System Settings pane.
public enum Permissions {
    public static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that points the user at System Settings.
    @discardableResult
    public static func promptForAccessibility() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    public static var microphone: PermissionStatus {
        switch MicrophoneAccess.current {
        case .granted: .granted
        case .notDetermined: .notDetermined
        case .denied: .denied
        }
    }

    public static func status(of permission: Permission) -> PermissionStatus {
        switch permission {
        case .microphone: microphone
        case .accessibility: accessibilityGranted ? .granted : .denied
        case .speechRecognition, .inputMonitoring: .notDetermined // only needed if macOS asks
        }
    }

    public static func settingsURL(for permission: Permission) -> URL {
        let anchor = switch permission {
        case .microphone: "Privacy_Microphone"
        case .accessibility: "Privacy_Accessibility"
        case .speechRecognition: "Privacy_SpeechRecognition"
        case .inputMonitoring: "Privacy_ListenEvent"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    @MainActor
    public static func openSettings(for permission: Permission) {
        NSWorkspace.shared.open(settingsURL(for: permission))
    }

    public static func name(of permission: Permission) -> String {
        switch permission {
        case .microphone: "Microphone"
        case .accessibility: "Accessibility"
        case .speechRecognition: "Speech Recognition"
        case .inputMonitoring: "Input Monitoring"
        }
    }
}
