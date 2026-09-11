import Foundation

enum EntitlementAccessLevel: String, Codable, Equatable, Sendable {
    case free
    case pro

    init(rawServerValue: String?) {
        let normalizedValue = rawServerValue?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        self = normalizedValue == Self.pro.rawValue ? .pro : .free
    }
}

struct UserEntitlements: Equatable, Codable, Sendable {
    let isPro: Bool
    let expiresAt: Date?
    let productID: String?

    init(
        isPro: Bool,
        expiresAt: Date?,
        productID: String?
    ) {
        self.isPro = isPro
        self.expiresAt = expiresAt
        self.productID = productID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    static let free = UserEntitlements(
        isPro: false,
        expiresAt: nil,
        productID: nil
    )

    var hasActivePro: Bool {
        hasActivePro(at: Date())
    }

    func hasActivePro(at date: Date) -> Bool {
        isPro && (expiresAt.map { $0 > date } ?? false)
    }

    func normalized(at date: Date) -> UserEntitlements {
        hasActivePro(at: date) ? self : .free
    }

    func allows(_ accessLevel: EntitlementAccessLevel) -> Bool {
        switch accessLevel {
        case .free:
            true
        case .pro:
            hasActivePro
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
