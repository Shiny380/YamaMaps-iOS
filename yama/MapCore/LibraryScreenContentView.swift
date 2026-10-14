import Foundation
import SwiftUI

struct LibraryScreenContentView: View {
    let selectedTab: Binding<LibraryTab>
    let planOwnershipFilter: Binding<PlanOwnershipFilter>
    let currentUserID: String
    let isLoading: Bool
    let emptyMessage: String
    let content: LibraryLoadedContent
    let cloudOnlyActivities: [CloudOnlyActivityRow]
    let toastMessage: String?
    let onRefreshRequested: () async -> Void
    let onCanvasOpenRequested: (LibraryCanvasRow) -> Void
    let onCanvasExportRequested: (LibraryCanvasRow) -> Void
    var onCanvasCopyRequested: ((LibraryCanvasRow, String, Bool) -> Void)? = nil
    let onCanvasInfoRequested: (LibraryCanvasRow) -> Void
    let onCanvasDeleteRequested: (LibraryCanvasRow) -> Void
    let onCloudPlanOpenRequested: (CloudOnlyPlanRow) async -> Void
    let onCloudPlanRestoreRequested: (CloudOnlyPlanRow) async -> Void
    let onRecordingOpenRequested: (LibraryRecordingRow) -> Void
    let onRecordingTrackRequested: (LibraryRecordingRow) -> Void
    let onRecordingExportRequested: (LibraryRecordingRow) -> Void
    let onRecordingInfoRequested: (LibraryRecordingRow) -> Void
    let onRecordingDeleteRequested: (LibraryRecordingRow) -> Void
    let onCloudActivityOpenRequested: (CloudOnlyActivityRow) async -> Void
    let onRemoteActivityRestoreRequested: (CloudOnlyActivityRow) async -> Void

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Picker("Library", selection: selectedTab) {
                    ForEach(LibraryTab.allCases, id: \.rawValue) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, selectedTab.wrappedValue == .plans ? 6 : 12)

                if selectedTab.wrappedValue == .plans {
                    PlanOwnershipFilterView(selection: planOwnershipFilter)
                        .padding(.horizontal)
                        .padding(.bottom, 10)
                }

                Group {
                    if isLoading {
                        LibraryLoadingView()
                    } else if selectedTab.wrappedValue == .activities, !content.recordingGroups.isEmpty || !cloudOnlyActivities.isEmpty {
                        LibraryRecordingGroupListView(
                            groups: buildActivityLibraryGroups(
                                localGroups: content.recordingGroups,
                                cloudOnlyActivities: cloudOnlyActivities
                            ),
                            onOpenRequested: onRecordingOpenRequested,
                            onTrackRequested: onRecordingTrackRequested,
                            onExportRequested: onRecordingExportRequested,
                            onInfoRequested: onRecordingInfoRequested,
                            onDeleteRequested: onRecordingDeleteRequested,
                            onCloudActivityOpenRequested: onCloudActivityOpenRequested,
                            onRemoteActivityRestoreRequested: onRemoteActivityRestoreRequested,
                            onRefreshRequested: onRefreshRequested
                        )
                    } else if selectedTab.wrappedValue == .plans, !content.canvasGroups.isEmpty || !content.cloudOnlyPlanRows.isEmpty {
                        LibraryCanvasGroupListView(
                            groups: filterPlanLibraryGroups(
                                buildPlanLibraryGroups(
                                    localGroups: content.canvasGroups,
                                    cloudOnlyRows: content.cloudOnlyPlanRows
                                ),
                                filter: planOwnershipFilter.wrappedValue,
                                currentUserID: currentUserID
                            ),
                            currentUserID: currentUserID,
                            onOpenRequested: onCanvasOpenRequested,
                            onExportRequested: onCanvasExportRequested,
                            onCopyRequested: onCanvasCopyRequested,
                            onInfoRequested: onCanvasInfoRequested,
                            onDeleteRequested: onCanvasDeleteRequested,
                            onCloudPlanOpenRequested: onCloudPlanOpenRequested,
                            onCloudPlanRestoreRequested: onCloudPlanRestoreRequested,
                            onRefreshRequested: onRefreshRequested
                        )
                    } else {
                        LibraryEmptyStateView(
                            tab: selectedTab.wrappedValue,
                            message: emptyMessage,
                            onRefreshRequested: onRefreshRequested
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))

            if let toastMessage {
                LibraryToastOverlay(message: toastMessage)
            }
        }
    }
}

