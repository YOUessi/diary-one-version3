import Foundation

/// APP116: saved choices on this phone are not device-acknowledged settings.
/// No hardware or network adapter is reachable from this local preferences type.
enum LocalDevicePreferences {
    static let automaticCaptureKey = "nexleap.device.localChoice.v1.automaticCapture"
    static let deviceNameKey = "nexleap.device.localChoice.v1.deviceName"
    static let defaultName = "Nexleap One"
    static let maximumNameCharacters = 32

    static func validatedName(_ draft: String) -> String? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumNameCharacters,
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        return trimmed
    }

    static func displayName(_ stored: String) -> String {
        validatedName(stored) ?? defaultName
    }
}
