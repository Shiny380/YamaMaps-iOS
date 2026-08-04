import Foundation
@testable import yama

struct StubEntitlementsSupabaseClientProvider: EntitlementsSupabaseClientProviding {
    let client: any EntitlementsSupabaseClienting

    func requireClient() throws -> any EntitlementsSupabaseClienting {
        client
    }
}

final class StubEntitlementsSupabaseClient: EntitlementsSupabaseClienting {
    var row: EntitlementsRPCRow?
    var error: Error?
    var onFetch: (() -> Void)?
    private(set) var fetchCallCount = 0

    init(
        row: EntitlementsRPCRow? = nil,
        error: Error? = nil,
        onFetch: (() -> Void)? = nil
    ) {
        self.row = row
        self.error = error
        self.onFetch = onFetch
    }

    func fetchMyEntitlements() async throws -> EntitlementsRPCRow {
        fetchCallCount += 1
        onFetch?()
        if let error {
            throw error
        }
        return row ?? EntitlementsRPCRow(isPro: false, expiresAt: nil, productID: nil)
    }
}
