import Foundation
import XCTest
import TelegramCore
import TelegramUIPreferences

final class IsogramSettingsTests: XCTestCase {
    func testLowercaseNormalizationAndEntityRanges() {
        let entity = MessageTextEntity(range: 2 ..< 3, type: .Bold)
        let normalized = IsogramTextNormalizer.normalize(
            "AİB",
            entities: [entity],
            isEnabled: true,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(normalized.text, "ai\u{0307}b")
        XCTAssertEqual(normalized.entities?.first?.range, 3 ..< 4)
        XCTAssertEqual(IsogramTextNormalizer.normalize("HELLO", isEnabled: false), "HELLO")
    }

    func testFreshSettingsDefaultToLowercaseAndNoExtraTimestampPrecision() {
        let suiteName = "isogram.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = IsogramSettingsStore(defaults: defaults)
        XCTAssertTrue(store.settings.lowercaseEnabled)
        XCTAssertFalse(store.settings.showSeconds)
        XCTAssertFalse(store.settings.showMilliseconds)
        XCTAssertFalse(store.settings.ghostModeEnabled)
        XCTAssertFalse(store.settings.hideReadReceipts)
        XCTAssertFalse(store.settings.hideTypingActivity)
        XCTAssertTrue(store.settings.saveDeletedMessages)
        XCTAssertTrue(store.settings.saveEditedMessages)
        XCTAssertTrue(store.settings.protectAnimatedMedia)
        XCTAssertFalse(store.settings.aiActionsEnabled)
        XCTAssertFalse(store.settings.emergencyWipeEnabled)
    }

    func testFeatureSwitchesPersistIndependently() {
        let suiteName = "isogram.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = IsogramSettingsStore(defaults: defaults)
        store.update { settings in
            settings.ghostModeEnabled = true
            settings.hideReadReceipts = true
            settings.hideTypingActivity = false
            settings.saveDeletedMessages = false
            settings.protectAnimatedMedia = false
        }

        let rereadStore = IsogramSettingsStore(defaults: defaults)
        XCTAssertTrue(rereadStore.settings.ghostModeEnabled)
        XCTAssertTrue(rereadStore.settings.hideReadReceipts)
        XCTAssertFalse(rereadStore.settings.hideTypingActivity)
        XCTAssertFalse(rereadStore.settings.saveDeletedMessages)
        XCTAssertTrue(rereadStore.settings.saveEditedMessages)
        XCTAssertFalse(rereadStore.settings.protectAnimatedMedia)
    }

    func testGhostGuardsAndAnimatedMediaLimits() {
        let defaults = UserDefaults.standard
        let keys = [
            "isogram.ghost.enabled",
            "isogram.ghost.readReceipts",
            "isogram.ghost.typing",
            "isogram.protectAnimatedMedia"
        ]
        let previousValues = Dictionary(uniqueKeysWithValues: keys.compactMap { key -> (String, Any)? in
            guard let value = defaults.object(forKey: key) else {
                return nil
            }
            return (key, value)
        })
        let previousHiddenPeers = defaults.object(forKey: "isogram.locallyHiddenPeerIds")
        defer {
            for key in keys {
                if let value = previousValues[key] {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
            if let previousHiddenPeers {
                defaults.set(previousHiddenPeers, forKey: "isogram.locallyHiddenPeerIds")
            } else {
                defaults.removeObject(forKey: "isogram.locallyHiddenPeerIds")
            }
        }

        defaults.set(true, forKey: "isogram.ghost.enabled")
        defaults.set(true, forKey: "isogram.ghost.readReceipts")
        defaults.set(true, forKey: "isogram.ghost.typing")
        defaults.set(true, forKey: "isogram.protectAnimatedMedia")
        XCTAssertFalse(IsogramFeatureGuards.shouldSendReadHistory(peerId: 123))
        XCTAssertFalse(IsogramFeatureGuards.shouldSendTyping(peerId: 123))
        XCTAssertFalse(IsogramFeatureGuards.allowsAnimatedMedia(fileSize: nil, width: 512, height: 512))
        XCTAssertFalse(IsogramFeatureGuards.allowsAnimatedMedia(fileSize: 16 * 1024 * 1024, width: 512, height: 512))
        XCTAssertFalse(IsogramFeatureGuards.allowsAnimatedMedia(fileSize: 1024, width: 4097, height: 512))
        XCTAssertTrue(IsogramFeatureGuards.allowsAnimatedMedia(fileSize: 1024, width: 512, height: 512))
    }

    func testMillisecondsRequireSecondsAndUseExplicitUnknownFallback() {
        let suiteName = "isogram.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = IsogramSettingsStore(defaults: defaults)
        store.update { settings in
            settings.showMilliseconds = true
        }
        XCTAssertTrue(store.settings.showSeconds)

        let value = IsogramMessageTimestampFormatter.string(
            for: 0,
            settings: store.settings,
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: TimeZone(secondsFromGMT: 0)!
        )
        XCTAssertEqual(value, "00:00:00.000")
    }
}
