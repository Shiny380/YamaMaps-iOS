import Foundation

protocol GoogleCredentialStateCleaning {
    func clearCredentialState() async
}

extension GoogleSignInService: GoogleCredentialStateCleaning {}

struct NoOpGoogleCredentialCleaner: GoogleCredentialStateCleaning {
    func clearCredentialState() async {}
}

struct LogoutService {
    private var cachedUserStore: CachedUserStore
    private let tokenStore: SecureTokenStore
    private let configuration: AuthServerConfiguration
    private let requestPerformer: any AuthRequestPerforming
    private let googleCredentialCleaner: any GoogleCredentialStateCleaning

    init(
        cachedUserStore: CachedUserStore,
        tokenStore: SecureTokenStore,
        configuration: AuthServerConfiguration = AuthServerConfiguration(),
        requestPerformer: any AuthRequestPerforming,
        googleCredentialCleaner: any GoogleCredentialStateCleaning = NoOpGoogleCredentialCleaner()
    ) {
        self.cachedUserStore = cachedUserStore
        self.tokenStore = tokenStore
        self.configuration = configuration
        self.requestPerformer = requestPerformer
        self.googleCredentialCleaner = googleCredentialCleaner
    }

    mutating func logout() async throws {
        await attemptBackendSignOut()
        await googleCredentialCleaner.clearCredentialState()
        cachedUserStore.clear()
        try tokenStore.clear()
    }

    private func attemptBackendSignOut() async {
        guard let url = try? configuration.authSignOutURL() else {
            return
        }

        var headers = ["st-auth-mode": "header"]
        if let accessToken = try? tokenStore.accessToken(), !accessToken.isEmpty {
            headers["Authorization"] = "Bearer \(accessToken)"
        }

        let body = Data("{}".utf8)
        _ = try? await requestPerformer.post(url: url, headers: headers, body: body)
    }
}
