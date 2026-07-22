import Foundation
import PostgREST
import Supabase

let feedbackTableName = "feedback_submissions"
let feedbackSignInRequiredMessage = "Sign in required to submit feedback."
let feedbackSessionExpiredMessage = "Session expired. Sign in again."
let feedbackSubmitFallbackMessage = "Unable to submit feedback."

struct FeedbackSubmissionPayload: Encodable, Equatable, Sendable {
    let name: String?
    let email: String?
    let feedback: String
}

protocol FeedbackSupabaseClienting {
    var currentUserID: String? { get }
    var currentAccessToken: String? { get }

    func insertFeedback(_ payload: FeedbackSubmissionPayload) async throws
}

protocol FeedbackSupabaseClientProviding {
    func requireClient() throws -> any FeedbackSupabaseClienting
}

struct LiveFeedbackSupabaseClientProvider: FeedbackSupabaseClientProviding {
    private let provider: SupabaseClientProvider

    init(provider: SupabaseClientProvider = .shared) {
        self.provider = provider
    }

    func requireClient() throws -> any FeedbackSupabaseClienting {
        FeedbackSupabaseClientAdapter(client: try provider.requireClient())
    }
}

private struct FeedbackSupabaseClientAdapter: FeedbackSupabaseClienting {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    var currentUserID: String? {
        client.auth.currentUser?.id.uuidString.lowercased()
    }

    var currentAccessToken: String? {
        client.auth.currentSession?.accessToken
    }

    func insertFeedback(_ payload: FeedbackSubmissionPayload) async throws {
        try await client.from(feedbackTableName).insert(payload).execute()
    }
}

enum FeedbackAPIError: Error, Equatable {
    case message(String)
}

extension FeedbackAPIError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .message(let message):
            message
        }
    }
}

struct FeedbackAPI {
    private let clientProvider: any FeedbackSupabaseClientProviding

    init(clientProvider: any FeedbackSupabaseClientProviding = LiveFeedbackSupabaseClientProvider()) {
        self.clientProvider = clientProvider
    }

    func submitFeedback(
        name: String?,
        email: String?,
        feedback: String
    ) async throws {
        let trimmedFeedback = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedFeedback.count > feedbackMinimumCharacterCount else {
            throw FeedbackAPIError.message(feedbackTooShortMessage)
        }

        let client: any FeedbackSupabaseClienting
        do {
            client = try clientProvider.requireClient()
        } catch {
            throw mapFeedbackSubmissionError(error)
        }

        let trimmedUserID = client.currentUserID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedAccessToken = client.currentAccessToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedUserID.isEmpty, !trimmedAccessToken.isEmpty else {
            throw FeedbackAPIError.message(feedbackSignInRequiredMessage)
        }

        let payload = FeedbackSubmissionPayload(
            name: name?.trimmedNonEmpty,
            email: email?.trimmedNonEmpty,
            feedback: trimmedFeedback
        )

        do {
            try await client.insertFeedback(payload)
        } catch {
            throw mapFeedbackSubmissionError(error)
        }
    }
}

func mapFeedbackSubmissionError(_ error: Error) -> FeedbackAPIError {
    if let error = error as? FeedbackAPIError {
        return error
    }

    if isUnauthorizedFeedbackError(error) {
        return .message(feedbackSessionExpiredMessage)
    }

    if let error = error as? PostgrestError {
        return .message(error.message.trimmedNonEmpty ?? feedbackSubmitFallbackMessage)
    }

    let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    return .message(message.isEmpty ? feedbackSubmitFallbackMessage : message)
}

func isUnauthorizedFeedbackError(_ error: Error) -> Bool {
    if let authError = error as? AuthError {
        switch authError {
        case .sessionMissing, .jwtVerificationFailed:
            return true
        case .api(_, let errorCode, _, let response)
            where [401, 403].contains(response.statusCode)
            || errorCode == .sessionExpired
            || errorCode == .sessionNotFound
            || errorCode == .badJWT
            || errorCode == .invalidJWT
            || errorCode == .noAuthorization:
            return true
        default:
            break
        }
    }

    if let httpError = error as? HTTPError,
       [401, 403].contains(httpError.response.statusCode) {
        return true
    }

    if let postgrestError = error as? PostgrestError {
        let message = [postgrestError.message, postgrestError.detail, postgrestError.hint, postgrestError.code]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        if message.contains("jwt") || message.contains("expired") || message.contains("unauthorized") || message.contains("401") {
            return true
        }
    }

    let message = error.localizedDescription.lowercased()
    return message.contains("jwt") || message.contains("expired") || message.contains("unauthorized") || message.contains("401")
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
