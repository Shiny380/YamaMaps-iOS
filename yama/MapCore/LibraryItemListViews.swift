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
            Button("Info", systemImage: "info.circle", action: onInfoRequested)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDeleteRequested)
        }
    }
}

struct LibraryCloudOnlyPlanRowView: View {
    let row: CloudOnlyPlanRow
    let onRestoreRequested: () async -> Void
    @State private var isRestoring = false

    var body: some View {
        Button {
            guard !isRestoring else { return }
            isRestoring = true
            Task {
                defer { isRestoring = false }
                await onRestoreRequested()
            }
        } label: {
            LibraryRestoreRowLabel(
                title: libraryItemDisplayTitle(row.summary.name),
                timestamp: formatLibraryCloudDateTime(row.summary.updatedAt),
                isRestoring: isRestoring
            )
        }
        .disabled(isRestoring)
        .accessibilityLabel("Restore \(libraryItemDisplayTitle(row.summary.name))")
    }
}

struct LibraryCloudOnlyActivityRowView: View {
    let row: CloudOnlyActivityRow
    let onRestoreRequested: () async -> Void
    @State private var isRestoring = false

    var body: some View {
        Button {
            guard !isRestoring else { return }
            isRestoring = true
            Task {
                defer { isRestoring = false }
                await onRestoreRequested()
            }
        } label: {
            LibraryRestoreRowLabel(
                title: libraryItemDisplayTitle(row.activity.name),
                timestamp: formatLibraryCloudDateTime(row.activity.createdAt),
                isRestoring: isRestoring
            )
        }
        .disabled(isRestoring)
        .accessibilityLabel("Restore \(libraryItemDisplayTitle(row.activity.name))")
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

private struct LibraryRestoreRowLabel: View {
    let title: String
    let timestamp: String?
    let isRestoring: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                LibrarySyncStatusChipView(chip: LibraryActivitySyncUIState.cloudOnly.chip)
                if let timestamp {
                    Text(timestamp)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isRestoring {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "arrow.down.circle")
                    .font(.title2)
                    .frame(width: 44, height: 44)
            }
        }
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
        Label(chip.label, systemImage: iconName)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(foregroundStyle)
            .background(backgroundStyle, in: Capsule())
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
