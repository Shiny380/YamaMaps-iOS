import StoreKit
import UIKit

@MainActor
enum SubscriptionManagement {
    static func open() async -> String? {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else {
            return "Subscription management is unavailable right now."
        }

        do {
            try await AppStore.showManageSubscriptions(in: windowScene)
            return nil
        } catch {
            return "Apple could not open subscription management. Please try again."
        }
    }
}
