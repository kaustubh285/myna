import AppKit
import MacIntegration
import SwiftUI

@MainActor
final class OnboardingWindowController {
    private var window: NSWindow?

    func show(model: AppModel) {
        if window == nil {
            let host = NSHostingController(rootView: OnboardingView(model: model))
            // A fixed size. Letting AppKit resize the window to fit changing content caused a layout loop and a crash.
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.setContentSize(OnboardingView.size)
            w.title = "Welcome to Myna"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }
}

/// First-run checklist. Each row updates by itself as permissions are granted.
struct OnboardingView: View {
    static let size = CGSize(width: 520, height: 600)
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dictate anywhere on your Mac").font(.title2.bold())
                    Text("Hold \(model.hotkeyName), speak, let go. Your words appear at the cursor. "
                        + "Everything happens on this Mac: audio and text are never sent anywhere.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                row(done: model.accessibilityGranted,
                    title: "Accessibility",
                    detail: "Lets Myna see your dictation key and paste where you are typing.",
                    action: model.accessibilityGranted ? nil : ("Open Settings", { model.open(.accessibility) }))
                Divider()
                row(done: model.microphone == .granted,
                    title: "Microphone",
                    detail: "To hear you while the key is held.",
                    action: microphoneAction)
                Divider()
                row(done: model.modelState == .ready,
                    title: "Speech model",
                    detail: modelDetail,
                    action: modelAction)
            }
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))

            if model.globeKeyConflict { GlobeKeyWarning() }

            VStack(alignment: .leading, spacing: 4) {
                Text("Try it").font(.headline)
                Text("Click into any text field, hold \(model.hotkeyName), say a sentence, then let go. "
                    + "Double-tap for hands-free, and press Esc to cancel.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button(allDone ? "Done" : "Skip for Now") { model.finishOnboarding() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .task {
            // Keep the model row honest while the window is open.
            while !Task.isCancelled {
                await model.checkModel()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var allDone: Bool {
        model.accessibilityGranted && model.microphone == .granted && model.modelState == .ready
    }

    private var microphoneAction: (String, () -> Void)? {
        switch model.microphone {
        case .granted: nil
        case .notDetermined: ("Allow", { Task { await model.requestMicrophone() } })
        case .denied: ("Open Settings", { model.open(.microphone) })
        }
    }

    private var modelDetail: String {
        switch model.modelState {
        case .checking: "Checking…"
        case .missing: "A one-time download from Apple, about a minute. It runs on your Mac afterwards."
        case .downloading(let p): "Downloading \(Int(p * 100))%…"
        case .ready: "Installed. Dictation works offline."
        case .failed: "The download failed. Check your connection and try again."
        }
    }

    private var modelAction: (String, () -> Void)? {
        switch model.modelState {
        case .missing, .failed: ("Download", { Task { await model.downloadModel() } })
        default: nil
        }
    }

    private func row(done: Bool, title: String, detail: String, action: (String, () -> Void)?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Color.green : Color.secondary)
                .accessibilityLabel(done ? "Done" : "Not done")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if case .downloading = model.modelState, title == "Speech model" {
                ProgressView().controlSize(.small)
            }
            if let action { Button(action.0, action: action.1) }
        }
        .padding(12)
    }
}
