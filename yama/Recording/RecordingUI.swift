import SwiftUI

struct RecordingPaletteView: View {
    let snapshot: RecordingSessionSnapshot
    let recordedDurationMilliseconds: Int64?
    let stats: RecordedRouteStats?
    let onStartOrResume: () -> Void
    let onPause: () -> Void
    let onCancel: () -> Void
    let onSave: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(recordingPaletteTitle)
                .font(.footnote)
            RouteStatsGridView(
                recordedDurationMilliseconds: recordedDurationMilliseconds,
                stats: stats
            )
            if let warning = snapshot.recordingWarningMessage {
                Text(warning)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if let interruption = snapshot.interruptionMessage {
                Text(interruption)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            HStack(spacing: 8) {
                PaletteCircleButton(
                    systemImage: snapshot.status == .recording ? "pause.fill" : "play.fill",
                    accessibilityLabel: snapshot.status == .recording ? "Pause recording" : recordingPrimaryActionLabel,
                    action: snapshot.status == .recording ? onPause : onStartOrResume
                )
                PaletteCircleButton(
                    systemImage: "square.and.arrow.down.fill",
                    tint: .green,
                    isEnabled: snapshot.canSave,
                    accessibilityLabel: "Save recording",
                    action: onSave
                )
                Spacer(minLength: 0)
                PaletteCircleButton(
                    systemImage: "trash.fill",
                    tint: .red,
                    accessibilityLabel: "Discard recording",
                    action: onCancel
                )
                PaletteCircleButton(
                    systemImage: "xmark",
                    accessibilityLabel: "Close recording",
                    action: onClose
                )
            }
        }
        .frame(maxWidth: 280, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var recordingPrimaryActionLabel: String {
        switch resolveRecordingPrimaryAction(snapshot) {
        case .start:
            "Start recording"
        case .resume:
            "Resume recording"
        case .pause:
            "Pause recording"
        }
    }

    private var recordingPaletteTitle: String {
        switch snapshot.status {
        case .idle:
            "Recording ready"
        case .recording:
            "Recording"
        case .paused:
            "Recording paused"
        }
    }
}

struct SavedRoutePaletteView: View {
    let displayedSavedRoute: DisplayedSavedRecording
    let isTrackingRoute: Bool
    let showsInfo: Bool
    let onInfo: () -> Void
    let onTrackRoute: () -> Void
    let onClose: () -> Void

    private var isTrackEnabled: Bool {
        !isTrackingRoute && canTrackDisplayedSavedRoute(displayedSavedRoute)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(displayedSavedRoute.recording.name)
                    .font(.footnote)
                RouteStatsGridView(
                    recordedDurationMilliseconds: displayedSavedRoute.recordedDurationMilliseconds,
                    stats: displayedSavedRoute.stats
                )
            }

            VStack(alignment: .trailing, spacing: 8) {
                Button(isTrackingRoute ? "Tracking" : "Track") {
                    onTrackRoute()
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(MapChromeStyle.foreground)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(MapChromeStyle.secondaryBackground, in: Capsule())
                .disabled(!isTrackEnabled)
                .opacity(isTrackEnabled ? 1 : MapChromeStyle.disabledForegroundAlpha)

                HStack(spacing: 8) {
                    if showsInfo {
                        PaletteCircleButton(
                            systemImage: "info.circle",
                            accessibilityLabel: "Route info",
                            action: onInfo
                        )
                    }
                    PaletteCircleButton(
                        systemImage: "xmark",
                        accessibilityLabel: "Close route",
                        action: onClose
                    )
                }
            }
        }
        .frame(maxWidth: 280, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

func canTrackDisplayedSavedRoute(_ displayedSavedRoute: DisplayedSavedRecording?) -> Bool {
    guard let displayedSavedRoute else {
        return false
    }
    return displayedSavedRoute.points.count >= 2
}

func shouldShowSavedRoutePalette(
    activityState: MapActivityState,
    isActionDockExpanded: Bool,
    displayedSavedRoute: DisplayedSavedRecording?
) -> Bool {
    activityState == .default && !isActionDockExpanded && displayedSavedRoute != nil
}

struct RecordingPickerSheetView: View {
    let rows: [LibraryRecordingRow]
    let cloudOnlyActivities: [CloudOnlyActivityRow]
    let regionName: String?
    let onDismiss: () -> Void
    let onImport: () -> Void
    let onOpen: (SavedRouteRecording) -> Void
    let onTrack: (SavedRouteRecording) -> Void
    let onExport: (SavedRouteRecording) -> Void
    let onInfo: (SavedRouteRecording) -> Void
    let onDelete: (SavedRouteRecording, Bool) async -> Void
    let onCloudActivityOpenRequested: (CloudOnlyActivityRow) async -> Void
    let onRemoteActivityRestoreRequested: (CloudOnlyActivityRow) async -> Void
    @State private var pendingDeleteConfirmation: RecordingDeleteConfirmationState?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if rows.isEmpty && cloudOnlyActivities.isEmpty {
                        Text("No saved activities for this region yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(activityRows) { row in
                        switch row {
                        case let .cloud(row):
                            LibraryCloudOnlyActivityRowView(
                                row: row,
                                onOpenRequested: { await onCloudActivityOpenRequested(row) },
                                onRestoreRequested: { await onRemoteActivityRestoreRequested(row) }
                            )
                        case let .local(row):
                            LibraryRecordingRowView(
                                row: row,
                                onOpenRequested: { onOpen(row.recording) },
                                onTrackRequested: { onTrack(row.recording) },
                                onExportRequested: { onExport(row.recording) },
                                onInfoRequested: { onInfo(row.recording) },
                                onDeleteRequested: { pendingDeleteConfirmation = RecordingDeleteConfirmationState(row: row) }
                            )
                        }
                    }
                }
            }
            .navigationTitle(regionName.map { "Activities for \($0)" } ?? "Activities")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done", action: onDismiss)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Import", action: onImport)
                }
            }
        }
        .sheet(item: $pendingDeleteConfirmation) { state in
            LibraryDeleteConfirmationSheet(
                itemLabel: "activity",
                hasCloudCopy: state.hasCloudCopy,
                onDismiss: { pendingDeleteConfirmation = nil },
                onConfirm: { deleteCloudCopy in
                    await onDelete(state.row.recording, deleteCloudCopy)
                }
            )
            .presentationDetents([.height(state.hasCloudCopy ? 240 : 190)])
        }
    }

    private var activityRows: [LibraryActivityRow] {
        (rows.map(LibraryActivityRow.local) + cloudOnlyActivities.map(LibraryActivityRow.cloud))
            .sorted(by: libraryActivityRowTimestampDescending)
    }
}

