import SwiftUI

enum ProFeaturePrompt: Identifiable, Equatable {
    case subscription
    case region(name: String)
    case layer(name: String)
    case activitySync
    case directSharing
    case shareLinks

    var id: String {
        switch self {
        case .subscription:
            "subscription"
        case let .region(name):
            "region-\(name)"
        case let .layer(name):
            "layer-\(name)"
        case .activitySync:
            "activity-sync"
        case .directSharing:
            "direct-sharing"
        case .shareLinks:
            "share-links"
        }
    }

    var featureName: String {
        switch self {
        case .subscription:
            "Yama Pro"
        case let .region(name), let .layer(name):
            name
        case .activitySync:
            "Activity cloud sync"
        case .directSharing:
            "Direct sharing"
        case .shareLinks:
            "Share links"
        }
    }

    var description: String {
        switch self {
        case .subscription:
            "Unlock more map regions and layers."
        case .region:
            "This map region is part of Pro."
        case .layer:
            "This map layer is part of Pro."
        case .activitySync:
            "Cloud sync for activities is part of Pro."
        case .directSharing:
            "Free plans can be shared directly with 1 person."
        case .shareLinks:
            "Share links are part of Pro."
        }
    }

    var benefit: String {
        switch self {
        case .activitySync:
            "Back up and restore your activities across devices."
        case .directSharing:
            "Upgrade to Pro to share this plan directly with more people."
        case .shareLinks:
            "Create and manage share links for this plan."
        case .subscription, .region, .layer:
            "Access more map regions, layers and more."
        }
    }
}

struct ProFeaturePromptView: View {
    let prompt: ProFeaturePrompt
    let purchaseState: SubscriptionPurchaseState
    let subscriptionsEnabled: Bool
    let onSubscribe: () -> Void
    let onRestore: () -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    @State private var isManagingSubscription = false
    @State private var manageSubscriptionError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: purchaseState == .alreadyPro ? "checkmark.seal.fill" : "bolt.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(purchaseState == .alreadyPro ? "Pro is active" : prompt.featureName)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text(purchaseState == .alreadyPro ? "Your Pro access has been confirmed." : prompt.description)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Text(prompt.benefit)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(AppTheme.chromeSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                purchaseContent

                Spacer(minLength: 0)

                actions
            }
            .padding(24)
            .navigationTitle("Pro")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .alert(
            "Unable to Open Subscription Management",
            isPresented: Binding(
                get: { manageSubscriptionError != nil },
                set: { if !$0 { manageSubscriptionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(manageSubscriptionError ?? "")
        }
    }

    @ViewBuilder
    private var purchaseContent: some View {
        if !subscriptionsEnabled {
            Text("Pro features coming soon!")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            switch purchaseState {
            case .idle, .loadingProduct:
                ProgressView("Loading subscription options…")
                    .frame(maxWidth: .infinity)
            case let .ready(product):
                VStack(alignment: .leading, spacing: 8) {
                    Text(product.displayName)
                        .font(.headline)
                    if !product.description.isEmpty {
                        Text(product.description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(subscriptionPriceDescription(product))
                        .font(.title3.weight(.semibold))
                    Text("Payment is charged to your Apple Account. Subscription renews automatically unless cancelled at least 24 hours before current period ends.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        Link("Privacy Policy", destination: URL(string: "https://yamamaps.com/privacy/")!)
                        Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    }
                    .font(.footnote)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .purchasing:
                ProgressView("Waiting for Apple purchase confirmation…")
                    .frame(maxWidth: .infinity)
            case .pendingApproval:
                Text("Purchase is pending approval. Pro will activate after Apple approves it and verification completes.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case .verifyingPurchase:
                ProgressView("Verifying purchase…")
                    .frame(maxWidth: .infinity)
            case .restoring:
                ProgressView("Restoring purchases…")
                    .frame(maxWidth: .infinity)
            case .alreadyPro:
                EmptyView()
            case let .unavailable(message), let .failed(message, _):
                Text(message)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 12) {
            if !subscriptionsEnabled {
                Button("Got it", action: onDismiss)
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                switch purchaseState {
                case .ready:
                    primaryButton("Continue", action: onSubscribe)
                    restoreButton
                case .failed(_, let canRetry):
                    if canRetry {
                        primaryButton("Retry", action: onRetry)
                    }
                    restoreButton
                    doneButton
                case .alreadyPro:
                    manageSubscriptionButton
                    doneButton
                case .pendingApproval:
                    doneButton
                case .unavailable:
                    restoreButton
                    doneButton
                case .idle, .loadingProduct, .purchasing, .verifyingPurchase, .restoring:
                    EmptyView()
                }
            }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private var restoreButton: some View {
        Button(action: onRestore) {
            Text("Restore Purchases")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private var manageSubscriptionButton: some View {
        Button {
            Task { await showManageSubscriptions() }
        } label: {
            if isManagingSubscription {
                ProgressView()
                    .frame(maxWidth: .infinity)
            } else {
                Text("Manage Subscription")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(isManagingSubscription)
        .accessibilityLabel("Manage Subscription")
    }

    private func showManageSubscriptions() async {
        isManagingSubscription = true
        defer { isManagingSubscription = false }
        manageSubscriptionError = await SubscriptionManagement.open()
    }

    private var doneButton: some View {
        Button(action: onDismiss) {
            Text("Done")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private func subscriptionPriceDescription(_ product: SubscriptionProductDisplay) -> String {
        guard let period = product.subscriptionPeriod else {
            return product.displayPrice
        }
        return "\(product.displayPrice) per \(period)"
    }
}
