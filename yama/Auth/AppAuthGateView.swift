import SwiftUI

@MainActor
struct AppAuthGateView: View {
    @State private var sessionController: AuthSessionController
    @State private var loginController: LoginFlowController

    init(sessionController: AuthSessionController) {
        _sessionController = State(initialValue: sessionController)
        _loginController = State(initialValue: LoginFlowController(sessionController: sessionController))
    }

    var body: some View {
        Group {
            if let user = sessionController.currentUser,
               sessionController.authState.isAuthenticated {
                AppShellView(
                    user: user,
                    unauthorizedNotifier: sessionController.unauthorizedNotifier
                )
                .id(user.id)
            } else {
                LoginView(controller: loginController)
            }
        }
    }
}

#Preview("Signed Out") {
    AppAuthGateView(sessionController: AuthSessionController(cachedUserStore: CachedUserStore(storage: SharedPreviewKeyValueStore())))
}

#Preview("Signed In") {
    let storage = SharedPreviewKeyValueStore()
    var store = CachedUserStore(storage: storage)
    try? store.saveUser(User(id: "preview-user", displayName: "Preview User", email: "preview@example.com"))
    return AppAuthGateView(sessionController: AuthSessionController(cachedUserStore: store))
}

private final class SharedPreviewKeyValueStore: KeyValueStoring {
    private var values: [String: String] = [:]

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
