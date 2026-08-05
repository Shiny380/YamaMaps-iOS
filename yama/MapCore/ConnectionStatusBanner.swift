import SwiftUI

struct ConnectionStatusBanner: View {
    let translucent: Bool

    init(translucent: Bool = false) {
        self.translucent = translucent
    }

    var body: some View {
        Text("Currently offline")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color(uiColor: .systemRed))
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(uiColor: .systemRed).opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(translucent ? 0.85 : 1)
            .shadow(radius: translucent ? 8 : 6)
    }
}
