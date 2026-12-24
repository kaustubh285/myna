import DictationCore
import MacIntegration
import SwiftUI

@main
struct MynaApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Group {
                switch model.menuBarIcon {
                case .glyph(let style): Image(nsImage: MenuBarGlyph.image(style))
                case .warning: Image(systemName: "exclamationmark.triangle")
                }
            }
            .task { model.start() }
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuContent: View {
    let model: AppModel

    var body: some View {
        Text(model.statusLine)

        Button(model.controller.state == .idle ? "Start Dictation" : "Stop Dictation") {
            model.controller.toggleHandsFree()
        }
        .disabled(!model.accessibilityGranted)

        if model.canCopyLast {
            Button("Copy Last Transcript") { model.copyLast() }
        }

        if !model.accessibilityGranted {
            Button("Grant Accessibility…") { model.open(.accessibility) }
        }
        if model.microphone == .denied {
            Button("Grant Microphone…") { model.open(.microphone) }
        }

        Divider()
        let entries = model.controller.history.entries
        if entries.isEmpty {
            Text("No transcripts yet")
        } else {
            Text("Recent (click to copy)")
            ForEach(entries) { entry in
                Button(Self.preview(entry.text)) { model.copy(entry.text) }
            }
        }

        Divider()
        Button("Settings…") { model.openSettings() }
            .keyboardShortcut(",")
        Button("Show Welcome…") { model.showWelcome() }
        Button("Quit Myna") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    static func preview(_ text: String) -> String {
        let one = text.replacingOccurrences(of: "\n", with: " ")
        return one.count > 60 ? String(one.prefix(59)) + "…" : one
    }
}
