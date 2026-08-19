import Foundation

enum SubscriptionConfigurationError: Error, Equatable {
    case missingProductID
}

protocol AppleProProductIDProviding {
    var appleProProductID: String? { get }
}

struct BundleAppleProProductIDProvider: AppleProProductIDProviding {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    var appleProProductID: String? {
        bundle.object(forInfoDictionaryKey: "APPLE_PRO_PRODUCT_ID") as? String
    }
}

struct SubscriptionConfiguration: Equatable, Sendable {
    let productID: String

    init(productID: String) throws {
        let normalizedProductID = productID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedProductID.isEmpty,
              !normalizedProductID.contains("$(") else {
            throw SubscriptionConfigurationError.missingProductID
        }
        self.productID = normalizedProductID
    }

    init(provider: any AppleProProductIDProviding = BundleAppleProProductIDProvider()) throws {
        try self.init(productID: provider.appleProProductID ?? "")
    }
}
