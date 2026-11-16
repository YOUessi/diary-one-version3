import Foundation
import Testing
@testable import DiaryOneInternal

struct LocalDevicePreferencesTests {
    @Test func devicePreferenceKeysAreNewAndSeparateFromHardwareAcknowledgment() {
        #expect(LocalDevicePreferences.automaticCaptureKey == "nexleap.device.localChoice.v1.automaticCapture")
        #expect(LocalDevicePreferences.deviceNameKey == "nexleap.device.localChoice.v1.deviceName")
        #expect(LocalDevicePreferences.automaticCaptureKey != LocalDevicePreferences.deviceNameKey)
    }

    @Test func deviceNameTrimsSurroundingWhitespaceWithoutChangingContent() {
        #expect(LocalDevicePreferences.validatedName("  Nexleap One  ") == "Nexleap One")
        #expect(LocalDevicePreferences.validatedName("  我的设备  ") == "我的设备")
    }

    @Test(arguments: ["", "   ", "\n", "One\nTwo", "One\tTwo", String(repeating: "a", count: 33)])
    func invalidNamesDoNotReplaceTheSavedName(_ invalid: String) {
        #expect(LocalDevicePreferences.validatedName(invalid) == nil)
    }

    @Test func unicodeCountUsesUserVisibleCharacters() {
        let name = String(repeating: "🌄", count: 32)
        #expect(LocalDevicePreferences.validatedName(name) == name)
    }

    @Test func unreadableSavedNamesHaveAnHonestDefault() {
        #expect(LocalDevicePreferences.displayName("") == "Nexleap One")
        #expect(LocalDevicePreferences.displayName("Work device") == "Work device")
    }
}
