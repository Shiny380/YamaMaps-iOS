import Foundation
import Testing
@testable import yama

@MainActor
struct GoogleSignInServiceTests {

    @Test func blankIOSClientIDThrows() async {
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "   ", serverClientID: "server-id"),
            nonceGenerator: StubNonceGenerator(nonces: ["nonce"]),
            performer: StubGooglePerformer()
        )

        await #expect(throws: GoogleLocalSignInError.blankIOSClientID) {
            try await service.fetchGoogleIDToken()
        }
    }

    @Test func blankServerClientIDThrows() async {
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: " "),
            nonceGenerator: StubNonceGenerator(nonces: ["nonce"]),
            performer: StubGooglePerformer()
        )

        await #expect(throws: GoogleLocalSignInError.blankServerClientID) {
            try await service.fetchGoogleIDToken()
        }
    }

    @Test func freshNonceIsUsedForEachAttempt() async throws {
        let performer = StubGooglePerformer(result: .success("token"))
        let nonceGenerator = StubNonceGenerator(nonces: ["nonce-1", "nonce-2"])
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: nonceGenerator,
            performer: performer
        )

        _ = try await service.fetchGoogleIDToken()
        _ = try await service.fetchGoogleIDToken()

        #expect(performer.calls.map(\.nonce) == ["nonce-1", "nonce-2"])
        #expect(performer.calls.map(\.iosClientID) == ["ios-id", "ios-id"])
        #expect(performer.calls.map(\.serverClientID) == ["server-id", "server-id"])
    }

    @Test func cancelStaysCancel() async {
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: StubNonceGenerator(nonces: ["nonce"]),
            performer: StubGooglePerformer(result: .failure(GoogleLocalSignInError.canceled))
        )

        await #expect(throws: GoogleLocalSignInError.canceled) {
            try await service.fetchGoogleIDToken()
        }
    }

    @Test func providerFailuresSurfaceAsAuthErrors() async {
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: StubNonceGenerator(nonces: ["nonce"]),
            performer: StubGooglePerformer(result: .failure(StubFailure(message: "boom")))
        )

        await #expect(throws: GoogleLocalSignInError.credentialProviderFailure("boom")) {
            try await service.fetchGoogleIDToken()
        }
    }

    @Test func bestEffortCleanupSwallowsProviderFailures() async {
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: StubNonceGenerator(nonces: ["nonce"]),
            performer: StubGooglePerformer(
                result: .success("token"),
                clearError: StubFailure(message: "disconnect failed")
            )
        )

        await service.clearCredentialState()
    }
}

private struct StubGoogleConfigProvider: GoogleSignInConfigProviding {
    let iosClientID: String?
    let serverClientID: String?
}

private final class StubNonceGenerator: GoogleNonceGenerating {
    private var nonces: [String]

    init(nonces: [String]) {
        self.nonces = nonces
    }

    func makeNonce() -> String {
        if nonces.isEmpty {
            return "fallback-nonce"
        }
        return nonces.removeFirst()
    }
}

private final class StubGooglePerformer: GoogleLocalSignInPerforming {
    struct Call: Equatable {
        let iosClientID: String
        let serverClientID: String?
        let nonce: String
    }

    let result: Result<String, Error>
    let clearError: Error?
    private(set) var calls: [Call] = []

    init(
        result: Result<String, Error> = .success("token"),
        clearError: Error? = nil
    ) {
        self.result = result
        self.clearError = clearError
    }

    func signIn(configuration: GoogleSignInConfiguration, nonce: String) async throws -> String {
        calls.append(
            Call(
                iosClientID: configuration.iosClientID,
                serverClientID: configuration.serverClientID,
                nonce: nonce
            )
        )
        return try result.get()
    }

    func clearCredentialState() async throws {
        if let clearError {
            throw clearError
        }
    }
}
