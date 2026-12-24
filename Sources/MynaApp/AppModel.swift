import AppKit
import AppleSpeechEngine
import DictationCore
import MacIntegration
import Observation

/// Owns the controller and the Mac integrations, and keeps permission state fresh.
@MainActor @Observable
final class AppModel {
    let controller: DictationController
    let presenter: PillPresenter
    let settings: SettingsModel
    @ObservationIgnored private let engine = AppleSpeechEngine()
    @ObservationIgnored private var pill: PillWindow?
    @ObservationIgnored private let settingsWindow = SettingsWindowController()
    @ObservationIgnored private let hotkey = HotkeyMonitor()
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var promptedForAccessibility = false

    private(set) var accessibilityGranted = Permissions.accessibilityGranted
    private(set) var microphone = Permissions.microphone
    private(set) var message: String?

    static let dataFolder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Myna", isDirectory: true)

    init() {
        let folder = Self.dataFolder
        settings = SettingsModel(
            store: FileSettingsStore(url: folder.appendingPathComponent("settings.json")),
            legacyFolder: folder)
        let history = TranscriptHistory(
            store: FileHistoryStore(url: folder.appendingPathComponent("history.json")),
            keepOnDisk: settings.value.keepHistoryOnDisk)
        controller = DictationController(engine: engine, delivery: MacTextDelivery(), history: history)
        presenter = PillPresenter(controller: controller) { Clipboard.copy($0) }
        controller.onOutcome = { [weak self] outcome in
            self?.presenter.outcomeArrived(outcome)
            self?.handle(outcome)
        }
        controller.onStateChange = { [weak self] in self?.presenter.stateChanged() }

        hotkey.onKeyDown = { [controller] in controller.keyDown() }
        hotkey.onKeyUp = { [controller] in controller.keyUp() }
        hotkey.onChord = { [controller] in controller.chordDetected() }
        hotkey.onEscape = { [controller] in controller.escapePressed() }
        hotkey.shouldConsumeEscape = { [controller] in
            controller.state != .idle && controller.state != .delivering
        }

        settings.onChange = { [weak self] in self?.apply($0) }
        apply(settings.value)
    }

    /// Pushes settings into the live pieces. Runs at launch and after every change.
    private func apply(_ s: MynaSettings) {
        controller.settings.vocabulary = s.cleanVocabulary
        controller.settings.replacements = s.replacements
        hotkey.hotkey = ModifierHotkey(s.hotkey)
        engine.configure(locale: Locale(identifier: s.languageIdentifier), microphoneUID: s.microphoneUID)
        controller.history.keepOnDisk = s.keepHistoryOnDisk
    }

    var hotkeyName: String { settings.value.hotkey.displayName }

    func openSettings() { settingsWindow.show(model: self) }

    func start() {
        if pill == nil {
            pill = PillWindow(presenter: presenter, controller: controller) { [weak self] in self?.hotkeyName ?? "" }
        }
        refreshPermissions()
        if !accessibilityGranted, !promptedForAccessibility {
            promptedForAccessibility = true
            Permissions.promptForAccessibility()
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
    }

    /// Re-checks permissions, and starts or stops the hotkey tap to match Accessibility.
    func refreshPermissions() {
        accessibilityGranted = Permissions.accessibilityGranted
        microphone = Permissions.microphone
        if accessibilityGranted, !hotkey.isRunning {
            hotkey.start()
        } else if !accessibilityGranted, hotkey.isRunning {
            hotkey.stop()
        }
    }

    // MARK: Menu state

    var statusLine: String {
        if !accessibilityGranted { return "Needs Accessibility permission" }
        switch controller.state {
        case .idle: return message ?? "Hold \(hotkeyName) to dictate"
        case .preparing:
            if let p = controller.downloadProgress { return "Downloading speech model \(Int(p * 100))%" }
            return "Getting ready"
        case .recording: return controller.isHandsFree ? "Listening (hands-free)" : "Listening"
        case .finalising: return "Transcribing"
        case .delivering: return "Pasting"
        }
    }

    var iconName: String {
        if !accessibilityGranted { return "exclamationmark.triangle" }
        switch controller.state {
        case .idle: return "mic"
        case .preparing: return "mic.badge.ellipsis"
        case .recording: return "mic.fill"
        case .finalising, .delivering: return "waveform"
        }
    }

    var canCopyLast: Bool {
        if case .copyOnly = controller.lastOutcome { return true }
        return false
    }

    func copyLast() {
        if case .copyOnly(let text, _) = controller.lastOutcome { Clipboard.copy(text) }
    }

    func copy(_ text: String) { Clipboard.copy(text) }

    func open(_ permission: Permission) {
        if permission == .accessibility { Permissions.promptForAccessibility() }
        Permissions.openSettings(for: permission)
    }

    // MARK: Outcomes

    private func handle(_ outcome: DictationOutcome) {
        switch outcome {
        case .delivered:
            message = nil
        case .copyOnly(_, let reason):
            message = switch reason {
            case .focusMoved: "Focus moved, so nothing was pasted. Copy it below."
            case .noTextField: "No text field, so nothing was pasted. Copy it below."
            case .secureField: "Secure field, so nothing was pasted. Copy it below."
            }
        case .nothingHeard:
            message = "Didn't catch that"
        case .cancelled:
            message = nil
        case .failed(let error):
            switch error {
            case .permissionMissing(let permission):
                message = "\(Permissions.name(of: permission)) permission is needed. Opening System Settings."
                open(permission)
            case .modelUnavailable:
                message = "The speech model for this language is not available."
            case .engine(let text):
                message = "Something went wrong: \(text)"
            }
        }
    }
}
