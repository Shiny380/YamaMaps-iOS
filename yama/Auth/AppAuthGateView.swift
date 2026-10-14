import SwiftUI

@MainActor
struct AppAuthGateView: View {
    @State private var sessionController: AuthSessionController
    @State private var loginController: LoginFlowController
    @State private var communityMapOpenRouter = CommunityMapOpenRouter()
    let pendingExternalOpenURL: URL?
    let onConsumePendingExternalOpenURL: () -> Void
    let pendingGeoJSONShareLink: PendingGeoJSONShareLink?
    let onConsumePendingGeoJSONShareLink: (PendingGeoJSONShareLink) -> Void

    init(
        sessionController: AuthSessionController,
        pendingExternalOpenURL: URL? = nil,
        onConsumePendingExternalOpenURL: @escaping () -> Void = {},
        pendingGeoJSONShareLink: PendingGeoJSONShareLink? = nil,
        onConsumePendingGeoJSONShareLink: @escaping (PendingGeoJSONShareLink) -> Void = { _ in }
    ) {
        _sessionController = State(initialValue: sessionController)
        _loginController = State(initialValue: LoginFlowController(sessionController: sessionController))
        self.pendingExternalOpenURL = pendingExternalOpenURL
        self.onConsumePendingExternalOpenURL = onConsumePendingExternalOpenURL
        self.pendingGeoJSONShareLink = pendingGeoJSONShareLink
        self.onConsumePendingGeoJSONShareLink = onConsumePendingGeoJSONShareLink
    }

    var body: some View {
        Group {
            if let user = sessionController.currentUser {
                AppShellView(
                    user: user,
                    sessionHealth: sessionController.authState.sessionHealth ?? .initializing,
                    unauthorizedNotifier: sessionController.unauthorizedNotifier,
                    communityMapOpenRouter: communityMapOpenRouter,
                    pendingExternalOpenURL: pendingExternalOpenURL,
                    onConsumePendingExternalOpenURL: onConsumePendingExternalOpenURL,
                    pendingGeoJSONShareLink: pendingGeoJSONShareLink,
                    onConsumePendingGeoJSONShareLink: onConsumePendingGeoJSONShareLink,
                    onSubmitFeedback: submitFeedback,
                    onSignOut: signOut
                )
                .id(user.id)
            } else if sessionController.isRestoringSession {
                ProgressView("Restoring session…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LoginView(controller: loginController)
            }
        }
        .task {
            guard !isRunningPreview else { return }
            await sessionController.restoreSessionIfNeeded()
        }
    }

    private func submitFeedback(
        name: String?,
        email: String?,
        feedback: String
    ) async throws {
        try await FeedbackAPI().submitFeedback(
            name: name,
            email: email,
            feedback: feedback
        )
    }

    private func signOut() async {
        await sessionController.signOut()
        loginController.clearCredentials()
    }

    private var isRunningPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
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
