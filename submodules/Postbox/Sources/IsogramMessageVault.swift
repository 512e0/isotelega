import Foundation

public final class IsogramDeletedMessageAttribute: MessageAttribute {
    public init() {
    }

    required public init(decoder: PostboxDecoder) {
    }

    public func encode(_ encoder: PostboxEncoder) {
    }
}

public protocol IsogramNonRetainableMessageAttribute: MessageAttribute {
}

public struct IsogramMessageVaultVersion: Codable, Equatable {
    public let text: String
    public let timestamp: Int32
    public let capturedAt: Date

    public init(text: String, timestamp: Int32, capturedAt: Date = Date()) {
        self.text = String(text.prefix(32_768))
        self.timestamp = timestamp
        self.capturedAt = capturedAt
    }
}

public struct IsogramMessageVaultRecord: Codable, Equatable, Identifiable {
    public let peerId: Int64
    public let namespace: Int32
    public let messageId: Int32
    public var text: String
    public let timestamp: Int32
    public var editHistory: [IsogramMessageVaultVersion]
    public var isEdited: Bool
    public var isDeleted: Bool
    public var deletedAt: Date?
    public var updatedAt: Date

    public var id: String {
        return "\(self.peerId):\(self.namespace):\(self.messageId)"
    }

    fileprivate init(message: Message, capturedAt: Date = Date()) {
        self.peerId = message.id.peerId.toInt64()
        self.namespace = message.id.namespace
        self.messageId = message.id.id
        self.text = String(message.text.prefix(32_768))
        self.timestamp = message.timestamp
        self.editHistory = []
        self.isEdited = false
        self.isDeleted = false
        self.deletedAt = nil
        self.updatedAt = capturedAt
    }
}

public final class IsogramMessageVault {
    public static let shared = IsogramMessageVault()
    public static let maxStoredMessages = 5_000

    private struct Storage: Codable {
        var records: [String: IsogramMessageVaultRecord] = [:]
    }

    private let queue = DispatchQueue(label: "isogram.message-vault")
    private let queueKey = DispatchSpecificKey<Void>()
    private let fileURL: URL
    private var storage: Storage?
    private var loadFailed = false
    private let defaults: UserDefaults

    public init(fileURL: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = baseURL.appendingPathComponent("Isogram", isDirectory: true).appendingPathComponent("message-vault.json")
        }
        self.queue.setSpecific(key: self.queueKey, value: ())
    }

    public func recordEdit(previous: Message, updatedText: String) {
        guard Self.isMessageEligibleForHistory(previous),
              previous.text != updatedText,
              self.isEnabled(key: "isogram.saveEditedMessages") else {
            return
        }
        self.queue.async {
            guard self.prepareStorage() else {
                return
            }
            guard var storage = self.storage else {
                return
            }
            var record = storage.records[IsogramMessageVaultRecord(message: previous).id]
                ?? IsogramMessageVaultRecord(message: previous)
            record.editHistory.append(IsogramMessageVaultVersion(text: previous.text, timestamp: previous.timestamp))
            if record.editHistory.count > 100 {
                record.editHistory.removeFirst(record.editHistory.count - 100)
            }
            record.text = String(updatedText.prefix(32_768))
            record.isEdited = true
            record.updatedAt = Date()
            storage.records[record.id] = record
            self.storage = storage
            self.trimStorage()
            self.persistStorage()
        }
    }

    public func recordDeletion(_ messages: [Message]) {
        let messages = messages.filter(Self.isMessageEligibleForHistory)
        guard self.isEnabled(key: "isogram.saveDeletedMessages"), !messages.isEmpty else {
            return
        }
        self.queue.async {
            guard self.prepareStorage() else {
                return
            }
            guard var storage = self.storage else {
                return
            }
            let deletedAt = Date()
            for message in messages.prefix(Self.maxStoredMessages) {
                var record = storage.records[IsogramMessageVaultRecord(message: message).id]
                    ?? IsogramMessageVaultRecord(message: message, capturedAt: deletedAt)
                record.isDeleted = true
                record.deletedAt = deletedAt
                record.updatedAt = deletedAt
                storage.records[record.id] = record
            }
            self.storage = storage
            self.trimStorage()
            self.persistStorage()
        }
    }

    public static func isMessageEligibleForHistory(_ message: Message) -> Bool {
        return !message.attributes.contains(where: { $0 is IsogramNonRetainableMessageAttribute })
    }

    public var deletedMessageRetentionCapacity: Int {
        guard self.isEnabled(key: "isogram.saveDeletedMessages") else {
            return 0
        }
        return max(0, Self.maxStoredMessages - self.records().count)
    }

    public func records(peerId: Int64? = nil) -> [IsogramMessageVaultRecord] {
        return self.syncOnQueue {
            guard self.prepareStorage(), let storage = self.storage else {
                return []
            }
            return storage.records.values
                .filter { peerId == nil || $0.peerId == peerId }
                .sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    public func setLocallyHidden(peerId: Int64, hidden: Bool) {
        let storedPeerIds = self.defaults.array(forKey: "isogram.locallyHiddenPeerIds") as? [NSNumber] ?? []
        var hiddenPeerIds = Set(storedPeerIds.map(\.int64Value))
        if hidden {
            hiddenPeerIds.insert(peerId)
        } else {
            hiddenPeerIds.remove(peerId)
        }
        self.defaults.set(hiddenPeerIds.map { NSNumber(value: $0) }, forKey: "isogram.locallyHiddenPeerIds")
    }

    public func isLocallyHidden(peerId: Int64) -> Bool {
        let storedPeerIds = self.defaults.array(forKey: "isogram.locallyHiddenPeerIds") as? [NSNumber] ?? []
        return storedPeerIds.contains(where: { $0.int64Value == peerId })
    }

    public func clear() throws {
        try self.syncOnQueue {
            self.storage = Storage()
            self.loadFailed = false
            if FileManager.default.fileExists(atPath: self.fileURL.path) {
                try FileManager.default.removeItem(at: self.fileURL)
            }
        }
    }

    private func isEnabled(key: String) -> Bool {
        guard let value = self.defaults.object(forKey: key) as? NSNumber else {
            return true
        }
        return value.boolValue
    }

    private func syncOnQueue<T>(_ f: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: self.queueKey) != nil {
            return try f()
        }
        return try self.queue.sync(execute: f)
    }

    private func prepareStorage() -> Bool {
        if self.loadFailed {
            return false
        }
        if self.storage != nil {
            return true
        }
        do {
            if FileManager.default.fileExists(atPath: self.fileURL.path) {
                let data = try Data(contentsOf: self.fileURL)
                self.storage = try JSONDecoder().decode(Storage.self, from: data)
            } else {
                self.storage = Storage()
            }
            return true
        } catch {
            self.loadFailed = true
            NSLog("IsogramMessageVault: unable to load local message history: %@", String(describing: error))
            return false
        }
    }

    private func trimStorage() {
        guard var storage = self.storage, storage.records.count > Self.maxStoredMessages else {
            return
        }
        let excess = storage.records.count - Self.maxStoredMessages
        for record in storage.records.values.sorted(by: { $0.updatedAt < $1.updatedAt }).prefix(excess) {
            storage.records.removeValue(forKey: record.id)
        }
        self.storage = storage
    }

    private func persistStorage() {
        guard let storage = self.storage else {
            return
        }
        do {
            let directory = self.fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(storage)
            try data.write(to: self.fileURL, options: .atomic)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: self.fileURL.path)
        } catch {
            NSLog("IsogramMessageVault: unable to persist local message history: %@", String(describing: error))
        }
    }
}
