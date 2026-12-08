import Foundation
import Security

public protocol SecretStore {
    func read() throws -> String?
    func save(_ key: String) throws
    func delete() throws
}

public struct KeychainSecretStore: SecretStore, Sendable {
    private let service: String
    private let account: String

    public init(service: String = "local.SnapLite.gemini", account: String = "api-key") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public func read() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = value as? Data else {
            throw SnapLiteError(message: "Keychainを読み取れませんでした（\(status)）")
        }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ key: String) throws {
        let attributes = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            query[kSecValueData as String] = Data(key.utf8)
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw SnapLiteError(message: "APIキーを保存できませんでした（\(status)）")
        }
    }

    public func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SnapLiteError(message: "APIキーを削除できませんでした（\(status)）")
        }
    }
}

public enum KeyStore {
    private static let store = KeychainSecretStore()

    public static func read() throws -> String? {
        try store.read()
    }

    public static func save(_ key: String) throws {
        try store.save(key)
    }

    public static func delete() throws {
        try store.delete()
    }
}
