import Foundation
import CryptoKit
import Security
import TelegramCore

public enum IsogramSecureActionError: Error {
    case invalidCode
    case codeNotConfigured
    case emergencyWipeDisabled
    case keychain(OSStatus)
    case aiActionsDisabled
    case missingAPIKey
    case invalidEndpoint
    case invalidResponse
    case inputTooLarge
    case cleanupFailed(String)
    case httpStatus(Int)
}

private enum IsogramKeychain {
    private static let service = Bundle.main.bundleIdentifier ?? "isogram"

    static func read(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw IsogramSecureActionError.keychain(status)
        }
        return result as? Data
    }

    static func write(_ data: Data, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            for (key, value) in attributes {
                insert[key] = value
            }
            let insertStatus = SecItemAdd(insert as CFDictionary, nil)
            guard insertStatus == errSecSuccess else {
                throw IsogramSecureActionError.keychain(insertStatus)
            }
        } else if status != errSecSuccess {
            throw IsogramSecureActionError.keychain(status)
        }
    }

    static func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw IsogramSecureActionError.keychain(status)
        }
    }
}

public enum IsogramEmergencyWipe {
    private static let credentialName = "isogram.emergencyCode"

    public static func setCode(_ code: String) throws {
        guard (6 ... 64).contains(code.count) else {
            throw IsogramSecureActionError.invalidCode
        }
        var salt = Data(count: 16)
        let randomStatus = salt.withUnsafeMutableBytes { bytes in
            guard let baseAddress = bytes.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, bytes.count, baseAddress)
        }
        guard randomStatus == errSecSuccess else {
            throw IsogramSecureActionError.keychain(randomStatus)
        }
        let digest = SHA256.hash(data: salt + Data(code.utf8))
        try IsogramKeychain.write(salt + Data(digest), account: self.credentialName)
    }

    public static func clearCode() throws {
        try IsogramKeychain.delete(account: self.credentialName)
    }

    public static func wipeLocalData(enteredCode: String, invalidateSession: () async throws -> Void) async throws {
        guard UserDefaults.standard.bool(forKey: "isogram.emergency.enabled") else {
            throw IsogramSecureActionError.emergencyWipeDisabled
        }
        guard let stored = try IsogramKeychain.read(account: self.credentialName), stored.count == 48 else {
            throw IsogramSecureActionError.codeNotConfigured
        }
        let salt = stored.prefix(16)
        let expected = stored.suffix(32)
        let actual = Data(SHA256.hash(data: Data(salt) + Data(enteredCode.utf8)))
        guard self.constantTimeEqual(Data(expected), actual) else {
            throw IsogramSecureActionError.invalidCode
        }

        var cleanupErrors: [String] = []
        do {
            try IsogramFeatureGuards.clearLocalMessageVault()
        } catch {
            cleanupErrors.append("message vault: \(error)")
        }
        do {
            try IsogramAIActions.clearAPIKey()
        } catch {
            cleanupErrors.append("AI API key: \(error)")
        }
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("isogram.") {
            defaults.removeObject(forKey: key)
        }
        do {
            try self.clearCode()
        } catch {
            cleanupErrors.append("emergency code: \(error)")
        }
        do {
            try await invalidateSession()
        } catch {
            cleanupErrors.append("account logout: \(error)")
        }
        if !cleanupErrors.isEmpty {
            throw IsogramSecureActionError.cleanupFailed(cleanupErrors.joined(separator: "; "))
        }
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else {
            return false
        }
        var difference: UInt8 = 0
        for index in 0 ..< lhs.count {
            difference |= lhs[index] ^ rhs[index]
        }
        return difference == 0
    }
}

public enum IsogramAIAction {
    case summarize
    case translate(language: String)
    case draftReply
}

public enum IsogramAIActions {
    private static let keychainAccount = "isogram.ai.apiKey"
    private static let defaultEndpointString = "https://api.openai.com/v1/chat/completions"

    public static func setAPIKey(_ key: String) throws {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw IsogramSecureActionError.missingAPIKey
        }
        try IsogramKeychain.write(Data(trimmedKey.utf8), account: self.keychainAccount)
    }

    public static func clearAPIKey() throws {
        try IsogramKeychain.delete(account: self.keychainAccount)
    }

    public static func perform(_ action: IsogramAIAction, on text: String, endpoint: URL? = nil) async throws -> String {
        guard UserDefaults.standard.bool(forKey: "isogram.ai.enabled") else {
            throw IsogramSecureActionError.aiActionsDisabled
        }
        guard let keyData = try IsogramKeychain.read(account: self.keychainAccount),
              let apiKey = String(data: keyData, encoding: .utf8), !apiKey.isEmpty else {
            throw IsogramSecureActionError.missingAPIKey
        }
        guard text.utf16.count <= 50_000 else {
            throw IsogramSecureActionError.inputTooLarge
        }
        let resolvedEndpoint: URL
        if let endpoint {
            resolvedEndpoint = endpoint
        } else if let defaultEndpoint = URL(string: self.defaultEndpointString) {
            resolvedEndpoint = defaultEndpoint
        } else {
            throw IsogramSecureActionError.invalidEndpoint
        }
        guard resolvedEndpoint.scheme?.lowercased() == "https", resolvedEndpoint.host != nil else {
            throw IsogramSecureActionError.invalidEndpoint
        }

        let instruction: String
        switch action {
        case .summarize:
            instruction = "summarize the following text concisely"
        case let .translate(language):
            instruction = "translate the following text into \(language)"
        case .draftReply:
            instruction = "draft a concise, helpful reply to the following message"
        }
        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": [
                ["role": "system", "content": instruction],
                ["role": "user", "content": text]
            ]
        ]
        var request = URLRequest(url: resolvedEndpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw IsogramSecureActionError.invalidResponse
        }
        guard (200 ..< 300).contains(response.statusCode) else {
            throw IsogramSecureActionError.httpStatus(response.statusCode)
        }
        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = json["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let result = message["content"] as? String
        else {
            throw IsogramSecureActionError.invalidResponse
        }
        return IsogramTextNormalizer.normalize(result)
    }
}
