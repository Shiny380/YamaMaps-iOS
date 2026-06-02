import Foundation
import Security

protocol KeychainStoring {
    func set(_ value: Data, for key: String) throws
    func get(for key: String) throws -> Data?
    func removeValue(for key: String) throws
}

enum KeychainStoreError: Error, Equatable {
    case unexpectedStatus(OSStatus)
    case invalidStringData
}

struct KeychainStore: KeychainStoring {
    let service: String

    func set(_ value: Data, for key: String) throws {
        let query = baseQuery(for: key)
        let attributes: [CFString: Any] = [kSecValueData: value]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)

        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var createQuery = query
            createQuery[kSecValueData as String] = value
            let addStatus = SecItemAdd(createQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainStoreError.unexpectedStatus(addStatus)
            }
        default:
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }

    func get(for key: String) throws -> Data? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        switch status {
        case errSecSuccess:
            return item as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }

    func removeValue(for key: String) throws {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }

    private func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }
}

struct SecureTokenStore {
    private enum Keys {
        static let accessToken = "access_token"
        static let refreshToken = "refresh_token"
    }

    private let keychain: any KeychainStoring

    init(keychain: any KeychainStoring = KeychainStore(service: "com.dmcdev.yama.auth")) {
        self.keychain = keychain
    }

    func saveTokens(_ tokens: SessionTokens) throws {
        try keychain.set(Data(tokens.accessToken.utf8), for: Keys.accessToken)
        if let refreshToken = tokens.refreshToken {
            try keychain.set(Data(refreshToken.utf8), for: Keys.refreshToken)
        }
    }

    func loadTokens() throws -> SessionTokens? {
        guard let accessToken = try accessToken() else {
            return nil
        }

        return SessionTokens(
            accessToken: accessToken,
            refreshToken: try refreshToken()
        )
    }

    func accessToken() throws -> String? {
        try string(for: Keys.accessToken)
    }

    func refreshToken() throws -> String? {
        try string(for: Keys.refreshToken)
    }

    func clear() throws {
        try keychain.removeValue(for: Keys.accessToken)
        try keychain.removeValue(for: Keys.refreshToken)
    }

    private func string(for key: String) throws -> String? {
        guard let data = try keychain.get(for: key) else {
            return nil
        }
        guard let value = String(data: data, encoding: .utf8) else {
            throw KeychainStoreError.invalidStringData
        }
        return value
    }
}
