import AppKit
import SwiftUI

/// A normal window for Settings. The app has no Dock icon, so it has to activate itself to come forward.
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show(model: AppModel) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(model: model))
            host.sizingOptions = [] // fixed size, so content changes can never start a resize loop
            let w = NSWindow(contentViewController: host)
            w.setContentSize(SettingsView.size)
            w.title = "Myna Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
