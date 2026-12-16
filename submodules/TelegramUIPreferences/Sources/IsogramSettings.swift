import Foundation
import TelegramCore

public struct IsogramSettings: Equatable {
    public var lowercaseEnabled: Bool
    public var showSeconds: Bool
    public var showMilliseconds: Bool
    public var ghostModeEnabled: Bool
    public var hideReadReceipts: Bool
    public var hideTypingActivity: Bool
    public var saveDeletedMessages: Bool
    public var saveEditedMessages: Bool
    public var protectAnimatedMedia: Bool
    public var aiActionsEnabled: Bool
    public var emergencyWipeEnabled: Bool

    public init(
        lowercaseEnabled: Bool = true,
        showSeconds: Bool = false,
        showMilliseconds: Bool = false,
        ghostModeEnabled: Bool = false,
        hideReadReceipts: Bool = false,
        hideTypingActivity: Bool = false,
        saveDeletedMessages: Bool = true,
        saveEditedMessages: Bool = true,
        protectAnimatedMedia: Bool = true,
        aiActionsEnabled: Bool = false,
        emergencyWipeEnabled: Bool = false
    ) {
        self.lowercaseEnabled = lowercaseEnabled
        self.showSeconds = showSeconds || showMilliseconds
        self.showMilliseconds = showMilliseconds
        self.ghostModeEnabled = ghostModeEnabled
        self.hideReadReceipts = hideReadReceipts
        self.hideTypingActivity = hideTypingActivity
        self.saveDeletedMessages = saveDeletedMessages
        self.saveEditedMessages = saveEditedMessages
        self.protectAnimatedMedia = protectAnimatedMedia
        self.aiActionsEnabled = aiActionsEnabled
        self.emergencyWipeEnabled = emergencyWipeEnabled
    }
}

public final class IsogramSettingsStore {
    public static let shared = IsogramSettingsStore()
    public static let lowercaseDefaultsKey = "isogram.lowercaseEnabled"

    private let defaults: UserDefaults
    private let lock = NSLock()
    private let showSecondsKey = "isogram.showSeconds"
    private let showMillisecondsKey = "isogram.showMilliseconds"
    private let featureDefaults: [(WritableKeyPath<IsogramSettings, Bool>, String, Bool)] = [
        (\.ghostModeEnabled, "isogram.ghost.enabled", false),
        (\.hideReadReceipts, "isogram.ghost.readReceipts", false),
        (\.hideTypingActivity, "isogram.ghost.typing", false),
        (\.saveDeletedMessages, "isogram.saveDeletedMessages", true),
        (\.saveEditedMessages, "isogram.saveEditedMessages", true),
        (\.protectAnimatedMedia, "isogram.protectAnimatedMedia", true),
        (\.aiActionsEnabled, "isogram.ai.enabled", false),
        (\.emergencyWipeEnabled, "isogram.emergency.enabled", false)
    ]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var settings: IsogramSettings {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.readSettingsLocked()
    }

    private func readSettingsLocked() -> IsogramSettings {
        let lowercaseEnabled: Bool
        if let storedValue = self.defaults.object(forKey: Self.lowercaseDefaultsKey) as? NSNumber {
            lowercaseEnabled = storedValue.boolValue
        } else {
            lowercaseEnabled = true
        }

        let showMilliseconds = self.defaults.bool(forKey: self.showMillisecondsKey)
        var settings = IsogramSettings(
            lowercaseEnabled: lowercaseEnabled,
            showSeconds: self.defaults.bool(forKey: self.showSecondsKey),
            showMilliseconds: showMilliseconds
        )
        for (keyPath, key, defaultValue) in self.featureDefaults {
            if let storedValue = self.defaults.object(forKey: key) as? NSNumber {
                settings[keyPath: keyPath] = storedValue.boolValue
            } else {
                settings[keyPath: keyPath] = defaultValue
            }
        }
        return settings
    }

    public func update(_ update: (inout IsogramSettings) -> Void) {
        self.lock.lock()
        var value = self.readSettingsLocked()
        update(&value)
        value.showSeconds = value.showSeconds || value.showMilliseconds
        self.defaults.set(value.lowercaseEnabled, forKey: Self.lowercaseDefaultsKey)
        self.defaults.set(value.showSeconds, forKey: self.showSecondsKey)
        self.defaults.set(value.showMilliseconds, forKey: self.showMillisecondsKey)
        for (keyPath, key, _) in self.featureDefaults {
            self.defaults.set(value[keyPath: keyPath], forKey: key)
        }
        self.lock.unlock()

        NotificationCenter.default.post(name: .isogramSettingsDidChange, object: self)
    }
}

public extension Notification.Name {
    static let isogramSettingsDidChange = Notification.Name("IsogramSettingsDidChange")
}

public enum IsogramTextNormalizer {
    public static func normalize(_ text: String, locale: Locale = .current) -> String {
        return normalize(text, isEnabled: IsogramSettingsStore.shared.settings.lowercaseEnabled, locale: locale)
    }

    public static func normalize(_ text: String, isEnabled: Bool, locale: Locale = .current) -> String {
        guard isEnabled else {
            return text
        }
        return text.lowercased(with: locale)
    }

    public static func normalize(_ text: String, entities: [MessageTextEntity]?, locale: Locale = .current) -> (text: String, entities: [MessageTextEntity]?) {
        return normalize(text, entities: entities, isEnabled: IsogramSettingsStore.shared.settings.lowercaseEnabled, locale: locale)
    }

    public static func normalize(_ text: String, entities: [MessageTextEntity]?, isEnabled: Bool, locale: Locale = .current) -> (text: String, entities: [MessageTextEntity]?) {
        guard isEnabled else {
            return (text, entities)
        }

        let source = text as NSString
        let normalizedText = text.lowercased(with: locale)
        guard let entities else {
            return (normalizedText, nil)
        }

        func normalizedOffset(_ offset: Int) -> Int {
            let clampedOffset = min(max(offset, 0), source.length)
            let prefix = source.substring(to: clampedOffset)
            return (prefix.lowercased(with: locale) as NSString).length
        }

        let normalizedEntities = entities.map { entity -> MessageTextEntity in
            let lowerBound = normalizedOffset(entity.range.lowerBound)
            let upperBound = max(lowerBound, normalizedOffset(entity.range.upperBound))
            return MessageTextEntity(range: lowerBound ..< upperBound, type: entity.type)
        }
        return (normalizedText, normalizedEntities)
    }
}

public enum IsogramMessageTimestampFormatter {
    public static func string(for timestamp: Int32, settings: IsogramSettings, locale: Locale = .current, timeZone: TimeZone = .current) -> String? {
        guard settings.showSeconds else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.hour, .minute, .second], from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
        guard let hour = components.hour, let minute = components.minute, let second = components.second else {
            return nil
        }
        // Telegram message dates have one-second precision; without a local receipt timestamp, .000 explicitly means unknown.
        let time = String(format: "%02d:%02d:%02d", locale: Locale(identifier: "en_US_POSIX"), hour, minute, second)
        return settings.showMilliseconds ? "\(time).000" : time
    }
}
