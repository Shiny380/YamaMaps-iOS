import Foundation
import Testing
@testable import yama

struct SubscriptionConfigurationTests {
    @Test func trimsConfiguredProductID() throws {
        let configuration = try SubscriptionConfiguration(productID: " com.dmcdev.yama.pro ")

        #expect(configuration.productID == "com.dmcdev.yama.pro")
    }

    @Test(arguments: ["", "  ", "$(APPLE_PRO_PRODUCT_ID)"])
    func rejectsMissingOrUnresolvedProductID(_ productID: String) {
        #expect(throws: SubscriptionConfigurationError.missingProductID) {
            try SubscriptionConfiguration(productID: productID)
        }
    }

    @Test func subscriptionFeatureRequiresExplicitYes() {
        #expect(SubscriptionFeature.isEnabled("YES"))
        #expect(!SubscriptionFeature.isEnabled("no"))
        #expect(!SubscriptionFeature.isEnabled(nil))
    }
}
