import AuthenticationServices
import SwiftUI

@MainActor
struct AppleSignInButton: View {
    @Environment(\.colorScheme) private var colorScheme

    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        AppleSignInButtonRepresentable(
            isEnabled: isEnabled,
            style: colorScheme == .dark ? .white : .black,
            action: action
        )
        .id(colorScheme)
    }
}

@MainActor
private struct AppleSignInButtonRepresentable: UIViewRepresentable {
    let isEnabled: Bool
    let style: ASAuthorizationAppleIDButton.Style
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: style)
        button.cornerRadius = 20
        button.accessibilityLabel = "Sign in with Apple"
        button.addTarget(context.coordinator, action: #selector(Coordinator.didTap), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
        button.isEnabled = isEnabled
    }

    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func didTap() {
            action()
        }
    }
}
