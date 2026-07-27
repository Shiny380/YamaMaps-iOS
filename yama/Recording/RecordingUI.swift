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
                .font(.headline)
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
    let onInfo: () -> Void
    let onTrackRoute: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(displayedSavedRoute.recording.name)
                    .font(.headline)
                RouteStatsGridView(
                    recordedDurationMilliseconds: displayedSavedRoute.recordedDurationMilliseconds,
                    stats: displayedSavedRoute.stats
                )
            }

            VStack(alignment: .trailing, spacing: 8) {
                Button(displayedSavedRoute.payload.startTrackingOnDisplay ? "Tracking" : "Track") {
                    onTrackRoute()
                }
                .buttonStyle(.bordered)
                .disabled(!canTrackDisplayedSavedRoute(displayedSavedRoute))

                HStack(spacing: 8) {
                    PaletteCircleButton(
                        systemImage: "info.circle",
                        accessibilityLabel: "Route info",
                        action: onInfo
                    )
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
    return displayedSavedRoute.points.count >= 2 && displayedSavedRoute.payload.startTrackingOnDisplay == false
}

func shouldShowSavedRoutePalette(
    activityState: MapActivityState,
    isActionDockExpanded: Bool,
    displayedSavedRoute: DisplayedSavedRecording?
) -> Bool {
    activityState == .default && !isActionDockExpanded && displayedSavedRoute != nil
}

struct RecordingPickerSheetView: View {
    let recordings: [SavedRouteRecording]
    let regionName: String?
    let onDismiss: () -> Void
    let onImport: () -> Void
    let onOpen: (SavedRouteRecording) -> Void
    let onTrack: (SavedRouteRecording) -> Void
    let onExport: (SavedRouteRecording) -> Void
    let onInfo: (SavedRouteRecording) -> Void
    let onDelete: (SavedRouteRecording) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if recordings.isEmpty {
                        Text("No saved activities for this region yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(recordings, id: \.id) { recording in
                            RecordingPickerRowView(
                                recording: recording,
                                onOpen: { onOpen(recording) },
                                onTrack: { onTrack(recording) },
                                onExport: { onExport(recording) },
                                onInfo: { onInfo(recording) },
                                onDelete: { onDelete(recording) }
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
    }
}

private struct RecordingPickerRowView: View {
    let recording: SavedRouteRecording
    let onOpen: () -> Void
    let onTrack: () -> Void
    let onExport: () -> Void
    let onInfo: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "record.circle")
                    .font(.title3)
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recording.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Updated \(Date(timeIntervalSince1970: TimeInterval(recording.updatedAtEpochMilliseconds) / 1_000), format: .dateTime.year().month().day().hour().minute())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Track", systemImage: "location.fill") { onTrack() }
                    Button("Export", systemImage: "square.and.arrow.up") { onExport() }
                    Button("Info", systemImage: "info.circle") { onInfo() }
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RecordingSaveDialogView: View {
    @Binding var fileName: String
    let onDismiss: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("File name", text: $fileName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .navigationTitle("Save activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: onConfirm)
                        .disabled(fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct RecordingInfoEditorView: View {
    let confirmLabel: String
    let requiresNonBlankTitle: Bool
    @Binding var title: String
    @Binding var notes: String
    let statsState: RecordingInfoStatsState
    let onLoadStats: () -> Void
    let onDismiss: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("Title", text: $title)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(4, reservesSpace: true)
                    if requiresNonBlankTitle,
                       title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Title is required for saved activities.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("Stats") {
                    RecordingInfoStatsFooterView(
                        state: statsState,
                        onLoad: onLoadStats
                    )
                }
            }
            .navigationTitle("Activity info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmLabel, action: onConfirm)
                        .disabled(requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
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
                statItem(label: "Distance", value: stats.map { formatMeasurementDistance($0.totalDistanceMeters) } ?? "--")
                statItem(label: "Pace", value: stats.map { formatAveragePaceMillisecondsPerKilometer($0.averagePaceMillisecondsPerKilometer) } ?? "--:--")
            }
            GridRow {
                statItem(label: "Ascent", value: stats.map { formatRecordedRouteElevationMeters($0.totalAscentMeters) } ?? "--")
                statItem(label: "Descent", value: stats.map { formatRecordedRouteElevationMeters($0.totalDescentMeters) } ?? "--")
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
    }

    private func statItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ElevationProfileView: View {
    let profile: ElevationProfile?

    var body: some View {
        if let profile, profile.samples.count >= 2 {
            GeometryReader { geometry in
                let points = profilePathPoints(size: geometry.size, profile: profile)
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() {
                        path.addLine(to: point)
                    }
                }
                .stroke(.orange, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 120)
        } else {
            Text("No elevation profile")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func profilePathPoints(size: CGSize, profile: ElevationProfile) -> [CGPoint] {
        guard let minElevation = profile.samples.map(\.elevationMeters).min(),
              let maxElevation = profile.samples.map(\.elevationMeters).max(),
              let lastDistance = profile.samples.last?.distanceMeters,
              lastDistance > 0 else {
            return []
        }

        let elevationRange = max(maxElevation - minElevation, 1)
        return profile.samples.map { sample in
            let x = size.width * CGFloat(sample.distanceMeters / lastDistance)
            let normalizedElevation = (sample.elevationMeters - minElevation) / elevationRange
            let y = size.height * CGFloat(1 - normalizedElevation)
            return CGPoint(x: x, y: y)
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
                .frame(width: 42, height: 42)
                .background((tint ?? MapChromeStyle.background).opacity(tint == nil ? 1 : 0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }
}
