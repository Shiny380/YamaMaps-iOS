import Charts
import SwiftUI
import UIKit

func drawingNameDisplayValue(_ name: String?) -> String {
    guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
        return "Unnamed drawing"
    }
    return trimmed
}

func buildSelectedDrawingPreviewStats(
    drawing: MapDrawing,
    selectedPoiDistanceDisplay: String?
) -> [DrawingStatItem] {
    var stats = buildDrawingBasicStats(drawing)
    if drawing.featureType == .poi {
        stats.insert(
            DrawingStatItem(label: "Distance", value: selectedPoiDistanceDisplay ?? "--"),
            at: min(1, stats.count)
        )
    }
    return stats
}

func shouldShowDrawingPalette(
    activityState: MapActivityState,
    isActionDockExpanded: Bool
) -> Bool {
    activityState == .draw && !isActionDockExpanded
}

func closeDrawingPalette(
    setActivityState: (MapActivityState) -> Void
) {
    setActivityState(.default)
}

enum CanvasInfoEditorTarget: Equatable {
    case draft
    case savedCanvas(SavedCanvas)

    var requiresNonBlankTitle: Bool {
        switch self {
        case .draft:
            false
        case .savedCanvas:
            true
        }
    }

    var defaultConfirmLabel: String {
        switch self {
        case .draft:
            "Close"
        case .savedCanvas:
            "Apply"
        }
    }
}

