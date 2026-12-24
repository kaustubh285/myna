import Foundation

/// Opaque identity of the place text should go (for example app and focused element).
public struct FocusTarget: Sendable, Hashable {
    public let id: String
    public init(id: String) { self.id = id }
}

public enum CopyOnlyReason: Sendable, Equatable {
    case focusMoved
    case noTextField
    case secureField
}

public enum DeliveryResult: Sendable, Equatable {
    case pasted
    case copyOnly(CopyOnlyReason)
}

/// Puts text where the user was typing. The Mac implementation pastes; it must never
/// paste into secure fields or into a different place than `target`.
@MainActor
public protocol TextDelivery {
    /// Called when recording starts, so later focus changes can be detected.
    func captureTarget() -> FocusTarget?
    func deliver(_ text: String, target: FocusTarget?) async -> DeliveryResult
}
