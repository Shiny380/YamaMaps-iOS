import SwiftUI

struct ListItemOverflowMenu<MenuContent: View>: View {
    @Environment(\.appActiveColor) private var activeColor

    let accessibilityLabel: String
    @ViewBuilder let content: () -> MenuContent

    var body: some View {
        Menu(content: content) {
            Image(systemName: "ellipsis.circle")
                .font(.title2)
                .foregroundStyle(activeColor)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
