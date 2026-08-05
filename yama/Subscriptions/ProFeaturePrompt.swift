import SwiftUI

enum ProFeaturePrompt: Identifiable, Equatable {
    case region(name: String)
    case layer(name: String)

    var id: String {
        switch self {
        case let .region(name):
            "region-\(name)"
        case let .layer(name):
            "layer-\(name)"
        }
    }

    var featureName: String {
        switch self {
        case let .region(name), let .layer(name):
            name
        }
    }

    var description: String {
        switch self {
        case .region:
            "This map region is part of Pro."
        case .layer:
            "This map layer is part of Pro."
        }
    }

    var benefit: String {
        "Access more map regions, layers and more."
    }
}

struct ProFeaturePromptView: View {
    let prompt: ProFeaturePrompt
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(prompt.featureName)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text(prompt.description)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Text(prompt.benefit)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(AppTheme.chromeSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Spacer()

                Text("Pro features coming soon!")
                    .font(.headline)

                Button(action: onDismiss) {
                    Text("Got it")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .navigationTitle("Pro")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}
