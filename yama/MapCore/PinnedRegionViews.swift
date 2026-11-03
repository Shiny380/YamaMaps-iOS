import SwiftUI

struct PinnedRegionCard: View {
    @AppStorage(MapUIPreferencesStore.regionNameModeKey) private var regionNameMode: RegionNameDisplayMode = .nativeEnglish
    @AppStorage(MapUIPreferencesStore.regionShowFlagsKey) private var showRegionFlags = true
    let region: NavRegion
    let isLocked: Bool
    let onTap: () -> Void
    let onReorder: () -> Void
    let onUnpin: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(region.formattedDisplayLabel(
                    preferences: RegionDisplayPreferences(nameMode: regionNameMode, showFlags: showRegionFlags)
                ))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !region.subRegions.isEmpty {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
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
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: onReorder) {
                Label("Reorder pins", systemImage: "arrow.up.arrow.down")
            }
            Button(action: onUnpin) {
                Label("Unpin", systemImage: "pin.slash")
            }
        }
        .accessibilityHint("Long press to reorder or unpin")
    }
}

@MainActor
struct PinnedRegionReorderSheet: View {
    @AppStorage(MapUIPreferencesStore.regionNameModeKey) private var regionNameMode: RegionNameDisplayMode = .nativeEnglish
    @AppStorage(MapUIPreferencesStore.regionShowFlagsKey) private var showRegionFlags = true
    let controller: MapShellController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(controller.resolvedPinnedOnlineRegions, id: \.pin) { entry in
                    Text(entry.region.formattedDisplayLabel(
                        preferences: RegionDisplayPreferences(nameMode: regionNameMode, showFlags: showRegionFlags)
                    ))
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
