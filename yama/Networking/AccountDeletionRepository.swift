import Foundation

enum AccountDeletionError: Error, Equatable, LocalizedError {
    case unavailable
    case invalidResponse(statusCode: Int)

    var errorDescription: String? {
        switch self {
        case .unavailable, .invalidResponse:
            "Unable to delete account. Please try again."
        }
    }
}

@MainActor
struct AccountDeletionRepository {
    private let client: SharedAuthenticatedHTTPClient
    private let endpoints: ServerEndpointBuilder
    private let authorizer: any AccountDeletionAuthorizing

    init(
        client: SharedAuthenticatedHTTPClient,
        endpoints: ServerEndpointBuilder,
        authorizer: any AccountDeletionAuthorizing
    ) {
        self.client = client
        self.endpoints = endpoints
        self.authorizer = authorizer
    }

    init(
        client: SharedAuthenticatedHTTPClient,
        authorizer: any AccountDeletionAuthorizing
    ) {
        self.init(
            client: client,
            endpoints: ServerEndpointBuilder(),
            authorizer: authorizer
        )
    }

    func deleteAccount() async throws {
        try await authorizer.authorize()
        let response = try await client.send(
            HTTPRequest(
                url: try endpoints.accountDeletionURL(),
                method: .delete
            )
        )
        guard (200..<300).contains(response.statusCode) else {
            throw AccountDeletionError.invalidResponse(statusCode: response.statusCode)
        }
    }
}
