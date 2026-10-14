import SwiftUI

struct LibraryCanvasRowView: View {
    let row: LibraryCanvasRow
    let onOpenRequested: () -> Void
    let onExportRequested: () -> Void
    var onCopyRequested: ((SavedCanvas, String, Bool) -> Void)? = nil
    let onInfoRequested: () -> Void
    let onDeleteRequested: () -> Void
    var isCurrent = false
    @State private var isPresentingCopy = false

    var body: some View {
        LibraryItemRowView(
            title: libraryItemDisplayTitle(row.canvas.name),
            timestampEpochMilliseconds: row.updatedAtEpochMilliseconds,
            actionsAccessibilityLabel: "Canvas actions",
            onTapRequested: onOpenRequested
        ) {
            LibraryBadgeFlowLayout {
                LibrarySyncStatusChipView(chip: row.sync.chip)
                if row.showsPublishedBadge {
                    LibraryCanvasPublishedBadgeView()
                }
                if isCurrent {
                    Text("Current")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .fixedSize(horizontal: true, vertical: true)
                }
                if row.canvas.isSharedPlan {
                    SharedPlanIndicatorView(
                        permission: row.canvas.effectiveCloudPermission,
                        isLinkAccess: row.canvas.isLinkOnlyCloudAccess
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } menuContent: {
            Button("Export", systemImage: "square.and.arrow.up", action: onExportRequested)
                .disabled(!row.canvas.canCopyOrExportCloudDocument)
            if onCopyRequested != nil {
                Button("Create Copy", systemImage: "doc.on.doc") {
                    isPresentingCopy = true
                }
                .disabled(!row.canvas.canCopyOrExportCloudDocument)
            }
            Button("Info", systemImage: "info.circle", action: onInfoRequested)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDeleteRequested)
        }
        .sheet(isPresented: $isPresentingCopy) {
            CanvasCopyDialogView(
                sourceName: row.canvas.name,
                onDismiss: { isPresentingCopy = false },
                onConfirm: { name, enableSync in
                    isPresentingCopy = false
                    onCopyRequested?(row.canvas, name, enableSync)
                }
            )
            .presentationDetents([.height(260), .medium])
            .presentationDragIndicator(.visible)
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
                LibraryBadgeFlowLayout {
                    LibrarySyncStatusChipView(chip: LibraryActivitySyncUIState.cloudOnly.chip)
                    if let sharedPermission {
                        SharedPlanIndicatorView(permission: sharedPermission)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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

private struct LibraryBadgeFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 5
    var verticalSpacing: CGFloat = 4

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var measuredWidth: CGFloat = 0
        var measuredHeight: CGFloat = 0
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let nextWidth = rowWidth == 0
                ? size.width
                : rowWidth + horizontalSpacing + size.width

            if rowWidth > 0 && nextWidth > maxWidth {
                measuredWidth = max(measuredWidth, rowWidth)
                measuredHeight += rowHeight + verticalSpacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = nextWidth
                rowHeight = max(rowHeight, size.height)
            }
        }

        measuredWidth = max(measuredWidth, rowWidth)
        measuredHeight += rowHeight

        return CGSize(
            width: maxWidth.isFinite ? min(measuredWidth, maxWidth) : measuredWidth,
            height: measuredHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }

            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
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
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .foregroundStyle(foregroundStyle)
        .fixedSize(horizontal: true, vertical: true)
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
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .foregroundStyle(.white)
            .fixedSize(horizontal: true, vertical: true)
            .background(Color(red: 126 / 255, green: 87 / 255, blue: 194 / 255), in: Capsule())
    }
}
