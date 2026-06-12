import SwiftUI

struct OfflineRegionsListState: Equatable, Sendable {
    let regions: [OfflineRegionListItem]
    var pendingRenameRegionID: String?
    var renameText: String

    init(
        regions: [OfflineRegionListItem],
        pendingRenameRegionID: String? = nil,
        renameText: String = ""
    ) {
        self.regions = regions
        self.pendingRenameRegionID = pendingRenameRegionID
        self.renameText = renameText
    }

    var pendingRenameRegion: OfflineRegionListItem? {
        guard let pendingRenameRegionID else {
            return nil
        }
        return regions.first { $0.id == pendingRenameRegionID }
    }

    var canConfirmRename: Bool {
        !renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func beginRenaming(_ region: OfflineRegionListItem) -> OfflineRegionsListState {
        OfflineRegionsListState(
            regions: regions,
            pendingRenameRegionID: region.id,
            renameText: region.userLabel
        )
    }

    func updateRenameText(_ renameText: String) -> OfflineRegionsListState {
        OfflineRegionsListState(
            regions: regions,
            pendingRenameRegionID: pendingRenameRegionID,
            renameText: renameText
        )
    }

    func dismissingRename() -> OfflineRegionsListState {
        OfflineRegionsListState(regions: regions)
    }
}

@MainActor
struct OfflineRegionsListView: View {
    let regions: [OfflineRegionListItem]
    let onRefresh: () async -> Void
    let onOpenRegion: (OfflineRegionListItem) -> Void
    let onRenameRegion: (OfflineRegionListItem, String) async -> Void
    let onDeleteRegion: (OfflineRegionListItem) async -> Void

    @State private var viewState: OfflineRegionsListState

    init(
        regions: [OfflineRegionListItem],
        onRefresh: @escaping () async -> Void,
        onOpenRegion: @escaping (OfflineRegionListItem) -> Void,
        onRenameRegion: @escaping (OfflineRegionListItem, String) async -> Void,
        onDeleteRegion: @escaping (OfflineRegionListItem) async -> Void
    ) {
        self.regions = regions
        self.onRefresh = onRefresh
        self.onOpenRegion = onOpenRegion
        self.onRenameRegion = onRenameRegion
        self.onDeleteRegion = onDeleteRegion
        _viewState = State(initialValue: OfflineRegionsListState(regions: regions))
    }

    var body: some View {
        Group {
            if regions.isEmpty {
                ContentUnavailableView(
                    "Offline Regions",
                    systemImage: "arrow.down.circle",
                    description: Text("No offline regions found")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(regions, id: \.id) { region in
                            OfflineRegionCard(
                                region: region,
                                onOpenRegion: {
                                    onOpenRegion(region)
                                },
                                onRenameRegion: {
                                    viewState = viewState.beginRenaming(region)
                                },
                                onDeleteRegion: {
                                    Task {
                                        await onDeleteRegion(region)
                                    }
                                }
                            )
                        }
                    }
                    .padding(16)
                }
                .refreshable {
                    await onRefresh()
                }
            }
        }
        .alert(
            "Rename saved region",
            isPresented: renameAlertBinding
        ) {
            TextField(
                "Region name",
                text: Binding(
                    get: { viewState.renameText },
                    set: { viewState = viewState.updateRenameText($0) }
                )
            )
            Button("Cancel", role: .cancel) {
                viewState = viewState.dismissingRename()
            }
            Button("Save") {
                guard let region = viewState.pendingRenameRegion else {
                    return
                }
                let requestedName = viewState.renameText
                viewState = viewState.dismissingRename()
                Task {
                    await onRenameRegion(region, requestedName)
                }
            }
            .disabled(!viewState.canConfirmRename)
        } message: {
            Text("Enter a new name for this offline region.")
        }
        .onChange(of: regions) { _, newRegions in
            syncViewState(with: newRegions)
        }
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(
            get: { viewState.pendingRenameRegion != nil },
            set: { isPresented in
                if !isPresented {
                    viewState = viewState.dismissingRename()
                }
            }
        )
    }

    private func syncViewState(with regions: [OfflineRegionListItem]) {
        viewState = OfflineRegionsListState(regions: regions)
    }
}

private struct OfflineRegionCard: View {
    let region: OfflineRegionListItem
    let onOpenRegion: () -> Void
    let onRenameRegion: () -> Void
    let onDeleteRegion: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpenRegion) {
                HStack(spacing: 12) {
                    Text(region.userLabel)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 12)

                    if let downloadPercent = region.downloadPercent {
                        Text("\(downloadPercent)%")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button(action: onRenameRegion) {
                    Label("Rename", systemImage: "pencil")
                }

                Button(role: .destructive, action: onDeleteRegion) {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More options")
        }
        .padding(.leading, 12)
        .padding(.top, 8)
        .padding(.trailing, 4)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.18), lineWidth: 1)
        }
    }
}
