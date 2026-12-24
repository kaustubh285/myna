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
        host.sizingOptions = [.preferredContentSize]

        panel = PillPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.contentViewController = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        // Visible on every Space and above full-screen apps, without joining window cycling.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: panel, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } }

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

    private func apply() {
        let phase = presenter.phase
        if phase == .hidden {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.presenter.phase == .hidden else { return }
                    self.panel.orderOut(nil)
                }
            })
            return
        }
        // Only the copy fallback has a button, so only then does the pill take mouse clicks.
        if case .copyOnly = phase { panel.ignoresMouseEvents = false } else { panel.ignoresMouseEvents = true }
        reposition()
        panel.orderFrontRegardless() // shows the panel without activating Myna or leaving the target app
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    private func reposition() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.frame
        // Notch height on notched Macs, otherwise the menu bar height (zero when it auto-hides).
        let top = max(screen.safeAreaInsets.top, frame.maxY - screen.visibleFrame.maxY)
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - top - size.height - 2))
    }
}
