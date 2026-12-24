import AppKit
import ApplicationServices
import Carbon.HIToolbox
import DictationCore

/// What kind of thing has keyboard focus.
public enum FocusKind: Sendable, Equatable {
    case textField
    case secureField
    case notTextField
    /// The app does not expose its focused element, so we cannot tell.
    case unknown
}

public struct FocusSnapshot: @unchecked Sendable {
    public let pid: pid_t
    public let element: AXUIElement?
    public let kind: FocusKind

    public init(pid: pid_t, element: AXUIElement?, kind: FocusKind) {
        self.pid = pid
        self.element = element
        self.kind = kind
    }
}

/// Reads the focused element through the Accessibility API. Never reads the text itself.
public enum FocusInspector {
    private static let textRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField",
    ]

    public static func snapshot() -> FocusSnapshot? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        // Electron and Chromium apps (VS Code, Chrome) only build their accessibility tree when asked.
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value)
        guard err == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return FocusSnapshot(pid: pid, element: nil, kind: fallbackKind())
        }
        let element = value as! AXUIElement
        return FocusSnapshot(pid: pid, element: element, kind: classify(element))
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func classify(_ element: AXUIElement) -> FocusKind {
        let role = string(element, kAXRoleAttribute)
        let subrole = string(element, kAXSubroleAttribute)
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" { return .secureField }
        if let role, textRoles.contains(role) { return .textField }
        // Some editors use a custom role but still accept text: they have an editable value.
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue,
           string(element, kAXSelectedTextAttribute) != nil || string(element, kAXValueAttribute) != nil {
            return .textField
        }
        return role == nil ? fallbackKind() : .notTextField
    }

    /// When the app hides its focus, macOS still turns on secure event input for password fields.
    private static func fallbackKind() -> FocusKind {
        IsSecureEventInputEnabled() ? .secureField : .unknown
    }

    public static func sameFocus(_ a: FocusSnapshot, _ b: FocusSnapshot) -> Bool {
        guard a.pid == b.pid else { return false }
        switch (a.element, b.element) {
        case (let x?, let y?): return CFEqual(x, y)
        case (nil, nil): return true
        default: return false
        }
    }
}
