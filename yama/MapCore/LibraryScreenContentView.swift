import Foundation
import SwiftUI

struct LibraryScreenContentView: View {
    let selectedTab: Binding<LibraryTab>
    let isLoading: Bool
    let emptyMessage: String
    let content: LibraryLoadedContent
    let toastMessage: String?
    let onCanvasOpenRequested: (LibraryCanvasRow) -> Void
    let onCanvasExportRequested: (LibraryCanvasRow) -> Void
    let onCanvasInfoRequested: (LibraryCanvasRow) -> Void
    let onCanvasDeleteRequested: (LibraryCanvasRow) -> Void
    let onRecordingOpenRequested: (LibraryRecordingRow) -> Void
    let onRecordingTrackRequested: (LibraryRecordingRow) -> Void
    let onRecordingExportRequested: (LibraryRecordingRow) -> Void
    let onRecordingInfoRequested: (LibraryRecordingRow) -> Void
    let onRecordingDeleteRequested: (LibraryRecordingRow) -> Void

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
                .padding(.bottom, 12)

                Group {
                    if isLoading {
                        LibraryLoadingView()
                    } else if selectedTab.wrappedValue == .activities, !content.recordingGroups.isEmpty {
                        LibraryRecordingGroupListView(
                            groups: content.recordingGroups,
                            onOpenRequested: onRecordingOpenRequested,
                            onTrackRequested: onRecordingTrackRequested,
                            onExportRequested: onRecordingExportRequested,
                            onInfoRequested: onRecordingInfoRequested,
                            onDeleteRequested: onRecordingDeleteRequested
                        )
                    } else if selectedTab.wrappedValue == .plans, !content.canvasGroups.isEmpty {
                        LibraryCanvasGroupListView(
                            groups: content.canvasGroups,
                            onOpenRequested: onCanvasOpenRequested,
                            onExportRequested: onCanvasExportRequested,
                            onInfoRequested: onCanvasInfoRequested,
                            onDeleteRequested: onCanvasDeleteRequested
                        )
                    } else {
                        LibraryEmptyStateView(
                            tab: selectedTab.wrappedValue,
                            message: emptyMessage
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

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

    var body: some View {
        ContentUnavailableView(
            tab.title,
            systemImage: tab.systemImage,
            description: Text(message)
        )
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
    let groups: [LibraryRegionGroup<LibraryCanvasRow>]
    let onOpenRequested: (LibraryCanvasRow) -> Void
    let onExportRequested: (LibraryCanvasRow) -> Void
    let onInfoRequested: (LibraryCanvasRow) -> Void
    let onDeleteRequested: (LibraryCanvasRow) -> Void

    var body: some View {
        List {
            ForEach(groups, id: \.regionID) { group in
                Section(group.regionDisplayLabel) {
                    ForEach(group.items, id: \.canvas.id) { row in
                        LibraryCanvasRowView(
                            row: row,
                            onOpenRequested: { onOpenRequested(row) },
                            onExportRequested: { onExportRequested(row) },
                            onInfoRequested: { onInfoRequested(row) },
                            onDeleteRequested: { onDeleteRequested(row) }
                        )
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

private struct LibraryRecordingGroupListView: View {
    let groups: [LibraryRegionGroup<LibraryRecordingRow>]
    let onOpenRequested: (LibraryRecordingRow) -> Void
    let onTrackRequested: (LibraryRecordingRow) -> Void
    let onExportRequested: (LibraryRecordingRow) -> Void
    let onInfoRequested: (LibraryRecordingRow) -> Void
    let onDeleteRequested: (LibraryRecordingRow) -> Void

    var body: some View {
        List {
            ForEach(groups, id: \.regionID) { group in
                Section(group.regionDisplayLabel) {
                    ForEach(group.items, id: \.recording.id) { row in
                        LibraryRecordingRowView(
                            row: row,
                            onOpenRequested: { onOpenRequested(row) },
                            onTrackRequested: { onTrackRequested(row) },
                            onExportRequested: { onExportRequested(row) },
                            onInfoRequested: { onInfoRequested(row) },
                            onDeleteRequested: { onDeleteRequested(row) }
                        )
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

private struct LibraryCanvasRowView: View {
    let row: LibraryCanvasRow
    let onOpenRequested: () -> Void
    let onExportRequested: () -> Void
    let onInfoRequested: () -> Void
    let onDeleteRequested: () -> Void

    var body: some View {
        LibraryItemRowView(
            systemImage: "paintbrush",
            title: libraryItemDisplayTitle(row.canvas.name),
            updatedAtEpochMilliseconds: row.updatedAtEpochMilliseconds,
            actionsAccessibilityLabel: "Canvas actions",
            onTapRequested: onOpenRequested
        ) {
            HStack(spacing: 6) {
                LibraryCanvasSyncBadgeView(sync: row.sync)
                if row.showsPublishedBadge {
                    LibraryCanvasPublishedBadgeView()
                }
            }
        } menuContent: {
            Button("Export", systemImage: "square.and.arrow.up", action: onExportRequested)
            Button("Info", systemImage: "info.circle", action: onInfoRequested)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDeleteRequested)
        }
    }
}

private struct LibraryRecordingRowView: View {
    let row: LibraryRecordingRow
    let onOpenRequested: () -> Void
    let onTrackRequested: () -> Void
    let onExportRequested: () -> Void
    let onInfoRequested: () -> Void
    let onDeleteRequested: () -> Void

    var body: some View {
        LibraryItemRowView(
            systemImage: "figure.walk",
            title: libraryItemDisplayTitle(row.recording.name),
            updatedAtEpochMilliseconds: row.updatedAtEpochMilliseconds,
            actionsAccessibilityLabel: "Recording actions",
            onTapRequested: onOpenRequested
        ) {
            Button("Track", systemImage: "location.fill", action: onTrackRequested)
            Button("Export", systemImage: "square.and.arrow.up", action: onExportRequested)
            Button("Info", systemImage: "info.circle", action: onInfoRequested)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDeleteRequested)
        }
    }
}

private struct LibraryItemRowView<Badges: View, MenuContent: View>: View {
    let systemImage: String
    let title: String
    let updatedAtEpochMilliseconds: Int64
    let actionsAccessibilityLabel: String
    let onTapRequested: (() -> Void)?
    @ViewBuilder let badges: () -> Badges
    @ViewBuilder let menuContent: () -> MenuContent

    init(
        systemImage: String,
        title: String,
        updatedAtEpochMilliseconds: Int64,
        actionsAccessibilityLabel: String,
        onTapRequested: (() -> Void)? = nil,
        @ViewBuilder badges: @escaping () -> Badges = { EmptyView() },
        @ViewBuilder menuContent: @escaping () -> MenuContent
    ) {
        self.systemImage = systemImage
        self.title = title
        self.updatedAtEpochMilliseconds = updatedAtEpochMilliseconds
        self.actionsAccessibilityLabel = actionsAccessibilityLabel
        self.onTapRequested = onTapRequested
        self.badges = badges
        self.menuContent = menuContent
    }

    var body: some View {
        HStack(spacing: 12) {
            if let onTapRequested {
                Button(action: onTapRequested) {
                    rowContent
                }
                .buttonStyle(.plain)
            } else {
                rowContent
            }

            Menu(content: menuContent) {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(actionsAccessibilityLabel)
        }
        .padding(.vertical, 2)
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .foregroundStyle(.primary)
                badges()
                Text("Updated \(formatLibraryDateTime(epochMilliseconds: updatedAtEpochMilliseconds))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct LibraryCanvasSyncBadgeView: View {
    let sync: LibraryCanvasSyncUIState

    var body: some View {
        Label(sync.label, systemImage: iconName)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(foregroundStyle)
            .background(backgroundStyle, in: Capsule())
    }

    private var iconName: String {
        switch sync.badge {
        case .localOnly:
            "icloud.slash"
        case .clean:
            "checkmark.circle.fill"
        case .dirty:
            "arrow.trianglehead.clockwise.icloud"
        case .syncing:
            "arrow.trianglehead.2.clockwise"
        case .outOfDate, .conflict:
            "exclamationmark.triangle.fill"
        case .error:
            "xmark.octagon.fill"
        }
    }

    private var foregroundStyle: Color {
        switch sync.badge {
        case .clean:
            .white
        case .localOnly:
            .secondary
        default:
            .primary
        }
    }

    private var backgroundStyle: Color {
        switch sync.badge {
        case .localOnly:
            .secondary.opacity(0.15)
        case .clean:
            Color(red: 11 / 255, green: 87 / 255, blue: 208 / 255)
        case .dirty:
            Color(uiColor: .secondarySystemFill)
        case .syncing:
            Color(uiColor: .tertiarySystemFill)
        case .outOfDate, .conflict, .error:
            Color(uiColor: .systemRed).opacity(0.18)
        }
    }
}

struct LibraryCanvasPublishedBadgeView: View {
    var body: some View {
        Text("Published")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(.white)
            .background(Color(red: 126 / 255, green: 87 / 255, blue: 194 / 255), in: Capsule())
    }
}
