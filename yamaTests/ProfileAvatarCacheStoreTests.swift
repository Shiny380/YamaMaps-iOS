import Foundation
import Testing
@testable import yama

struct ProfileAvatarCacheStoreTests {
    @Test func saveAndLoadRoundTripsAvatarData() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = ProfileAvatarCacheStore(directoryURL: directory)
        let data = Data([1, 2, 3, 4])
        let path = "user-1/avatar.jpg"

        try store.save(data, path: path)

        #expect(store.load(path: path) == data)
    }

    @Test func removeDeletesOnlyRequestedAvatar() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = ProfileAvatarCacheStore(directoryURL: directory)
        let firstPath = "user-1/first.jpg"
        let secondPath = "user-1/second.jpg"
        try store.save(Data([1]), path: firstPath)
        try store.save(Data([2]), path: secondPath)

        try store.remove(path: firstPath)

        #expect(store.load(path: firstPath) == nil)
        #expect(store.load(path: secondPath) == Data([2]))
    }

    @Test func removeAllDeletesOnlyRequestedUsersCachedAvatars() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = ProfileAvatarCacheStore(directoryURL: directory)
        let firstUserPath = "user-1/first.jpg"
        let firstUserSecondPath = "user-1/second.jpg"
        let secondUserPath = "user-2/avatar.jpg"

        try store.save(Data([1]), path: firstUserPath)
        try store.save(Data([2]), path: firstUserSecondPath)
        try store.save(Data([3]), path: secondUserPath)

        try store.removeAll(userID: "user-1")

        #expect(store.load(path: firstUserPath) == nil)
        #expect(store.load(path: firstUserSecondPath) == nil)
        #expect(store.load(path: secondUserPath) == Data([3]))
    }

    @Test func missingAvatarLoadsAsNil() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = ProfileAvatarCacheStore(directoryURL: directory)

        #expect(store.load(path: "user-1/missing.jpg") == nil)
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }
}
