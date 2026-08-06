import Foundation

enum EntitlementsRepositoryError: Error, Equatable {
    case invalidResponse(statusCode: Int)
}

struct EntitlementsResponse: Codable, Equatable, Sendable {
    let isPro: Bool
    let expiresAt: Date?
    let productID: String?

    enum CodingKeys: String, CodingKey {
        case isPro = "is_pro"
        case expiresAt = "expires_at"
        case productID = "product_id"
    }
}

@MainActor
struct EntitlementsRepository {
    private let client: SharedAuthenticatedHTTPClient
    private let endpoints: ServerEndpointBuilder

    init(
        client: SharedAuthenticatedHTTPClient,
        endpoints: ServerEndpointBuilder
    ) {
        self.client = client
        self.endpoints = endpoints
    }

    init(client: SharedAuthenticatedHTTPClient) {
        self.init(client: client, endpoints: ServerEndpointBuilder())
    }

    func fetchCurrentUserEntitlements() async throws -> UserEntitlements {
        let response = try await client.send(
            HTTPRequest(url: try endpoints.entitlementsURL())
        )
        guard (200..<300).contains(response.statusCode) else {
            throw EntitlementsRepositoryError.invalidResponse(statusCode: response.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entitlements = try decoder.decode(EntitlementsResponse.self, from: response.body)
        return UserEntitlements(
            isPro: entitlements.isPro,
            expiresAt: entitlements.expiresAt,
            productID: entitlements.productID
        )
    }
}
