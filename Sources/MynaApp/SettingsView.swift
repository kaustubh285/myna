import AppleSpeechEngine
import AudioCapture
import DictationCore
import MacIntegration
import SwiftUI

struct SettingsView: View {
    static let size = CGSize(width: 580, height: 500)
    let model: AppModel

    var body: some View {
        TabView {
            GeneralTab(model: model).tabItem { Label("General", systemImage: "gearshape") }
            VocabularyTab(model: model).tabItem { Label("Vocabulary", systemImage: "character.book.closed") }
            ReplacementsTab(model: model).tabItem { Label("Replacements", systemImage: "arrow.left.arrow.right") }
            HistoryTab(model: model).tabItem { Label("History", systemImage: "clock") }
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

extension SettingsModel {
    /// A binding that saves on every change.
    func binding<T>(_ keyPath: WritableKeyPath<MynaSettings, T>) -> Binding<T> {
        Binding(get: { self.value[keyPath: keyPath] }, set: { new in self.update { $0[keyPath: keyPath] = new } })
    }
}

// MARK: General

/// Shown when fn is the dictation key but macOS still reacts to the Globe key itself.
struct GlobeKeyWarning: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("macOS also uses this key: it is set to \(GlobeKey.actionDescription).", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Set \u{201C}Press \u{1F310} key to\u{201D} to Do Nothing in Keyboard settings, or both will react when you hold fn. "
                + "If you use the Dictation shortcut \u{201C}Press \u{1F310} twice\u{201D}, turn that off too, since double-tap is hands-free here.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Open Keyboard Settings") { GlobeKey.openKeyboardSettings() }
        }
    }
}

private struct GeneralTab: View {
    let model: AppModel
    @State private var locales: [Locale] = []
    @State private var devices: [InputDevice] = []
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        let settings = model.settings
        Form {
            Picker("Dictation key", selection: settings.binding(\.hotkey)) {
                ForEach(HotkeyChoice.allCases) { Text($0 == .fn ? "fn (Globe key)" : $0.displayName).tag($0) }
            }
            Text("Hold to dictate. Double-tap for hands-free, tap again to finish.")
                .font(.caption).foregroundStyle(.secondary)
            if model.globeKeyConflict { GlobeKeyWarning() }
            LabeledContent("Key test") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(model.dictationKeyHeld ? Color.green : Color.secondary.opacity(0.35))
                        .frame(width: 10, height: 10)
                    Text(model.accessibilityGranted
                         ? (model.dictationKeyHeld ? "Key detected" : "Hold \(model.hotkeyName) to test")
                         : "Needs Accessibility permission")
                        .foregroundStyle(.secondary)
                }
            }

            Picker("Language", selection: settings.binding(\.languageIdentifier)) {
                ForEach(languageOptions, id: \.identifier) { Text(Self.name(of: $0)).tag($0.identifier) }
            }
            Text("A new language may download its speech model the first time you use it.")
                .font(.caption).foregroundStyle(.secondary)

            Picker("Microphone", selection: settings.binding(\.microphoneUID)) {
                Text("System default").tag(String?.none)
                ForEach(deviceOptions) { Text($0.name).tag(String?.some($0.uid)) }
            }

            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin },
                set: { setLaunchAtLogin($0) }
            ))
            if let launchError {
                Text(launchError).font(.caption).foregroundStyle(.red)
            } else if LaunchAtLogin.needsApproval {
                Text("Approve Myna in System Settings, General, Login Items.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Turn this on from the installed copy in ~/Applications.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if settings.saveFailed {
                Text("Settings could not be saved.").font(.caption).foregroundStyle(.red)
            }
            if settings.loadFailed {
                Text("The saved settings file could not be read, so defaults are in use.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            devices = InputDevices.list()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            devices = InputDevices.list()
        }
    }

    /// The saved language stays selectable even before the supported list has loaded.
    private var languageOptions: [Locale] {
        var options = locales
        let saved = model.settings.value.languageIdentifier
        if !options.contains(where: { $0.identifier == saved }) { options.append(Locale(identifier: saved)) }
        return options
    }

    /// A saved microphone that is unplugged stays visible, so the picker never shows a blank.
    private var deviceOptions: [InputDevice] {
        var options = devices
        if let saved = model.settings.value.microphoneUID, !options.contains(where: { $0.uid == saved }) {
            options.append(InputDevice(uid: saved, name: "Disconnected microphone"))
        }
        return options
    }

    private func load() async {
        devices = InputDevices.list()
        locales = await AppleSpeechEngine.supportedLocales()
            .sorted { Self.name(of: $0).localizedCaseInsensitiveCompare(Self.name(of: $1)) == .orderedAscending }
    }

    private static func name(of locale: Locale) -> String {
        Locale(identifier: "en_US").localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            try LaunchAtLogin.set(on)
            launchError = nil
        } catch {
            launchError = "Could not change launch at login: \(error.localizedDescription)"
        }
        launchAtLogin = LaunchAtLogin.isEnabled
    }
}