private struct LibraryLoadingView: View {
    var body: some View {
        VStack {
            Spacer()
            ProgressView("Loading library…")
            Spacer()
        }
    }
}

private struct LibraryEmptyStateView: View {
    let tab: LibraryTab
    let message: String
    let onRefreshRequested: () async -> Void

    var body: some View {
        ScrollView {
            ContentUnavailableView(
                tab.title,
                systemImage: tab.systemImage,
                description: Text(message)
            )
            .frame(maxWidth: .infinity, minHeight: 320)
        }
        .refreshable {
            await onRefreshRequested()
        }
    }
}

private struct LibraryToastOverlay: View {
    let message: String

    var body: some View {
        MapSceneToastView(message: message)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 28)
            .transition(.opacity)
    }
}

private struct LibraryCanvasGroupListView: View {
    let groups: [LibraryRegionGroup<LibraryPlanRow>]
    let currentUserID: String
    let onOpenRequested: (LibraryCanvasRow) -> Void
    let onExportRequested: (LibraryCanvasRow) -> Void
    var onCopyRequested: ((LibraryCanvasRow, String, Bool) -> Void)? = nil
    let onInfoRequested: (LibraryCanvasRow) -> Void
    let onDeleteRequested: (LibraryCanvasRow) -> Void
    let onCloudPlanOpenRequested: (CloudOnlyPlanRow) async -> Void
    let onCloudPlanRestoreRequested: (CloudOnlyPlanRow) async -> Void
    let onRefreshRequested: () async -> Void

    var body: some View {
        List {
            ForEach(groups, id: \.regionID) { group in
                Section(group.regionDisplayLabel) {
                    ForEach(group.items, id: \.id) { row in
                        switch row {
                        case .local(let local):
                            LibraryCanvasRowView(
                                row: local,
                                onOpenRequested: { onOpenRequested(local) },
                                onExportRequested: { onExportRequested(local) },
                                onCopyRequested: onCopyRequested.map { callback in
                                    { _, name, enableSync in
                                        callback(local, name, enableSync)
                                    }
                                },
                                onInfoRequested: { onInfoRequested(local) },
                                onDeleteRequested: { onDeleteRequested(local) }
                            )
                        case .cloud(let cloud):
                            LibraryCloudOnlyPlanRowView(
                                row: cloud,
                                currentUserID: currentUserID,
                                onOpenRequested: { await onCloudPlanOpenRequested(cloud) },
                                onRestoreRequested: { await onCloudPlanRestoreRequested(cloud) }
                            )
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await onRefreshRequested()
        }
    }
}

private struct LibraryRecordingGroupListView: View {
    let groups: [LibraryActivityGroup]
    let onOpenRequested: (LibraryRecordingRow) -> Void
    let onTrackRequested: (LibraryRecordingRow) -> Void
    let onExportRequested: (LibraryRecordingRow) -> Void
    let onInfoRequested: (LibraryRecordingRow) -> Void
    let onDeleteRequested: (LibraryRecordingRow) -> Void
    let onCloudActivityOpenRequested: (CloudOnlyActivityRow) async -> Void
    let onRemoteActivityRestoreRequested: (CloudOnlyActivityRow) async -> Void
    let onRefreshRequested: () async -> Void

    var body: some View {
        List {
            ForEach(groups) { group in
                Section(group.title) {
                    ForEach(group.items) { item in
                        switch item {
                        case .local(let row):
                            LibraryRecordingRowView(
                                row: row,
                                onOpenRequested: { onOpenRequested(row) },
                                onTrackRequested: { onTrackRequested(row) },
                                onExportRequested: { onExportRequested(row) },
                                onInfoRequested: { onInfoRequested(row) },
                                onDeleteRequested: { onDeleteRequested(row) }
                            )
                        case .cloud(let row):
                            LibraryCloudOnlyActivityRowView(
                                row: row,
                                onOpenRequested: { await onCloudActivityOpenRequested(row) },
                                onRestoreRequested: { await onRemoteActivityRestoreRequested(row) }
                            )
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await onRefreshRequested()
        }
    }
}
