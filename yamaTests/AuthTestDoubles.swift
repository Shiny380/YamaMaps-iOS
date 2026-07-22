import Foundation
@testable import yama

struct StubServerBaseURLProvider: ServerBaseURLProviding {
    let serverURL: String?
}

struct StubDebugBuildFlagProvider: DebugBuildFlagProviding {
    let isDebugBuild: Bool
}

struct StubSupabaseConfigProvider: SupabaseConfigProviding {
    let supabasePublishableKey: String?
}

@MainActor
final class StubSupabaseSessionAuthRepository: SupabaseAuthing {
    var currentAccessTokenValue: String?
    let refreshDelayNanoseconds: UInt64
    var refreshResult: SupabaseSessionRefreshResult
    private(set) var refreshCalls = 0
    private(set) var clearLocalSessionCalls: [Bool] = []

    init(
        currentAccessTokenValue: String? = nil,
        refreshDelayNanoseconds: UInt64 = 0,
        refreshResult: SupabaseSessionRefreshResult = .transientFailure
    ) {
        self.currentAccessTokenValue = currentAccessTokenValue
        self.refreshDelayNanoseconds = refreshDelayNanoseconds
        self.refreshResult = refreshResult
    }

    func restoreSession() async -> User? { nil }
    func requestEmailOtp(email: String) async throws {}
    func verifyEmailOtp(email: String, otpCode: String) async throws -> User { throw StubFailure(message: "unused") }
    func signInWithGoogle(idToken: String, nonce: String) async throws -> User { throw StubFailure(message: "unused") }
    func signOut() async {}

    func refreshCurrentSession() async -> SupabaseSessionRefreshResult {
        refreshCalls += 1
        if refreshDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: refreshDelayNanoseconds)
        }
        if case .success(let token) = refreshResult {
            currentAccessTokenValue = token
        }
        return refreshResult
    }

    func clearLocalSession(notifyUnauthorized: Bool) async {
        clearLocalSessionCalls.append(notifyUnauthorized)
        currentAccessTokenValue = nil
    }

    func currentAccessToken() async -> String? {
        currentAccessTokenValue
    }

    func setCurrentAccessToken(_ token: String?) {
        currentAccessTokenValue = token
    }
}
