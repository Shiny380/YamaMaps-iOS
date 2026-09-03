import LocalAuthentication

@MainActor
protocol AccountDeletionAuthorizing {
    func authorize() async throws
}

enum AccountDeletionAuthorizationError: Error, Equatable, LocalizedError {
    case cancelled
    case unavailable
    case failed

    var errorDescription: String? {
        switch self {
        case .cancelled:
            nil
        case .unavailable:
            "Device authentication is unavailable. Set up a passcode and try again."
        case .failed:
            "Unable to verify your identity. Please try again."
        }
    }
}

@MainActor
struct LocalAccountDeletionAuthorizer: AccountDeletionAuthorizing {
    func authorize() async throws {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw AccountDeletionAuthorizationError.unavailable
        }

        do {
            try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Authenticate to delete your account."
            )
        } catch let error as LAError where [
            .userCancel,
            .appCancel,
            .systemCancel
        ].contains(error.code) {
            throw AccountDeletionAuthorizationError.cancelled
        } catch {
            throw AccountDeletionAuthorizationError.failed
        }
    }
}
