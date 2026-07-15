import Foundation
@testable import yama

final class SharedInMemoryKeychainStore: KeychainStoring, @unchecked Sendable {
    var values: [String: Data] = [:]

    func set(_ value: Data, for key: String) throws {
        values[key] = value
    }

    func get(for key: String) throws -> Data? {
        values[key]
    }

    func removeValue(for key: String) throws {
        values.removeValue(forKey: key)
    }
}

final class SharedInMemoryKeyValueStore: KeyValueStoring {
    var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }

    func removeObject(forKey key: String) {
        values.removeValue(forKey: key)
    }
}

struct StubFailure: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}
