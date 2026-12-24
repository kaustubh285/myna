@preconcurrency import AVFoundation
import Foundation
#if os(macOS)
import CoreAudio
#endif

public struct InputDevice: Sendable, Equatable, Identifiable, Hashable {
    /// Core Audio UID, stable across restarts.
    public let uid: String
    public let name: String
    public var id: String { uid }

    public init(uid: String, name: String) {
        self.uid = uid
        self.name = name
    }
}

public enum InputDevices {
    /// Microphones currently connected.
    public static func list() -> [InputDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
        return session.devices.map { InputDevice(uid: $0.uniqueID, name: $0.localizedName) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static var defaultDevice: InputDevice? {
        AVCaptureDevice.default(for: .audio).map { InputDevice(uid: $0.uniqueID, name: $0.localizedName) }
    }

    #if os(macOS)
    /// Core Audio device ID for a UID, or nil if that device is not connected.
    static func deviceID(forUID uid: String) -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var cfUID = uid as CFString
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { uidPtr in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), uidPtr, &size, &deviceID)
        }
        return status == noErr && deviceID != 0 ? deviceID : nil
    }
    #endif
}
