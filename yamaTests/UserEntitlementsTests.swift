import Foundation
import Testing
@testable import yama

struct UserEntitlementsTests {
    @Test func proRequiresFutureExpiry() {
        let now = Date(timeIntervalSince1970: 1_000)

        #expect(UserEntitlements(isPro: true, expiresAt: Date(timeIntervalSince1970: 1_001), productID: "pro").hasActivePro(at: now))
        #expect(!UserEntitlements(isPro: true, expiresAt: now, productID: "pro").hasActivePro(at: now))
        #expect(!UserEntitlements(isPro: true, expiresAt: Date(timeIntervalSince1970: 999), productID: "pro").hasActivePro(at: now))
        #expect(!UserEntitlements(isPro: true, expiresAt: nil, productID: "pro").hasActivePro(at: now))
    }

    @Test func expiredProNormalizesToFree() {
        let now = Date(timeIntervalSince1970: 1_000)
        let expired = UserEntitlements(isPro: true, expiresAt: now, productID: "pro")

        #expect(expired.normalized(at: now) == .free)
        #expect(expired.allows(.pro) == false)
    }
}
