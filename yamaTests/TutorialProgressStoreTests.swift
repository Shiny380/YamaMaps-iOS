import Testing
@testable import yama

struct TutorialProgressStoreTests {
    @Test func missingCompletionDefaultsToFalse() {
        let store = TutorialProgressStore(storage: TutorialProgressStoreStub())

        #expect(store.hasCompleted(.mapBasics, userID: "user-1") == false)
    }

    @Test func completionIsScopedToTutorialAndUser() {
        let storage = TutorialProgressStoreStub()
        let store = TutorialProgressStore(storage: storage)

        store.markCompleted(.mapBasics, userID: "user-1")

        #expect(store.hasCompleted(.mapBasics, userID: "user-1"))
        #expect(store.hasCompleted(.mapBasics, userID: "user-2") == false)
        #expect(storage.values[store.keyName(for: .mapBasics, userID: "user-1")] as? Bool == true)
    }

    @Test func resetRemovesOnlyRequestedTutorialCompletion() {
        let storage = TutorialProgressStoreStub()
        let store = TutorialProgressStore(storage: storage)
        store.markCompleted(.mapBasics, userID: "user-1")
        store.markCompleted(.mapBasics, userID: "user-2")

        store.reset(.mapBasics, userID: "user-1")

        #expect(store.hasCompleted(.mapBasics, userID: "user-1") == false)
        #expect(store.hasCompleted(.mapBasics, userID: "user-2"))
    }

}

private final class TutorialProgressStoreStub: TutorialKeyValueStoring {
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
