import SwiftUI

struct PinnedRegionCard: View {
    let region: NavRegion
    let isLocked: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(region.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if isLocked {
                Text("Pro")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .opacity(region.available ? 1 : 0.6)
        // A Button consumes the long press inside List. Treat tap and hold as
        // mutually exclusive so holding never accidentally opens the map.
        .gesture(
            LongPressGesture(minimumDuration: 0.5)
                .exclusively(before: TapGesture())
                .onEnded { gesture in
                    switch gesture {
                    case .first(let didLongPress):
                        if didLongPress { onLongPress() }
                    case .second:
                        onTap()
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { onTap() }
        .accessibilityAction(named: Text("Pin actions")) { onLongPress() }
        .accessibilityHint("Long press to reorder or unpin")
    }
}

@MainActor
struct PinnedRegionReorderSheet: View {
    let controller: MapShellController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(controller.resolvedPinnedOnlineRegions, id: \.pin) { entry in
                    Text(entry.region.name)
                        .font(.body)
                }
                .onMove(perform: controller.reorderPinnedOnlineRegions)
                .onDelete(perform: controller.removePinnedOnlineRegions)
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder pins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
