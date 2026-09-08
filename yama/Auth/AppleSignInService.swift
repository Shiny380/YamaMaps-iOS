import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

nonisolated struct AppleIDTokenResult: Equatable, Sendable {
    let idToken: String
    let nonce: String
    let fullName: AppleFullName?
}

nonisolated struct AppleFullName: Equatable, Sendable {
    let givenName: String?
    let middleName: String?
    let familyName: String?

    init(givenName: String?, middleName: String? = nil, familyName: String?) {
        self.givenName = givenName
        self.middleName = middleName
        self.familyName = familyName
    }

    var fullName: String? {
        [givenName, middleName, familyName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmedNonEmpty
    }
}

@MainActor
protocol AppleIDTokenFetching {
    func fetchAppleIDToken() async throws -> AppleIDTokenResult
}

protocol AppleNonceGenerating {
    func makeNonce() -> String
}

struct AppleNonceGenerator: AppleNonceGenerating {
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

func hashAppleSignInNonce(_ nonce: String) -> String {
    let digest = SHA256.hash(data: Data(nonce.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}

nonisolated struct AppleLocalCredential: Equatable, Sendable {
    let idToken: String
    let fullName: AppleFullName?
}

@MainActor
protocol AppleLocalSignInPerforming {
    func signIn(hashedNonce: String) async throws -> AppleLocalCredential
}

nonisolated enum AppleLocalSignInError: Error, Equatable {
    case canceled
    case missingIDToken
    case credentialProviderFailure(String)
}

@MainActor
struct AppleSignInService: AppleIDTokenFetching {
    private let nonceGenerator: any AppleNonceGenerating
    private let performer: any AppleLocalSignInPerforming

    init(
        nonceGenerator: (any AppleNonceGenerating)? = nil,
        performer: (any AppleLocalSignInPerforming)? = nil
    ) {
        self.nonceGenerator = nonceGenerator ?? AppleNonceGenerator()
        self.performer = performer ?? AppleAuthorizationControllerPerformer()
    }

    func fetchAppleIDToken() async throws -> AppleIDTokenResult {
        let nonce = nonceGenerator.makeNonce()
        let credential = try await performer.signIn(hashedNonce: hashAppleSignInNonce(nonce))
        guard !credential.idToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppleLocalSignInError.missingIDToken
        }
        return AppleIDTokenResult(
            idToken: credential.idToken,
            nonce: nonce,
            fullName: credential.fullName
        )
    }
}

@MainActor
private final class AppleAuthorizationControllerPerformer: NSObject, AppleLocalSignInPerforming {
    private var continuation: CheckedContinuation<AppleLocalCredential, Error>?

    func signIn(hashedNonce: String) async throws -> AppleLocalCredential {
        guard continuation == nil else {
            throw AppleLocalSignInError.credentialProviderFailure("Apple sign-in already in progress")
        }

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = hashedNonce

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }
}

extension AppleAuthorizationControllerPerformer: ASAuthorizationControllerDelegate {
    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                resume(with: .failure(AppleLocalSignInError.credentialProviderFailure("Unexpected Apple credential")))
                return
            }
            guard let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  !idToken.isEmpty else {
                resume(with: .failure(AppleLocalSignInError.missingIDToken))
                return
            }

            let fullName = AppleFullName(
                givenName: credential.fullName?.givenName?.trimmedNonEmpty,
                middleName: credential.fullName?.middleName?.trimmedNonEmpty,
                familyName: credential.fullName?.familyName?.trimmedNonEmpty
            )
            resume(with: .success(AppleLocalCredential(
                idToken: idToken,
                fullName: fullName.fullName == nil ? nil : fullName
            )))
        }
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let error = error as? ASAuthorizationError, error.code == .canceled {
                resume(with: .failure(AppleLocalSignInError.canceled))
            } else {
                resume(with: .failure(AppleLocalSignInError.credentialProviderFailure(error.localizedDescription)))
            }
        }
    }

    private func resume(with result: Result<AppleLocalCredential, Error>) {
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(with: result)
    }
}

extension AppleAuthorizationControllerPerformer: ASAuthorizationControllerPresentationContextProviding {
    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
        }
    }
}

private extension String {
    nonisolated var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
