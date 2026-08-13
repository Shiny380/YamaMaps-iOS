import SwiftUI

struct ConnectionStatusBanner: View {
    let translucent: Bool

    init(translucent: Bool = false) {
        self.translucent = translucent
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash")
            Text("Offline")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color(uiColor: .systemRed))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemRed).opacity(translucent ? 0.18 : 0.12), in: Capsule())
        .opacity(translucent ? 0.9 : 1)
        .shadow(radius: translucent ? 3 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Offline")
    }
}
