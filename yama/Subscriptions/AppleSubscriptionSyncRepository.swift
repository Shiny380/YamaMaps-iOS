import Foundation

enum AppleSubscriptionSyncError: Error, Equatable, Sendable {
    case invalidRequest
    case unauthorized
    case forbidden
    case accountMismatch
    case invalidTransaction
    case server(statusCode: Int)
    case invalidResponse
}

struct AppleSubscriptionSyncResponse: Codable, Equatable, Sendable {
    let provider: String
    let productID: String
    let isPro: Bool
    let expiresAt: Date?
    let lastVerifiedAt: Date?

    enum CodingKeys: String, CodingKey {
        case provider
        case productID = "product_id"
        case isPro = "is_pro"
        case expiresAt = "expires_at"
        case lastVerifiedAt = "last_verified_at"
    }

    var entitlements: UserEntitlements {
        UserEntitlements(isPro: isPro, expiresAt: expiresAt, productID: productID)
    }
}

@MainActor
protocol AppleSubscriptionSyncing {
    func sync(signedTransactionInfo: String) async throws -> AppleSubscriptionSyncResponse
}

@MainActor
struct AppleSubscriptionSyncRepository: AppleSubscriptionSyncing {
    private static let backendProProductID = "pro"

    private struct RequestBody: Encodable {
        let signedTransactionInfo: String

        enum CodingKeys: String, CodingKey {
            case signedTransactionInfo = "signed_transaction_info"
        }
    }

    private let client: SharedAuthenticatedHTTPClient
    private let endpoints: ServerEndpointBuilder

    init(client: SharedAuthenticatedHTTPClient, endpoints: ServerEndpointBuilder) {
        self.client = client
        self.endpoints = endpoints
    }

    init(client: SharedAuthenticatedHTTPClient) {
        self.init(client: client, endpoints: ServerEndpointBuilder())
    }

    func sync(signedTransactionInfo: String) async throws -> AppleSubscriptionSyncResponse {
        let trimmedJWS = signedTransactionInfo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedJWS.isEmpty else {
            throw AppleSubscriptionSyncError.invalidTransaction
        }

        let body = try JSONEncoder().encode(RequestBody(signedTransactionInfo: trimmedJWS))
        let response = try await client.send(
            HTTPRequest(
                url: try endpoints.appleSubscriptionSyncURL(),
                method: .post,
                headers: ["Content-Type": "application/json"],
                body: body
            )
        )
        guard (200..<300).contains(response.statusCode) else {
            throw error(for: response.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(AppleSubscriptionSyncResponse.self, from: response.body),
              decoded.provider == "apple",
              decoded.productID == Self.backendProProductID,
              !decoded.isPro || decoded.entitlements.hasActivePro(at: Date()) else {
            throw AppleSubscriptionSyncError.invalidResponse
        }
        return decoded
    }

    private func error(for statusCode: Int) -> AppleSubscriptionSyncError {
        switch statusCode {
        case 400:
            .invalidTransaction
        case 401:
            .unauthorized
        case 403:
            .forbidden
        case 409:
            .accountMismatch
        case 500...599:
            .server(statusCode: statusCode)
        default:
            .invalidRequest
        }
    }
}
