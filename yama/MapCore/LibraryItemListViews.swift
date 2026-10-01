import SwiftUI

struct LibraryCanvasRowView: View {
    let row: LibraryCanvasRow
    let onOpenRequested: () -> Void
    let onExportRequested: () -> Void
    let onInfoRequested: () -> Void
    let onDeleteRequested: () -> Void
    var isCurrent = false

    var body: some View {
        LibraryItemRowView(
            title: libraryItemDisplayTitle(row.canvas.name),
            timestampEpochMilliseconds: row.updatedAtEpochMilliseconds,
            actionsAccessibilityLabel: "Canvas actions",
            onTapRequested: onOpenRequested
        ) {
            HStack(spacing: 6) {
                LibrarySyncStatusChipView(chip: row.sync.chip)
                if row.canvas.isSharedPlan {
                    SharedPlanIndicatorView(
                        permission: row.canvas.effectiveCloudPermission,
                        isLinkAccess: row.canvas.isLinkOnlyCloudAccess
                    )
                }
                if row.showsPublishedBadge {
                    LibraryCanvasPublishedBadgeView()
                }
                if isCurrent {
                    Text("Current")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
        } menuContent: {
            Button("Export", systemImage: "square.and.arrow.up", action: onExportRequested)
                .disabled(!row.canvas.canCopyOrExportCloudDocument)
            Button("Info", systemImage: "info.circle", action: onInfoRequested)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDeleteRequested)
        }
    }
}

struct LibraryCloudOnlyPlanRowView: View {
    let row: CloudOnlyPlanRow
    let currentUserID: String
    let onOpenRequested: () async -> Void
    let onRestoreRequested: () async -> Void
    @State private var isOpening = false
    @State private var isRestoring = false

    var body: some View {
        LibraryCloudOnlyRowView(
            title: libraryItemDisplayTitle(row.summary.name),
            timestamp: formatLibraryCloudDateTime(row.summary.updatedAt),
            sharedPermission: row.summary.isShared(with: currentUserID) ? row.summary.permission : nil,
            onOpenRequested: onOpenRequested,
            onRestoreRequested: onRestoreRequested,
            isOpening: $isOpening,
            isRestoring: $isRestoring
        )
    }
}

struct LibraryCloudOnlyActivityRowView: View {
    let row: CloudOnlyActivityRow
    let onOpenRequested: () async -> Void
    let onRestoreRequested: () async -> Void
    @State private var isOpening = false
    @State private var isRestoring = false

    var body: some View {
        LibraryCloudOnlyRowView(
            title: libraryItemDisplayTitle(row.activity.name),
            timestamp: formatLibraryCloudDateTime(row.activity.createdAt),
            sharedPermission: nil,
            onOpenRequested: onOpenRequested,
            onRestoreRequested: onRestoreRequested,
            isOpening: $isOpening,
            isRestoring: $isRestoring
        )
    }
}

private struct LibraryCloudOnlyRowView: View {
    let title: String
    let timestamp: String?
    let sharedPermission: GeoJSONDocumentPermission?
    let onOpenRequested: () async -> Void
    let onRestoreRequested: () async -> Void
    @Binding var isOpening: Bool
    @Binding var isRestoring: Bool

