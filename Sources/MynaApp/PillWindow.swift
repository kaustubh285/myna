import AppKit
import DictationCore
import SwiftUI

/// A panel that can never become the key or main window, so it cannot take keyboard focus.
private final class PillPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Shows the pill at the top centre of the active screen, just below the notch or menu bar.
@MainActor
final class PillWindow {
    private let panel: PillPanel
    private let presenter: PillPresenter

    init(presenter: PillPresenter, controller: DictationController, hotkeyName: @escaping () -> String) {
        self.presenter = presenter
        let host = NSHostingController(rootView: PillView(presenter: presenter, controller: controller, hotkeyName: hotkeyName))
        host.sizingOptions = [] // the window has a fixed size; SwiftUI animates the card inside it

        panel = PillPanel(
            contentRect: NSRect(origin: .zero, size: PillView.canvas),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.contentViewController = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // the card draws its own shadow
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        // Visible on every Space and above full-screen apps, without joining window cycling.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.setContentSize(PillView.canvas)

        track()
    }

    /// Re-applies the phase whenever it changes.
    private func track() {
        withObservationTracking {
            _ = presenter.phase
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.apply()
                self?.track()
            }
        }
    }

    private var hideTask: Task<Void, Never>?

    private func apply() {
        let phase = presenter.phase
        hideTask?.cancel()
        if phase == .hidden {
            // Let the card finish its exit animation before the window goes away.
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self, self.presenter.phase == .hidden else { return }
                self.panel.orderOut(nil)
            }
            return
        }
        // Only the copy fallback has a button, so only then does the pill take mouse clicks.
        if case .copyOnly = phase { panel.ignoresMouseEvents = false } else { panel.ignoresMouseEvents = true }
        if !panel.isVisible { reposition() }
        panel.orderFrontRegardless() // shows the panel without activating Myna or leaving the target app
    }

    private func reposition() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.frame
        // Notch height on notched Macs, otherwise the menu bar height (zero when it auto-hides).
        let top = max(screen.safeAreaInsets.top, frame.maxY - screen.visibleFrame.maxY)
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - top - size.height))
    }
}