struct RecordingSaveDialogView: View {
    @Binding var title: String
    let onDismiss: () -> Void
    let onConfirm: () -> Void
    @FocusState private var isTitleFocused: Bool
    @State private var titleSelection: TextSelection?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Activity title", text: $title, selection: $titleSelection)
                    .focused($isTitleFocused)
                    .textInputAutocapitalization(.words)
            }
            .navigationTitle("Save activity")
            .onAppear {
                isTitleFocused = true
            }
            .onChange(of: isTitleFocused) { _, isFocused in
                guard isFocused else { return }
                titleSelection = TextSelection(range: title.startIndex..<title.endIndex)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: onConfirm)
                }
            }
        }
    }
}

struct RecordingInfoContextualAction {
    let title: String
    let role: ButtonRole?
    let confirmationCopy: DestructiveActionDialogCopy?
    let action: () async -> Void

    init(
        title: String,
        role: ButtonRole? = nil,
        confirmationCopy: DestructiveActionDialogCopy? = nil,
        action: @escaping () async -> Void
    ) {
        self.title = title
        self.role = role
        self.confirmationCopy = confirmationCopy
        self.action = action
    }
}

struct RecordingInfoEditorView: View {
    private enum Field {
        case title
        case notes
    }

    let confirmLabel: String
    let requiresNonBlankTitle: Bool
    @Binding var title: String
    @Binding var notes: String
    let statsState: RecordingInfoStatsState
    let hasChanges: Bool
    let syncChip: LibrarySyncStatusChip?
    let syncAction: RecordingInfoContextualAction?
    let onLoadStats: () -> Void
    let onDismiss: () -> Void
    let onConfirm: () -> Void
    @State private var isPerformingSyncAction = false
    @State private var isPresentingSyncActionConfirmation = false
    @FocusState private var focusedField: Field?

