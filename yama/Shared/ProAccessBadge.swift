import SwiftUI

struct ProAccessBadge: View {
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "lock.fill")
            Text("Pro")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.tint)
        .accessibilityElement(children: .combine)
    }
}
