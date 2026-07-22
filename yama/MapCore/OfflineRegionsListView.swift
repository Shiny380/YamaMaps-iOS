import SwiftUI

struct OfflineRegionsListState: Equatable, Sendable {
    let regions: [OfflineRegionListItem]
    var pendingRenameRegionID: String?
    var renameText: String
    var isRenaming: Bool

    init(
        regions: [OfflineRegionListItem],
        pendingRenameRegionID: String? = nil,
        renameText: String = "",
        isRenaming: Bool = false
    ) {
        self.regions = regions
        self.pendingRenameRegionID = pendingRenameRegionID
        self.renameText = renameText
        self.isRenaming = isRenaming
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
            renameText: renameText,
            isRenaming: isRenaming
        )
    }

    func submittingRename() -> OfflineRegionsListState {
        OfflineRegionsListState(
            regions: regions,
            pendingRenameRegionID: pendingRenameRegionID,
            renameText: renameText,
            isRenaming: true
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
    let onRenameRegion: (OfflineRegionListItem, String) async -> Bool
    let onDeleteRegion: (OfflineRegionListItem) async -> Void

    @State private var viewState: OfflineRegionsListState

    init(
        regions: [OfflineRegionListItem],
        onRefresh: @escaping () async -> Void,
        onOpenRegion: @escaping (OfflineRegionListItem) -> Void,
        onRenameRegion: @escaping (OfflineRegionListItem, String) async -> Bool,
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
                VStack {
                    Spacer()
                    Text("No offline regions found")
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .sheet(isPresented: renameSheetBinding) {
            if let pendingRenameRegion = viewState.pendingRenameRegion {
                OfflineRegionRenameSheet(
                    regionName: Binding(
                        get: { viewState.renameText },
                        set: { viewState = viewState.updateRenameText($0) }
                    ),
                    isSaving: viewState.isRenaming,
                    canSave: viewState.canConfirmRename,
                    onDismiss: {
                        guard !viewState.isRenaming else {
                            return
                        }
                        viewState = viewState.dismissingRename()
                    },
                    onConfirm: {
                        let requestedName = viewState.renameText
                        viewState = viewState.submittingRename()
                        Task {
                            let didRename = await onRenameRegion(pendingRenameRegion, requestedName)
                            if didRename {
                                viewState = viewState.dismissingRename()
                            } else {
                                viewState = OfflineRegionsListState(
                                    regions: regions,
                                    pendingRenameRegionID: pendingRenameRegion.id,
                                    renameText: requestedName
                                )
                            }
                        }
                    }
                )
                .presentationDetents([.height(220)])
                .presentationDragIndicator(.visible)
            }
        }
        .onChange(of: regions) { _, newRegions in
            syncViewState(with: newRegions)
        }
    }

    private var renameSheetBinding: Binding<Bool> {
        Binding(
            get: { viewState.pendingRenameRegion != nil },
            set: { isPresented in
                if !isPresented && !viewState.isRenaming {
                    viewState = viewState.dismissingRename()
                }
            }
        )
    }

    private func syncViewState(with regions: [OfflineRegionListItem]) {
        let pendingRenameRegionID = viewState.pendingRenameRegionID
        let shouldKeepPendingRename = pendingRenameRegionID.flatMap { regionID in
            regions.first { $0.id == regionID }
        } != nil

        viewState = OfflineRegionsListState(
            regions: regions,
            pendingRenameRegionID: shouldKeepPendingRename ? pendingRenameRegionID : nil,
            renameText: shouldKeepPendingRename ? viewState.renameText : "",
            isRenaming: shouldKeepPendingRename ? viewState.isRenaming : false
        )
    }
}

private struct OfflineRegionCard: View {
    let region: OfflineRegionListItem
    let onOpenRegion: () -> Void
    let onRenameRegion: () -> Void
    let onDeleteRegion: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onOpenRegion) {
                HStack(spacing: 0) {
                    Text(region.userLabel)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Group {
                        if let downloadPercent = region.downloadPercent {
                            Text("\(downloadPercent)%")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 64, alignment: .trailing)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()
                .frame(width: 8)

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
                    .frame(width: 44, height: 44)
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

private struct OfflineRegionRenameSheet: View {
    @Binding var regionName: String
    let isSaving: Bool
    let canSave: Bool
    let onDismiss: () -> Void
    let onConfirm: () -> Void
    @FocusState private var isNameFieldFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Region") {
                    TextField("Region name", text: $regionName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($isNameFieldFocused)
                        .submitLabel(.done)
                        .disabled(isSaving)
                        .onSubmit {
                            guard canSave, !isSaving else {
                                return
                            }
                            onConfirm()
                        }
                }
            }
            .navigationTitle("Rename region")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                        .disabled(isSaving)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: onConfirm) {
                        if isSaving {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Save")
                            }
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .task {
            if !isSaving {
                isNameFieldFocused = true
            }
        }
        .onChange(of: isSaving) { _, newValue in
            if !newValue {
                isNameFieldFocused = true
            }
        }
    }
}
