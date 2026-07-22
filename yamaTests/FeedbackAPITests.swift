import Foundation
import PostgREST
import Supabase
import Testing
@testable import yama

@MainActor
struct FeedbackAPITests {

    @Test func submitFeedbackInsertsTrimmedPayloadWithBlankOptionalsOmitted() async throws {
        let client = StubFeedbackSupabaseClient(
            currentUserID: "user-1",
            currentAccessToken: "token-1"
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        try await api.submitFeedback(
            name: "  Taylor  ",
            email: "   ",
            feedback: "  This is enough feedback text to be useful.  "
        )

        #expect(client.insertedPayloads == [
            FeedbackSubmissionPayload(
                name: "Taylor",
                email: nil,
                feedback: "This is enough feedback text to be useful."
            )
        ])
    }

    @Test func submitFeedbackRejectsFeedbackAtTwentyCharacters() async {
        let client = StubFeedbackSupabaseClient(
            currentUserID: "user-1",
            currentAccessToken: "token-1"
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        await #expect(throws: FeedbackAPIError.message(feedbackTooShortMessage)) {
            try await api.submitFeedback(
                name: nil,
                email: nil,
                feedback: String(repeating: "a", count: 20)
            )
        }

        #expect(client.insertedPayloads.isEmpty)
    }

    @Test func submitFeedbackRequiresSignedInUser() async {
        let client = StubFeedbackSupabaseClient(
            currentUserID: nil,
            currentAccessToken: "token-1"
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        await #expect(throws: FeedbackAPIError.message(feedbackSignInRequiredMessage)) {
            try await api.submitFeedback(
                name: nil,
                email: nil,
                feedback: "This is enough feedback text to be useful."
            )
        }
    }

    @Test func submitFeedbackUnauthorizedHTTPFailureMapsToSessionExpired() async {
        let client = StubFeedbackSupabaseClient(
            currentUserID: "user-1",
            currentAccessToken: "token-1",
            insertError: HTTPError(
                data: Data("expired".utf8),
                response: HTTPURLResponse(
                    url: URL(string: "https://example.com")!,
                    statusCode: 401,
                    httpVersion: nil,
                    headerFields: nil
                )!
            )
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        await #expect(throws: FeedbackAPIError.message(feedbackSessionExpiredMessage)) {
            try await api.submitFeedback(
                name: nil,
                email: nil,
                feedback: "This is enough feedback text to be useful."
            )
        }
    }

    @Test func submitFeedbackUnauthorizedAuthFailureMapsToSessionExpired() async {
        let client = StubFeedbackSupabaseClient(
            currentUserID: "user-1",
            currentAccessToken: "token-1",
            insertError: AuthError.jwtVerificationFailed(message: "JWT has expired")
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        await #expect(throws: FeedbackAPIError.message(feedbackSessionExpiredMessage)) {
            try await api.submitFeedback(
                name: nil,
                email: nil,
                feedback: "This is enough feedback text to be useful."
            )
        }
    }

    @Test func submitFeedbackPostgrestFailureUsesServerMessage() async {
        let client = StubFeedbackSupabaseClient(
            currentUserID: "user-1",
            currentAccessToken: "token-1",
            insertError: PostgrestError(message: "server exploded")
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        await #expect(throws: FeedbackAPIError.message("server exploded")) {
            try await api.submitFeedback(
                name: nil,
                email: nil,
                feedback: "This is enough feedback text to be useful."
            )
        }
    }

    @Test func submitFeedbackBlankPostgrestFailureFallsBackToDefaultMessage() async {
        let client = StubFeedbackSupabaseClient(
            currentUserID: "user-1",
            currentAccessToken: "token-1",
            insertError: PostgrestError(message: "")
        )
        let api = FeedbackAPI(clientProvider: StubFeedbackSupabaseClientProvider(client: client))

        await #expect(throws: FeedbackAPIError.message(feedbackSubmitFallbackMessage)) {
            try await api.submitFeedback(
                name: nil,
                email: nil,
                feedback: "This is enough feedback text to be useful."
            )
        }
    }
}

private struct StubFeedbackSupabaseClientProvider: FeedbackSupabaseClientProviding {
    let client: any FeedbackSupabaseClienting

    func requireClient() throws -> any FeedbackSupabaseClienting {
        client
    }
}

private final class StubFeedbackSupabaseClient: FeedbackSupabaseClienting {
    let currentUserID: String?
    let currentAccessToken: String?
    let insertError: Error?
    private(set) var insertedPayloads: [FeedbackSubmissionPayload] = []

    init(
        currentUserID: String?,
        currentAccessToken: String?,
        insertError: Error? = nil
    ) {
        self.currentUserID = currentUserID
        self.currentAccessToken = currentAccessToken
        self.insertError = insertError
    }

    func insertFeedback(_ payload: FeedbackSubmissionPayload) async throws {
        if let insertError {
            throw insertError
        }
        insertedPayloads.append(payload)
    }
}
