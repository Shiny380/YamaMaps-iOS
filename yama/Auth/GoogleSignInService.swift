import CryptoKit
import Foundation
import GoogleSignIn
import Security
import UIKit

protocol GoogleSignInConfigProviding {
    var iosClientID: String? { get }
    var serverClientID: String? { get }
}

struct BundleGoogleSignInConfigProvider: GoogleSignInConfigProviding {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    var iosClientID: String? {
        bundle.object(forInfoDictionaryKey: "GIDClientID") as? String
    }

    var serverClientID: String? {
        bundle.object(forInfoDictionaryKey: "GIDServerClientID") as? String
    }
}

struct GoogleIDTokenResult: Equatable, Sendable {
    let idToken: String
    let nonce: String
}

protocol GoogleIDTokenFetching {
    func fetchGoogleIDToken() async throws -> GoogleIDTokenResult
}

protocol GoogleNonceGenerating {
    func makeNonce() -> String
}

struct GoogleNonceGenerator: GoogleNonceGenerating {
    func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            return UUID().uuidString.replacingOccurrences(of: "-", with: "")
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private func hashGoogleSignInNonce(_ nonce: String) -> String {
    let digest = SHA256.hash(data: Data(nonce.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}

struct GoogleSignInConfiguration: Equatable, Sendable {
    let iosClientID: String
    let serverClientID: String
}

protocol GoogleLocalSignInPerforming {
    func signIn(configuration: GoogleSignInConfiguration, nonce: String) async throws -> String
    func clearCredentialState() async throws
}

enum GoogleLocalSignInError: Error, Equatable {
    case blankIOSClientID
    case blankServerClientID
    case canceled
    case credentialProviderFailure(String)
}

struct GoogleSignInService: GoogleIDTokenFetching {
    private let configProvider: any GoogleSignInConfigProviding
    private let nonceGenerator: any GoogleNonceGenerating
    private let performer: any GoogleLocalSignInPerforming

    init(
        configProvider: any GoogleSignInConfigProviding = BundleGoogleSignInConfigProvider(),
        nonceGenerator: any GoogleNonceGenerating = GoogleNonceGenerator(),
        performer: any GoogleLocalSignInPerforming = GoogleSDKLocalSignInPerformer()
    ) {
        self.configProvider = configProvider
        self.nonceGenerator = nonceGenerator
        self.performer = performer
    }

    func fetchGoogleIDToken() async throws -> GoogleIDTokenResult {
        let configuration = try makeConfiguration()
        let nonce = nonceGenerator.makeNonce()
        let hashedNonce = hashGoogleSignInNonce(nonce)

        do {
            let idToken = try await performer.signIn(configuration: configuration, nonce: hashedNonce)
            guard decodedNonce(from: idToken) == hashedNonce else {
                throw GoogleLocalSignInError.credentialProviderFailure("Google ID token nonce mismatch")
            }
            return GoogleIDTokenResult(idToken: idToken, nonce: nonce)
        } catch let error as GoogleLocalSignInError {
            throw error
        } catch {
            throw GoogleLocalSignInError.credentialProviderFailure(error.localizedDescription)
        }
    }

    func clearCredentialState() async {
        try? await performer.clearCredentialState()
    }

    private func makeConfiguration() throws -> GoogleSignInConfiguration {
        let iosClientID = configProvider.iosClientID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !iosClientID.isEmpty else {
            throw GoogleLocalSignInError.blankIOSClientID
        }

        let serverClientID = configProvider.serverClientID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !serverClientID.isEmpty else {
            throw GoogleLocalSignInError.blankServerClientID
        }

        return GoogleSignInConfiguration(iosClientID: iosClientID, serverClientID: serverClientID)
    }
}

private func decodedNonce(from jwt: String) -> String? {
    let segments = jwt.components(separatedBy: ".")
    guard segments.count >= 2,
          let payloadData = Data(base64URLEncoded: segments[1]),
          let payload = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
        return nil
    }
    return payload["nonce"] as? String
}

private extension Data {
    init?(base64URLEncoded value: String) {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let padding = (4 - base64.count % 4) % 4
        if padding > 0 {
            base64 += String(repeating: "=", count: padding)
        }

        self.init(base64Encoded: base64)
    }
}

struct GoogleSDKLocalSignInPerformer: GoogleLocalSignInPerforming {
    @MainActor
    func signIn(configuration: GoogleSignInConfiguration, nonce: String) async throws -> String {
        guard let rootViewController = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?.rootViewController else {
            throw GoogleLocalSignInError.credentialProviderFailure("Missing presentation context")
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(
            clientID: configuration.iosClientID,
            serverClientID: configuration.serverClientID
        )
        let result = try await GIDSignIn.sharedInstance.signIn(
            withPresenting: rootViewController,
            hint: nil,
            additionalScopes: nil,
            nonce: nonce
        )

        guard let idToken = result.user.idToken?.tokenString, !idToken.isEmpty else {
            throw GoogleLocalSignInError.credentialProviderFailure("Missing Google ID token")
        }
        return idToken
    }

    @MainActor
    func clearCredentialState() async throws {
        GIDSignIn.sharedInstance.signOut()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            GIDSignIn.sharedInstance.disconnect { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
