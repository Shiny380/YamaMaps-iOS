import Foundation
import Supabase

protocol EntitlementsSupabaseClienting {
    func fetchMyEntitlements() async throws -> EntitlementsRPCRow
}

protocol EntitlementsSupabaseClientProviding {
    func requireClient() throws -> any EntitlementsSupabaseClienting
}

struct LiveEntitlementsSupabaseClientProvider: EntitlementsSupabaseClientProviding {
    private let provider: SupabaseClientProvider

    init(provider: SupabaseClientProvider = .shared) {
        self.provider = provider
    }

    func requireClient() throws -> any EntitlementsSupabaseClienting {
        EntitlementsSupabaseClientAdapter(client: try provider.requireClient())
    }
}

private struct EntitlementsSupabaseClientAdapter: EntitlementsSupabaseClienting {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func fetchMyEntitlements() async throws -> EntitlementsRPCRow {
        try await client
            .rpc("get_my_entitlements")
            .single()
            .execute()
            .value
    }
}

struct EntitlementsRPCRow: Decodable, Equatable, Sendable {
    let isPro: Bool?
    let expiresAt: Date?
    let productID: String?

    enum CodingKeys: String, CodingKey {
        case isPro = "is_pro"
        case expiresAt = "expires_at"
        case productID = "product_id"
    }
}

struct EntitlementsRepository {
    private let clientProvider: any EntitlementsSupabaseClientProviding

    init(clientProvider: any EntitlementsSupabaseClientProviding = LiveEntitlementsSupabaseClientProvider()) {
        self.clientProvider = clientProvider
    }

    func fetchCurrentUserEntitlements() async throws -> UserEntitlements {
        let client = try clientProvider.requireClient()
        let row = try await client.fetchMyEntitlements()
        return UserEntitlements(
            isPro: row.isPro ?? false,
            expiresAt: row.expiresAt,
            productID: row.productID
        )
    }
}
