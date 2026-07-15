import SwiftUI

@MainActor
struct AppAuthGateView: View {
    @State private var sessionController: AuthSessionController
    @State private var loginController: LoginFlowController
    let pendingExternalOpenURL: URL?
    let onConsumePendingExternalOpenURL: () -> Void

    init(
        sessionController: AuthSessionController,
        pendingExternalOpenURL: URL? = nil,
        onConsumePendingExternalOpenURL: @escaping () -> Void = {}
    ) {
        _sessionController = State(initialValue: sessionController)
        _loginController = State(initialValue: LoginFlowController(sessionController: sessionController))
        self.pendingExternalOpenURL = pendingExternalOpenURL
        self.onConsumePendingExternalOpenURL = onConsumePendingExternalOpenURL
    }

    var body: some View {
        Group {
            if sessionController.isRestoringSession {
                ProgressView("Restoring session…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let user = sessionController.currentUser,
                      sessionController.authState.isAuthenticated {
                AppShellView(
                    user: user,
                    unauthorizedNotifier: sessionController.unauthorizedNotifier,
                    pendingExternalOpenURL: pendingExternalOpenURL,
                    onConsumePendingExternalOpenURL: onConsumePendingExternalOpenURL,
                    onSubmitFeedback: submitFeedback,
                    onSignOut: signOut
                )
                .id(user.id)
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
        userID: String,
        name: String?,
        email: String?,
        feedback: String
    ) async throws {
        try await FeedbackAPI(client: makeFeedbackClient()).submitFeedback(
            userID: userID,
            name: name,
            email: email,
            feedback: feedback
        )
    }

    private func signOut() async {
        await sessionController.signOut()
    }

    private func makeFeedbackClient() -> SharedAuthenticatedHTTPClient {
        let runtimeServerEnvironment = RuntimeServerEnvironment.shared
        let serverBaseURL = (try? runtimeServerEnvironment.currentServerBaseURLString()) ?? ""
        let connectionMonitor = ServerConnectionMonitor(serverBaseURL: serverBaseURL)
        return SharedAuthenticatedHTTPClient(
            authRepository: SupabaseAuthRepository(
                unauthorizedNotifier: sessionController.unauthorizedNotifier
            ),
            connectionMonitor: connectionMonitor
        )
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