    private var isBusy: Bool { isOpening || isRestoring }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                guard !isBusy else { return }
                isOpening = true
                Task {
                    defer { isOpening = false }
                    await onOpenRequested()
                }
            } label: {
                LibraryCloudRowLabel(
                    title: title,
                    timestamp: timestamp,
                    sharedPermission: sharedPermission,
                    isOpening: isOpening
                )
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityLabel("Open \(title)")

            Button {
                guard !isBusy else { return }
                isRestoring = true
                Task {
                    defer { isRestoring = false }
                    await onRestoreRequested()
                }
            } label: {
                Group {
                    if isRestoring {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .font(.title2)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .disabled(isBusy)
            .accessibilityLabel("Restore \(title)")
        }
    }
}

struct RecordingDeleteConfirmationState: Identifiable {
    let id = UUID()
    let row: LibraryRecordingRow

    var hasCloudCopy: Bool {
        row.activitySyncState?.version != nil
    }
}

struct LibraryRecordingRowView: View {
    let row: LibraryRecordingRow
    let onOpenRequested: () -> Void
    let onTrackRequested: () -> Void
    let onExportRequested: () -> Void
    let onInfoRequested: () -> Void
    let onDeleteRequested: () -> Void

    var body: some View {
        LibraryItemRowView(
            title: libraryItemDisplayTitle(row.recording.name),
            timestampEpochMilliseconds: row.createdAtEpochMilliseconds,
            actionsAccessibilityLabel: "Recording actions",
            onTapRequested: onOpenRequested
        ) {
            LibrarySyncStatusChipView(chip: row.sync.chip)
        } menuContent: {
            Button("Track", systemImage: "location.fill", action: onTrackRequested)
            Button("Export", systemImage: "square.and.arrow.up", action: onExportRequested)
            Button("Info", systemImage: "info.circle", action: onInfoRequested)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDeleteRequested)
        }
    }
}

private struct LibraryCloudRowLabel: View {
    let title: String
    let timestamp: String?
    let sharedPermission: GeoJSONDocumentPermission?
    let isOpening: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).foregroundStyle(.primary)
                LibrarySyncStatusChipView(chip: LibraryActivitySyncUIState.cloudOnly.chip)
                if let sharedPermission {
                    SharedPlanIndicatorView(permission: sharedPermission)
                }
                if let timestamp {
                    Text(timestamp)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if isOpening {
                ProgressView().controlSize(.small)
            }
        }
        .contentShape(Rectangle())
    }
}

struct LibraryItemRowView<Badges: View, MenuContent: View>: View {
    let title: String
    let timestampEpochMilliseconds: Int64
    let actionsAccessibilityLabel: String
    let onTapRequested: (() -> Void)?
    @ViewBuilder let badges: () -> Badges
    @ViewBuilder let menuContent: () -> MenuContent

    init(
        title: String,
        timestampEpochMilliseconds: Int64,
        actionsAccessibilityLabel: String,
        onTapRequested: (() -> Void)? = nil,
        @ViewBuilder badges: @escaping () -> Badges = { EmptyView() },
        @ViewBuilder menuContent: @escaping () -> MenuContent
    ) {
        self.title = title
        self.timestampEpochMilliseconds = timestampEpochMilliseconds
        self.actionsAccessibilityLabel = actionsAccessibilityLabel
        self.onTapRequested = onTapRequested
        self.badges = badges
        self.menuContent = menuContent
    }

    var body: some View {
        HStack(spacing: 12) {
            if let onTapRequested {
                Button(action: onTapRequested) { rowContent }
                    .buttonStyle(.plain)
            } else {
                rowContent
            }
            ListItemOverflowMenu(accessibilityLabel: actionsAccessibilityLabel, content: menuContent)
        }
        .padding(.vertical, 2)
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).foregroundStyle(.primary)
                badges()
                Text(formatLibraryDateTime(epochMilliseconds: timestampEpochMilliseconds))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct LibrarySyncStatusChipView: View {
    let chip: LibrarySyncStatusChip

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
            Text(chip.label)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(foregroundStyle)
        .background(backgroundStyle, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(chip.label)
    }

    private var iconName: String {
        switch chip.kind {
        case .localOnly, .syncOff: "icloud.slash"
        case .pending: "arrow.trianglehead.clockwise.icloud"
        case .syncing: "arrow.trianglehead.2.clockwise"
        case .synced: "checkmark.circle.fill"
        case .paused: "pause.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .removing: "trash.circle.fill"
        case .cloud: "icloud.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    private var foregroundStyle: Color {
        switch chip.kind {
        case .synced: .white
        case .localOnly, .syncOff, .cloud: .secondary
        case .paused, .failed, .warning, .pending, .syncing, .removing: .primary
        }
    }

    private var backgroundStyle: Color {
        switch chip.kind {
        case .synced:
            Color(red: 11 / 255, green: 87 / 255, blue: 208 / 255)
        case .localOnly, .syncOff, .cloud:
            .secondary.opacity(0.15)
        case .pending:
            Color(uiColor: .secondarySystemFill)
        case .syncing, .removing:
            Color(uiColor: .tertiarySystemFill)
        case .paused:
            Color(uiColor: .systemOrange).opacity(0.18)
        case .failed, .warning:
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
