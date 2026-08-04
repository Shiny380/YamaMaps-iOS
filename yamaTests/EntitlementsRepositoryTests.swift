import Foundation
import Testing
@testable import yama

@MainActor
struct EntitlementsRepositoryTests {
    @Test func fetchCurrentUserEntitlementsMapsRPCRow() async throws {
        let repository = EntitlementsRepository(
            clientProvider: StubEntitlementsSupabaseClientProvider(
                client: StubEntitlementsSupabaseClient(
                    row: EntitlementsRPCRow(
                        isPro: true,
                        expiresAt: Date(timeIntervalSince1970: 123),
                        productID: "  pro  "
                    )
                )
            )
        )

        let entitlements = try await repository.fetchCurrentUserEntitlements()

        #expect(entitlements == UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 123),
            productID: "pro"
        ))
    }

    @Test func fetchCurrentUserEntitlementsNormalizesMissingValuesToFree() async throws {
        let repository = EntitlementsRepository(
            clientProvider: StubEntitlementsSupabaseClientProvider(
                client: StubEntitlementsSupabaseClient(
                    row: EntitlementsRPCRow(
                        isPro: nil,
                        expiresAt: nil,
                        productID: "   "
                    )
                )
            )
        )

        let entitlements = try await repository.fetchCurrentUserEntitlements()

        #expect(entitlements == .free)
    }
}