import AVFoundation

// MARK: Vocabulary

private struct VocabularyTab: View {
    let model: AppModel
    @State private var text = ""
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Words and names Myna should recognize, one per line. Product names, people, jargon.")
            TextEditor(text: $text)
                .font(.body.monospaced())
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            Text("Applies to the next dictation. If a word is still misheard, add a replacement.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .onAppear {
            guard !loaded else { return }
            text = model.settings.value.vocabulary.joined(separator: "\n")
            loaded = true
        }
        .onChange(of: text) { _, new in
            let terms = new.split(whereSeparator: \.isNewline).map { String($0) }
            model.settings.update { $0.vocabulary = terms }
        }
    }
}

// MARK: Replacements

private struct ReplacementsTab: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fix words after transcription. Whole words, any capitalization. Longer phrases win.")
            List {
                ForEach(model.settings.value.replacements) { rule in
                    HStack {
                        TextField("Heard", text: field(rule.id, \.from))
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("Write instead", text: field(rule.id, \.to))
                        Button {
                            model.settings.update { $0.replacements.removeAll { $0.id == rule.id } }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove replacement")
                    }
                }
            }
            .overlay {
                if model.settings.value.replacements.isEmpty {
                    Text("No replacements yet").foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Add Replacement") {
                    model.settings.update { $0.replacements.append(Replacement(from: "", to: "")) }
                }
                Spacer()
                Text("Example: \u{201C}type script\u{201D} becomes \u{201C}TypeScript\u{201D}")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
    }

    private func field(_ id: UUID, _ keyPath: WritableKeyPath<Replacement, String>) -> Binding<String> {
        Binding(
            get: { model.settings.value.replacements.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { new in
                model.settings.update { s in
                    if let i = s.replacements.firstIndex(where: { $0.id == id }) { s.replacements[i][keyPath: keyPath] = new }
                }
            })
    }
}

// MARK: History

private struct HistoryTab: View {
    let model: AppModel
    @State private var confirmClear = false

    var body: some View {
        Form {
            Toggle("Keep history on disk", isOn: model.settings.binding(\.keepHistoryOnDisk))
            Text("Off by default. The last 20 transcripts stay in memory only and are gone when Myna quits. "
                + "When on, they are saved in a file only you can read, and turning it off deletes that file.")
                .font(.caption).foregroundStyle(.secondary)

            LabeledContent("Saved transcripts", value: "\(model.controller.history.entries.count)")
            Button("Clear History…") { confirmClear = true }
                .disabled(model.controller.history.entries.isEmpty)
                .confirmationDialog("Clear all saved transcripts?", isPresented: $confirmClear) {
                    Button("Clear History", role: .destructive) { model.controller.history.clear() }
                }
        }
        .formStyle(.grouped)
    }
}
