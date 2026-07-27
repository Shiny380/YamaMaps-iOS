import Foundation
import Supabase

protocol AuthSessionStorageInspecting: Sendable {
    func contains(key: String) throws -> Bool
}

struct SupabaseSessionStore: AuthLocalStorage, AuthSessionStorageInspecting {
    private let keychain: any KeychainStoring

    init(keychain: any KeychainStoring = KeychainStore(service: "com.dmcdev.yama.supabase.auth")) {
        self.keychain = keychain
    }

    func store(key: String, value: Data) throws {
        try keychain.set(value, for: key)
    }

    func retrieve(key: String) throws -> Data? {
        try keychain.get(for: key)
    }

    func remove(key: String) throws {
        try keychain.removeValue(for: key)
    }

    func contains(key: String) throws -> Bool {
        try keychain.get(for: key) != nil
    }
}
