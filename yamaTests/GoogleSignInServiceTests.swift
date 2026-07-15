import CryptoKit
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
        let performer = StubGooglePerformer(resultFactory: { makeJWT(nonce: $0) })
        let nonceGenerator = StubNonceGenerator(nonces: ["nonce-1", "nonce-2"])
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: nonceGenerator,
            performer: performer
        )

        let first = try await service.fetchGoogleIDToken()
        let second = try await service.fetchGoogleIDToken()

        let firstHashedNonce = hashNonceForTest("nonce-1")
        let secondHashedNonce = hashNonceForTest("nonce-2")
        #expect(first.nonce == "nonce-1")
        #expect(second.nonce == "nonce-2")
        #expect(decodeNonceForTest(first.idToken) == firstHashedNonce)
        #expect(decodeNonceForTest(second.idToken) == secondHashedNonce)
        #expect(performer.calls.map(\.nonce) == [firstHashedNonce, secondHashedNonce])
        #expect(performer.calls.map(\.iosClientID) == ["ios-id", "ios-id"])
        #expect(performer.calls.map(\.serverClientID) == ["server-id", "server-id"])
    }

    @Test func mismatchedReturnedNonceFails() async {
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: StubNonceGenerator(nonces: ["expected-nonce"]),
            performer: StubGooglePerformer(result: .success(makeJWT(nonce: "different-nonce")))
        )

        await #expect(throws: GoogleLocalSignInError.credentialProviderFailure("Google ID token nonce mismatch")) {
            try await service.fetchGoogleIDToken()
        }
    }

    @Test func rawNonceIsReturnedForSupabaseExchangeEvenThoughGoogleReceivesHashedNonce() async throws {
        let rawNonce = "expected-nonce"
        let hashedNonce = hashNonceForTest(rawNonce)
        let service = GoogleSignInService(
            configProvider: StubGoogleConfigProvider(iosClientID: "ios-id", serverClientID: "server-id"),
            nonceGenerator: StubNonceGenerator(nonces: [rawNonce]),
            performer: StubGooglePerformer(result: .success(makeJWT(nonce: hashedNonce)))
        )

        let result = try await service.fetchGoogleIDToken()

        #expect(result.nonce == rawNonce)
        #expect(decodeNonceForTest(result.idToken) == hashedNonce)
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
                result: .success(makeJWT(nonce: "nonce")),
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

    let result: Result<String, Error>?
    let resultFactory: ((String) -> String)?
    let clearError: Error?
    private(set) var calls: [Call] = []

    init(
        result: Result<String, Error> = .success(makeJWT(nonce: "nonce")),
        clearError: Error? = nil
    ) {
        self.result = result
        self.resultFactory = nil
        self.clearError = clearError
    }

    init(
        resultFactory: @escaping (String) -> String,
        clearError: Error? = nil
    ) {
        self.result = nil
        self.resultFactory = resultFactory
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
        if let resultFactory {
            return resultFactory(nonce)
        }
        return try result!.get()
    }

    func clearCredentialState() async throws {
        if let clearError {
            throw clearError
        }
    }
}

private func makeJWT(nonce: String) -> String {
    let header = ["alg": "none", "typ": "JWT"]
    let payload = ["nonce": nonce]
    return "\(base64URLJSON(header)).\(base64URLJSON(payload)).signature"
}

private func base64URLJSON(_ value: [String: String]) -> String {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [])
    return data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

private func hashNonceForTest(_ nonce: String) -> String {
    let digest = SHA256.hash(data: Data(nonce.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}

private func decodeNonceForTest(_ jwt: String) -> String? {
    let parts = jwt.split(separator: ".")
    guard parts.count >= 2 else { return nil }
    var base64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    let padding = (4 - base64.count % 4) % 4
    if padding > 0 {
        base64 += String(repeating: "=", count: padding)
    }
    guard let data = Data(base64Encoded: base64),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
        return nil
    }
    return json["nonce"]
}
