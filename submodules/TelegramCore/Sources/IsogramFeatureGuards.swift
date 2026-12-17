import Foundation
import Postbox

public struct IsogramMessageHistoryVersion: Equatable {
    public let text: String
    public let capturedAt: Date
}

public struct IsogramMessageHistoryItem: Equatable {
    public let id: String
    public let peerId: Int64
    public let text: String
    public let editHistory: [IsogramMessageHistoryVersion]
    public let isEdited: Bool
    public let isDeleted: Bool
    public let deletedAt: Date?
}

public enum IsogramFeatureGuards {
    private static let defaults = UserDefaults.standard

    public static func isEnabled(_ key: String, default defaultValue: Bool = false) -> Bool {
        guard let value = self.defaults.object(forKey: key) as? NSNumber else {
            return defaultValue
        }
        return value.boolValue
    }

    public static func shouldSendReadHistory(peerId: Int64) -> Bool {
        guard self.isEnabled("isogram.ghost.enabled") else {
            return true
        }
        return !self.isEnabled("isogram.ghost.readReceipts")
            && !IsogramMessageVault.shared.isLocallyHidden(peerId: peerId)
    }

    public static func shouldSendTyping(peerId: Int64) -> Bool {
        guard self.isEnabled("isogram.ghost.enabled") else {
            return true
        }
        return !self.isEnabled("isogram.ghost.typing")
            && !IsogramMessageVault.shared.isLocallyHidden(peerId: peerId)
    }

    public static func shouldHideIncomingMessages(peerId: Int64) -> Bool {
        guard self.isEnabled("isogram.ghost.enabled") else {
            return false
        }
        return IsogramMessageVault.shared.isLocallyHidden(peerId: peerId)
    }

    public static func isDeletedMessage(attributes: [EngineMessage.Attribute]) -> Bool {
        return attributes.contains(where: { $0 is IsogramDeletedMessageAttribute })
    }

    public static func shouldProtectAnimatedMedia() -> Bool {
        return self.isEnabled("isogram.protectAnimatedMedia", default: true)
    }

    public static func allowsAnimatedMedia(fileSize: Int64?, width: Int32?, height: Int32?) -> Bool {
        guard self.shouldProtectAnimatedMedia() else {
            return true
        }
        guard let fileSize, fileSize > 0, fileSize <= 15 * 1024 * 1024,
              let width, let height, width > 0, height > 0,
              width <= 4096, height <= 4096 else {
            return false
        }
        return Int64(width) * Int64(height) <= 16_777_216
    }

    public static func allowsAnimatedMedia(file: TelegramMediaFile) -> Bool {
        return self.allowsAnimatedMedia(
            fileSize: file.size,
            width: file.dimensions?.width,
            height: file.dimensions?.height
        )
    }

    public static func clearLocalMessageVault() throws {
        try IsogramMessageVault.shared.clear()
    }

    public static func messageHistory(limit: Int = 500) -> [IsogramMessageHistoryItem] {
        return IsogramMessageVault.shared.records()
            .prefix(max(0, limit))
            .map { record in
                IsogramMessageHistoryItem(
                    id: record.id,
                    peerId: record.peerId,
                    text: record.text,
                    editHistory: record.editHistory.map {
                        IsogramMessageHistoryVersion(text: $0.text, capturedAt: $0.capturedAt)
                    },
                    isEdited: record.isEdited,
                    isDeleted: record.isDeleted,
                    deletedAt: record.deletedAt
                )
            }
    }

    public static func messageHistoryItem(messageId: EngineMessage.Id) -> IsogramMessageHistoryItem? {
        guard let record = IsogramMessageVault.shared.records(peerId: messageId.peerId.toInt64()).first(where: {
            $0.namespace == messageId.namespace && $0.messageId == messageId.id
        }) else {
            return nil
        }
        return IsogramMessageHistoryItem(
            id: record.id,
            peerId: record.peerId,
            text: record.text,
            editHistory: record.editHistory.map {
                IsogramMessageHistoryVersion(text: $0.text, capturedAt: $0.capturedAt)
            },
            isEdited: record.isEdited,
            isDeleted: record.isDeleted,
            deletedAt: record.deletedAt
        )
    }
}
