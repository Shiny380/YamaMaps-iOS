import Testing
@testable import yama

struct IntroSeenStoreTests {
    @Test func missingUserKeyDefaultsToNotSeen() {
        let store = IntroSeenStore(storage: IntroSeenStoreStub())

        #expect(store.hasSeenIntro(userID: "user-1") == false)
    }

    @Test func markIntroSeenStoresPerUserSeenState() {
        let storage = IntroSeenStoreStub()
        let store = IntroSeenStore(storage: storage)

        store.markIntroSeen(userID: "user-1")

        #expect(store.hasSeenIntro(userID: "user-1"))
        #expect(store.hasSeenIntro(userID: "user-2") == false)
        #expect(storage.values[store.keyName(for: "user-1")] as? Bool == true)
    }

    @Test func resetIntroSeenRemovesOnlyRequestedUserKey() {
        let storage = IntroSeenStoreStub()
        let store = IntroSeenStore(storage: storage)

        store.markIntroSeen(userID: "user-1")
        store.markIntroSeen(userID: "user-2")

        store.resetIntroSeen(userID: "user-1")

        #expect(store.hasSeenIntro(userID: "user-1") == false)
        #expect(store.hasSeenIntro(userID: "user-2"))
    }
}

private final class IntroSeenStoreStub: IntroSeenKeyValueStoring {
    var values: [String: Any] = [:]

    func object(forKey defaultName: String) -> Any? {
        values[defaultName]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }

    func removeObject(forKey defaultName: String) {
        values.removeValue(forKey: defaultName)
    }
}