    init(
        confirmLabel: String,
        requiresNonBlankTitle: Bool,
        title: Binding<String>,
        notes: Binding<String>,
        statsState: RecordingInfoStatsState,
        hasChanges: Bool,
        syncChip: LibrarySyncStatusChip? = nil,
        syncAction: RecordingInfoContextualAction? = nil,
        onLoadStats: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self.confirmLabel = confirmLabel
        self.requiresNonBlankTitle = requiresNonBlankTitle
        _title = title
        _notes = notes
        self.statsState = statsState
        self.hasChanges = hasChanges
        self.syncChip = syncChip
        self.syncAction = syncAction
        self.onLoadStats = onLoadStats
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("Title", text: $title)
                        .focused($focusedField, equals: .title)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .focused($focusedField, equals: .notes)
                        .lineLimit(4, reservesSpace: true)
                    if requiresNonBlankTitle,
                       title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Title is required for saved activities.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if let syncChip {
                    Section("Cloud") {
                        LibrarySyncStatusChipView(chip: syncChip)
                        if let syncAction {
                            SavedCanvasSectionActionButton(
                                syncAction.title,
                                role: syncAction.role,
                                isEnabled: !isPerformingSyncAction,
                                isPending: isPerformingSyncAction
                            ) {
                                if syncAction.confirmationCopy != nil {
                                    isPresentingSyncActionConfirmation = true
                                } else {
                                    performSyncAction(syncAction)
                                }
                            }
                        }
                    }
                }

                Section("Stats") {
                    RecordingInfoStatsFooterView(
                        state: statsState,
                        onLoad: onLoadStats
                    )
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .syncDisableConfirmation(
                copy: syncAction?.confirmationCopy,
                isPresented: $isPresentingSyncActionConfirmation,
                onConfirm: {
                    guard let syncAction else { return }
                    performSyncAction(syncAction)
                }
            )
            .navigationTitle("Activity info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
                if hasChanges {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: onDismiss)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmLabel, action: onConfirm)
                        .disabled(requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func performSyncAction(_ syncAction: RecordingInfoContextualAction) {
        guard !isPerformingSyncAction else { return }
        isPerformingSyncAction = true
        Task {
            defer { isPerformingSyncAction = false }
            await syncAction.action()
        }
    }
}

struct RecordingInfoStatsFooterView: View {
    let state: RecordingInfoStatsState
    let onLoad: () -> Void

    var body: some View {
        switch state {
        case .unloaded:
            statsPlaceholder {
                Button("Load", action: onLoad)
            }
        case .loading:
            statsPlaceholder {
                Text("Loading stats...")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Load", action: onLoad)
                    .disabled(true)
            }
        case let .loaded(recordedDurationMilliseconds, stats, elevationProfile):
            VStack(alignment: .leading, spacing: 12) {
                RouteStatsGridView(
                    recordedDurationMilliseconds: recordedDurationMilliseconds,
                    stats: stats
                )
                ElevationProfileView(profile: elevationProfile)
            }
            .padding(.vertical, 4)
        case .failed:
            statsPlaceholder {
                Text("Couldn't load stats.")
                    .font(.footnote)
                    .foregroundStyle(.red)
                Button("Load", action: onLoad)
            }
        }
    }

    private func statsPlaceholder<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 8) {
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }
}

struct RouteStatsGridView: View {
    let recordedDurationMilliseconds: Int64?
    let stats: RecordedRouteStats?

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                statItem(label: "Time", value: formatSavedRouteDurationMilliseconds(recordedDurationMilliseconds))
                statItem(label: "Dist.", value: stats.map { formatMeasurementDistance($0.totalDistanceMeters) } ?? "--")
                statItem(label: "Pace", value: stats.map { formatAveragePaceMillisecondsPerKilometer($0.averagePaceMillisecondsPerKilometer) } ?? "--:--")
            }
            GridRow {
                statItem(label: "Asc.", value: stats.map { formatRecordedRouteElevationMeters($0.totalAscentMeters) } ?? "--")
                statItem(label: "Desc.", value: stats.map { formatRecordedRouteElevationMeters($0.totalDescentMeters) } ?? "--")
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
    }

    private func statItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ElevationProfileView: View {
    @Environment(\.appActiveColor) private var chartColor

    let profile: ElevationProfile?

    var body: some View {
        if let profile, profile.samples.count >= 2 {
            ElevationProfileChartView(
                profile: profile,
                color: chartColor,
                height: 120
            )
        } else {
            Text("No elevation profile")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }
}

private struct PaletteCircleButton: View {
    let systemImage: String
    var tint: Color? = nil
    var isEnabled = true
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle((tint ?? MapChromeStyle.foreground).opacity(isEnabled ? 1 : 0.45))
                .frame(width: 36, height: 36)
                .background((tint ?? MapChromeStyle.secondaryBackground).opacity(tint == nil ? 1 : 0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }
}
