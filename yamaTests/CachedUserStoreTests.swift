import Foundation
import Testing
@testable import yama

struct CachedUserStoreTests {

    @Test func saveAndLoadUser() throws {
        let storage = InMemoryKeyValueStore()
        var store = CachedUserStore(storage: storage)
        let user = User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")

        try store.saveUser(user)
        let loadedUser = try store.loadUser()

        #expect(loadedUser == user)
        #expect(storage.values["user"] != nil)
    }

    @Test func loadUserUsesCachedMemoryAfterFirstRead() throws {
        let storage = InMemoryKeyValueStore()
        let user = User(id: "user-2", displayName: nil, email: "person@example.com")
        storage.values["user"] = try user.jsonString()
        var store = CachedUserStore(storage: storage)

        let firstLoad = try store.loadUser()
        storage.values["user"] = nil
        let secondLoad = try store.loadUser()

        #expect(firstLoad == user)
        #expect(secondLoad == user)
    }

    @Test func clearRemovesStoredAndCachedUser() throws {
        let storage = InMemoryKeyValueStore()
        var store = CachedUserStore(storage: storage)

        try store.saveUser(User(id: "user-3", displayName: "Temp", email: nil))
        store.clear()

        #expect(try store.loadUser() == nil)
        #expect(storage.values["user"] == nil)
    }

    @Test func loadUserReturnsNilWhenNoStoredUserExists() throws {
        let storage = InMemoryKeyValueStore()
        var store = CachedUserStore(storage: storage)

        #expect(try store.loadUser() == nil)
    }
}

private final class InMemoryKeyValueStore: KeyValueStoring {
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

private extension User {
    func jsonString() throws -> String {
        let data = try JSONEncoder().encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}
