import Foundation
import Testing
@testable import yama

@MainActor
struct AccountDeletionRepositoryTests {
    @Test func deleteAccountUsesAuthenticatedDeleteRequest() async throws {
        let transport = AccountDeletionTestTransport(
            response: HTTPResponse(statusCode: 204, headers: [:], body: Data())
        )
        let authorizer = AccountDeletionTestAuthorizer()
        let repository = AccountDeletionRepository(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(currentAccessTokenValue: "token"),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            ),
            endpoints: testEndpoints(),
            authorizer: authorizer
        )

        try await repository.deleteAccount()

        #expect(authorizer.authorizationCount == 1)
        #expect(transport.requests == [
            HTTPRequest(
                url: URL(string: "https://example.com/v1/be/me")!,
                method: .delete,
                headers: ["Authorization": "Bearer token"]
            )
        ])
    }

    @Test func cancelledAuthenticationDoesNotSendDeletionRequest() async {
        let transport = AccountDeletionTestTransport(
            response: HTTPResponse(statusCode: 204, headers: [:], body: Data())
        )
        let authorizer = AccountDeletionTestAuthorizer(error: AccountDeletionAuthorizationError.cancelled)
        let repository = AccountDeletionRepository(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            ),
            endpoints: testEndpoints(),
            authorizer: authorizer
        )

        await #expect(throws: AccountDeletionAuthorizationError.cancelled) {
            try await repository.deleteAccount()
        }

        #expect(authorizer.authorizationCount == 1)
        #expect(transport.requests.isEmpty)
    }

    @Test func deleteAccountRejectsNonSuccessResponse() async {
        let repository = AccountDeletionRepository(
            client: SharedAuthenticatedHTTPClient(
                transport: AccountDeletionTestTransport(
                    response: HTTPResponse(statusCode: 500, headers: [:], body: Data())
                ),
                authRepository: StubSupabaseSessionAuthRepository(),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            ),
            endpoints: testEndpoints(),
            authorizer: AccountDeletionTestAuthorizer()
        )

        await #expect(throws: AccountDeletionError.invalidResponse(statusCode: 500)) {
            try await repository.deleteAccount()
        }
    }

    private func testEndpoints() -> ServerEndpointBuilder {
        ServerEndpointBuilder(
            environmentProvider: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                allowsRuntimeOverride: true
            )
        )
    }
}

@MainActor
private final class AccountDeletionTestAuthorizer: AccountDeletionAuthorizing {
    private let error: Error?
    private(set) var authorizationCount = 0

    init(error: Error? = nil) {
        self.error = error
    }

    func authorize() async throws {
        authorizationCount += 1
        if let error {
            throw error
        }
    }
}

private final class AccountDeletionTestTransport: HTTPTransporting {
    let response: HTTPResponse
    private(set) var requests: [HTTPRequest] = []

    init(response: HTTPResponse) {
        self.response = response
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        return response
    }
}