func canConfirmCanvasInfo(
    target: CanvasInfoEditorTarget?,
    title: String
) -> Bool {
    guard let target else {
        return false
    }
    if target.requiresNonBlankTitle {
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    return true
}

func hasCanvasInfoChanges(
    target: CanvasInfoEditorTarget?,
    currentCanvasName: String?,
    currentCanvasNotes: String,
    title: String,
    notes: String
) -> Bool {
    switch target {
    case nil:
        return false
    case .draft:
        return currentCanvasName?.trimmingCharacters(in: .whitespacesAndNewlines) != title.trimmingCharacters(in: .whitespacesAndNewlines)
            || currentCanvasNotes.trimmingCharacters(in: .whitespacesAndNewlines) != notes.trimmingCharacters(in: .whitespacesAndNewlines)
    case let .savedCanvas(savedCanvas):
        return savedCanvas.name.trimmingCharacters(in: .whitespacesAndNewlines) != title.trimmingCharacters(in: .whitespacesAndNewlines)
            || savedCanvas.notes.trimmingCharacters(in: .whitespacesAndNewlines) != notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

func canvasInfoConfirmLabel(
    target: CanvasInfoEditorTarget?,
    currentCanvasName: String?,
    currentCanvasNotes: String,
    title: String,
    notes: String
) -> String {
    switch target {
    case nil:
        return "Close"
    case .draft:
        return target?.defaultConfirmLabel ?? "Close"
    case .savedCanvas:
        return hasCanvasInfoChanges(
            target: target,
            currentCanvasName: currentCanvasName,
            currentCanvasNotes: currentCanvasNotes,
            title: title,
            notes: notes
        ) ? (target?.defaultConfirmLabel ?? "Apply") : "Close"
    }
}

enum DrawingPaletteLayout {
    static let cornerRadius: CGFloat = 20
    static let horizontalPadding: CGFloat = 6
    static let verticalPadding: CGFloat = 8
    static let sectionSpacing: CGFloat = 6
    static let compactRowSpacing: CGFloat = 4
    static let regularRowSpacing: CGFloat = 6
    static let buttonDiameter: CGFloat = 32
    static let colorSwatchDiameter: CGFloat = 18
}

struct DrawingPaletteView: View {
    let canvasState: DrawingCanvasState
    let selectedPoiDistanceDisplay: String?
    let isTrackingSelectedLine: Bool
    let onToolSelected: (DrawingToolMode) -> Void
    let onColorSelected: (DrawingColor) -> Void
    let onOpenCanvasPicker: () -> Void
    let onOpenCanvasInfo: () -> Void
    let onSave: () -> Void
    let onExport: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onClear: () -> Void
    let onCancelActiveShape: () -> Void
    let onCompleteActiveShape: () -> Void
    let onDeselectSelectedDrawing: () -> Void
    let onShowSelectedDrawingStats: () -> Void
    let onTrackSelectedLine: () -> Void
    let onClose: () -> Void

    private var selectedDrawing: MapDrawing? {
        guard let selectedDrawingID = canvasState.selectedDrawingID else {
            return nil
        }
        return canvasState.drawings.first { $0.id == selectedDrawingID }
    }

    private var canTrackSelectedLine: Bool {
        selectedDrawing?.isTrackableLineDrawing == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DrawingPaletteLayout.sectionSpacing) {
            if canvasState.canCancelActiveShape || canvasState.canCompleteActiveShape {
                HStack(spacing: DrawingPaletteLayout.regularRowSpacing) {
                    Spacer(minLength: 0)
                    DrawingPaletteCircleButton(
                        systemImage: "xmark",
                        tint: .red,
                        isEnabled: canvasState.canCancelActiveShape,
                        accessibilityLabel: "Cancel active shape",
                        action: onCancelActiveShape
                    )
                    DrawingPaletteCircleButton(
                        systemImage: "checkmark",
                        tint: .green,
                        isEnabled: canvasState.canCompleteActiveShape,
                        accessibilityLabel: "Complete active shape",
                        action: onCompleteActiveShape
                    )
                }
                .frame(maxWidth: .infinity)
            }

            if selectedDrawing != nil || (canvasState.selectedTool != .hand && canvasState.selectedTool != .eraser) {
                HStack(spacing: DrawingPaletteLayout.regularRowSpacing) {
                    ForEach(DrawingColor.options, id: \.hex) { color in
                        DrawingColorSwatch(
                            color: color,
                            selected: color == canvasState.selectedColor,
                            onTap: { onColorSelected(color) }
                        )
                    }
                }
            }

            if let selectedDrawing {
                SelectedDrawingInfoView(
                    drawing: selectedDrawing,
                    selectedPoiDistanceDisplay: selectedPoiDistanceDisplay,
                    canTrackSelectedLine: canTrackSelectedLine,
                    isTrackingSelectedLine: isTrackingSelectedLine,
                    onDeselect: onDeselectSelectedDrawing,
                    onShowStats: onShowSelectedDrawingStats,
                    onTrackSelectedLine: onTrackSelectedLine
                )
            } else {
                HStack(spacing: DrawingPaletteLayout.compactRowSpacing) {
                    ForEach(DrawingToolMode.allCasesForPalette, id: \.rawValue) { tool in
                        DrawingToolButton(
                            tool: tool,
                            isSelected: canvasState.selectedTool == tool,
                            action: { onToolSelected(tool) }
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: DrawingPaletteLayout.compactRowSpacing) {
                DrawingPaletteCircleButton(
                    systemImage: "arrow.uturn.backward",
                    isEnabled: canvasState.canUndo,
                    accessibilityLabel: "Undo",
                    action: onUndo
                )
                DrawingPaletteCircleButton(
                    systemImage: "arrow.uturn.forward",
                    isEnabled: canvasState.canRedo,
                    accessibilityLabel: "Redo",
                    action: onRedo
                )
                DrawingPaletteCircleButton(
                    systemImage: "trash.fill",
                    tint: .red,
                    isEnabled: canvasState.hasCanvasContent,
                    accessibilityLabel: "Clear drawings",
                    action: onClear
                )
                DrawingPaletteCircleButton(
                    systemImage: "square.and.arrow.down.fill",
                    tint: .green,
                    isEnabled: canvasState.hasCanvasContent,
                    accessibilityLabel: "Save canvas",
                    action: onSave
                )
                DrawingPaletteCircleButton(
                    systemImage: "square.and.arrow.up",
                    isEnabled: canExportCommittedDrawings(
                        hasCommittedDrawings: canvasState.hasDrawings,
                        hasActiveStroke: canvasState.hasActiveStroke
                    ),
                    accessibilityLabel: "Export drawings",
                    action: onExport
                )
                DrawingPaletteCircleButton(
                    systemImage: "folder",
                    accessibilityLabel: "Open saved canvases",
                    action: onOpenCanvasPicker
                )
                DrawingPaletteCircleButton(
                    systemImage: "info.circle",
                    accessibilityLabel: "Canvas info",
                    action: onOpenCanvasInfo
                )
                Spacer(minLength: 0)
                DrawingPaletteCircleButton(
                    systemImage: "xmark",
                    accessibilityLabel: "Close drawing tools",
                    action: onClose
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DrawingPaletteLayout.horizontalPadding)
        .padding(.vertical, DrawingPaletteLayout.verticalPadding)
        .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: DrawingPaletteLayout.cornerRadius, style: .continuous))
    }
}

struct CanvasPickerSheetView: View {
    let canvases: [SavedCanvas]
    let currentCanvasID: String?
    let regionName: String?
    let hasWipCanvas: Bool
    let onDismiss: () -> Void
    let onNewCanvas: () -> Void
    let onOpenWipCanvas: () -> Void
    let onImport: () -> Void
    let onCanvasSelected: (SavedCanvas) -> Void
    let onCanvasExportRequested: (SavedCanvas) -> Void
    let onCanvasInfoRequested: (SavedCanvas) -> Void
    let onCanvasDeleteRequested: (SavedCanvas) -> Void

    var body: some View {
        NavigationStack {
            List {
                if hasWipCanvas {
                    Section("Current draft") {
                        Button("Open work in progress", action: onOpenWipCanvas)
                    }
                }

                Section {
                    if canvases.isEmpty {
                        Text("No saved plans for this region yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(canvases, id: \.id) { canvas in
                            CanvasPickerRowView(
                                canvas: canvas,
                                isCurrent: canvas.id == currentCanvasID,
                                onOpen: { onCanvasSelected(canvas) },
                                onExport: { onCanvasExportRequested(canvas) },
                                onInfo: { onCanvasInfoRequested(canvas) },
                                onDelete: { onCanvasDeleteRequested(canvas) }
                            )
                        }
                    }
                }
            }
            .navigationTitle(regionName.map { "Plans for \($0)" } ?? "Plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onDismiss)
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button("Import", action: onImport)
                    Button("New", action: onNewCanvas)
                }
            }
        }
    }
}

struct CanvasSaveDialogView: View {
    @Binding var canvasName: String
    let onDismiss: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Canvas name", text: $canvasName)
            }
            .navigationTitle("Save plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: onConfirm)
                        .disabled(canvasName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct CanvasInfoEditorView: View {
    let confirmLabel: String
    let requiresNonBlankTitle: Bool
    @Binding var title: String
    @Binding var notes: String
    let onDismiss: () -> Void
    let onConfirm: () -> Void

    private var isTitleMissing: Bool {
        requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("Name", text: $title)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(4, reservesSpace: true)
                    if isTitleMissing {
                        Text("Name is required.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Canvas info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmLabel, action: onConfirm)
                        .disabled(isTitleMissing)
                }
            }
        }
    }
}

struct DrawingStatsSheetView: View {
    @Binding var sheetState: DrawingStatsSheetState?
    let onDismiss: () -> Void
    let onConfirm: (_ title: String, _ notes: String) -> Void

    @State private var title = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                if let drawing = sheetState?.drawing {
                    Section("Details") {
                        TextField("Name", text: $title)
                        TextField("Notes", text: $notes, axis: .vertical)
                            .lineLimit(4, reservesSpace: true)
                    }

                    Section("Drawing") {
                        ForEach(buildDrawingBasicStats(drawing), id: \.label) { stat in
                            HStack {
                                Text(stat.label)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 12)
                                Text(stat.value)
                                    .multilineTextAlignment(.trailing)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if drawing.featureType == .line {
                        Section("Elevation") {
                            drawingLineElevationContent
                        }
                    }
                }
            }
            .navigationTitle("Drawing info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onConfirm(title, notes)
                    }
                }
            }
            .onAppear {
                title = sheetState?.title ?? ""
                notes = sheetState?.notes ?? ""
            }
            .onChange(of: sheetState?.drawing.id) { _, _ in
                title = sheetState?.title ?? ""
                notes = sheetState?.notes ?? ""
            }
        }
    }

    @ViewBuilder
    private var drawingLineElevationContent: some View {
        switch sheetState?.lineElevationState {
        case .loaded(let profile, let stats, let partialFailureCount):
            VStack(alignment: .leading, spacing: 12) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        drawingLineElevationStatItem(label: "Ascent", value: formatMeasurementDistance(stats.totalAscentMeters))
                        drawingLineElevationStatItem(label: "Descent", value: formatMeasurementDistance(stats.totalDescentMeters))
                    }
                }

                DrawingElevationProfileChart(profile: profile)

                if partialFailureCount > 0 {
                    Text("Some elevation samples unavailable.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        case .failed(let reason):
            if reason == .noData {
                DrawingElevationProfileEmptyState()
            } else {
                Text(drawingLineElevationMessage(for: reason))
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        case .idle, .loading, .none:
            HStack(spacing: 12) {
                ProgressView()
                Text("Loading elevation profile...")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func drawingLineElevationStatItem(label: String, value: String) -> some View {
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

private struct DrawingElevationProfileChart: View {
    let profile: ElevationProfile

    var body: some View {
        Chart(profile.samples, id: \.distanceMeters) { sample in
            AreaMark(
                x: .value("Distance", sample.distanceMeters),
                yStart: .value("Baseline", chartYDomain.lowerBound),
                yEnd: .value("Elevation", sample.elevationMeters)
            )
            .foregroundStyle(
                .linearGradient(
                    colors: [Color.accentColor.opacity(0.3), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            LineMark(
                x: .value("Distance", sample.distanceMeters),
                y: .value("Elevation", sample.elevationMeters)
            )
            .interpolationMethod(.linear)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .foregroundStyle(Color.accentColor)
        }
        .chartYScale(domain: chartYDomain)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: [chartYDomain.lowerBound, chartYDomain.upperBound]) { value in
                AxisGridLine().foregroundStyle(.clear)
                AxisTick().foregroundStyle(.clear)
                AxisValueLabel {
                    if let elevationMeters = value.as(Double.self) {
                        Text(formatDrawingElevationAxisValue(elevationMeters))
                    }
                }
            }
        }
        .frame(height: 144)
        .accessibilityLabel("Elevation profile")
    }

    private var chartYDomain: ClosedRange<Double> {
        drawingElevationChartDomain(for: profile.samples)
    }
}

private struct DrawingElevationProfileEmptyState: View {
    var body: some View {
        Text("No elevation data available")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .center)
    }
}

private struct SelectedDrawingInfoView: View {
    let drawing: MapDrawing
    let selectedPoiDistanceDisplay: String?
    let canTrackSelectedLine: Bool
    let isTrackingSelectedLine: Bool
    let onDeselect: () -> Void
    let onShowStats: () -> Void
    let onTrackSelectedLine: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(drawingNameDisplayValue(drawing.name))
                    .font(.headline)
                ForEach(buildSelectedDrawingPreviewStats(drawing: drawing, selectedPoiDistanceDisplay: selectedPoiDistanceDisplay), id: \.label) { stat in
                    DrawingStatRow(stat: stat)
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 6) {
                DrawingActionLink(label: "Info", action: onShowStats)
                if canTrackSelectedLine || isTrackingSelectedLine {
                    DrawingActionLink(
                        label: isTrackingSelectedLine ? "Tracking" : "Track",
                        isEnabled: !isTrackingSelectedLine,
                        action: onTrackSelectedLine
                    )
                }
                DrawingActionLink(label: "Deselect", action: onDeselect)
            }
        }
    }
}

private struct DrawingStatRow: View {
    let stat: DrawingStatItem

    var body: some View {
        Button {
            guard let copyText = stat.copyText else {
                return
            }
            UIPasteboard.general.string = copyText
        } label: {
            HStack(spacing: 6) {
                Text("\(stat.label):")
                    .foregroundStyle(.secondary)
                Text(stat.value)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
            }
            .font(.footnote)
        }
        .buttonStyle(.plain)
        .disabled(stat.copyText == nil)
    }
}

private struct DrawingActionLink: View {
    let label: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
            .disabled(!isEnabled)
            .font(.subheadline.weight(.semibold))
    }
}

private struct DrawingToolButton: View {
    let tool: DrawingToolMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.systemImageName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isSelected ? .black : .white)
                .frame(width: DrawingPaletteLayout.buttonDiameter, height: DrawingPaletteLayout.buttonDiameter)
                .background(isSelected ? Color.white : MapChromeStyle.background, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tool.accessibilityLabel)
    }
}

private struct DrawingPaletteCircleButton: View {
    let systemImage: String
    var tint: Color? = nil
    var isEnabled = true
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle((tint ?? .white).opacity(isEnabled ? 1 : 0.45))
                .frame(width: DrawingPaletteLayout.buttonDiameter, height: DrawingPaletteLayout.buttonDiameter)
                .background((tint ?? MapChromeStyle.background).opacity(tint == nil ? 1 : 0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct DrawingColorSwatch: View {
    let color: DrawingColor
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Circle()
                .fill(Color(hex: color.hex) ?? .red)
                .overlay {
                    Circle()
                        .stroke(selected ? Color.white : Color.clear, lineWidth: 2)
                }
                .frame(width: DrawingPaletteLayout.colorSwatchDiameter, height: DrawingPaletteLayout.colorSwatchDiameter)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.displayName)
    }
}

private struct CanvasPickerRowView: View {
    let canvas: SavedCanvas
    let isCurrent: Bool
    let onOpen: () -> Void
    let onExport: () -> Void
    let onInfo: () -> Void
    let onDelete: () -> Void

    private var updatedAtText: String {
        let updatedAt = Date(timeIntervalSince1970: TimeInterval(canvas.updatedAtEpochMilliseconds) / 1_000)
        return updatedAt.formatted(.dateTime.year().month().day().hour().minute())
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "folder")
                    .font(.title3)
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(canvas.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Updated \(updatedAtText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Export", systemImage: "square.and.arrow.up", action: onExport)
                    Button("Info", systemImage: "info.circle", action: onInfo)
                    Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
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

private extension DrawingToolMode {
    static let allCasesForPalette: [DrawingToolMode] = [.hand, .poi, .line, .polygon, .rectangle, .ellipse, .eraser]

    var systemImageName: String {
        switch self {
        case .hand:
            "hand.draw"
        case .poi:
            "mappin"
        case .line:
            "scribble"
        case .polygon:
            "triangle"
        case .rectangle:
            "rectangle"
        case .ellipse:
            "circle"
        case .eraser:
            "eraser"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .hand:
            "Hand tool"
        case .poi:
            "POI tool"
        case .line:
            "Line tool"
        case .polygon:
            "Polygon tool"
        case .rectangle:
            "Rectangle tool"
        case .ellipse:
            "Ellipse tool"
        case .eraser:
            "Eraser tool"
        }
    }
}

func drawingElevationChartDomain(for samples: [ElevationProfileSample]) -> ClosedRange<Double> {
    let elevations = samples.map(\.elevationMeters)
    guard let minimum = elevations.min(), let maximum = elevations.max() else {
        return 0...1
    }
    if minimum == maximum {
        return (minimum - 1)...(maximum + 1)
    }
    return minimum...maximum
}

func formatDrawingElevationAxisValue(_ elevationMeters: Double) -> String {
    let roundedToTenth = (elevationMeters * 10).rounded() / 10
    let roundedToWholeMeter = roundedToTenth.rounded()
    if roundedToTenth == roundedToWholeMeter {
        return String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), roundedToWholeMeter)
    }
    return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), roundedToTenth)
}

private func drawingLineElevationMessage(for reason: DrawingLineElevationFailureReason) -> String {
    switch reason {
    case .missingMap:
        "Map not ready. Reopen stats after map finishes loading."
    case .missingRasterDemSource:
        "Elevation data unavailable for current map style."
    case .majorityQueryFailure:
        "Elevation profile failed. Too many DEM samples unavailable."
    case .noData:
        "No elevation profile"
    }
}

private extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else {
            return nil
        }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0,
            opacity: 1
        )
    }
}
