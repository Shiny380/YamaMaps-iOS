import Foundation

enum SubscriptionFeature {
    static var isEnabled: Bool {
        isEnabled(Bundle.main.object(forInfoDictionaryKey: "SUBSCRIPTIONS_ENABLED") as? String)
    }

    static func isEnabled(_ value: String?) -> Bool {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() == "YES"
    }
}
