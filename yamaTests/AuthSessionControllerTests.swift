import Foundation
import Testing
@testable import yama

@MainActor
struct AuthSessionControllerTests {

    @Test func startupGateLoadsCachedUserIntoSignedInState() throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        let user = User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")
        try cachedUserStore.saveUser(user)

        let controller = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))

        #expect(controller.currentUser == user)
        #expect(controller.authState == .signedIn)
    }

    @Test func startupGateShowsSignedOutWhenNoCachedUserExists() {
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore())
        )

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)
    }

    @Test func invalidCachedUserFallsBackToSignedOut() {
        let storage = SharedInMemoryKeyValueStore()
        storage.values["user"] = "not-json"

        let controller = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)
    }

    @Test func unauthorizedNotificationForcesAppShellLogout() throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        let user = User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")
        try cachedUserStore.saveUser(user)
        let notifier = UnauthorizedNotifier()

        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: notifier
        )
        #expect(controller.currentUser == user)
        #expect(controller.authState == .signedIn)

        notifier.notifyUnauthorized()
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)

        var reloadedStore = CachedUserStore(storage: storage)
        #expect(try reloadedStore.loadUser() == nil)
    }
}
