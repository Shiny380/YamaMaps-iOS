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

func shouldShowBrowseSelectedDrawingPalette(
    activityState: MapActivityState,
    isActionDockExpanded: Bool,
    isDrawingCanvasVisible: Bool,
    selectedDrawing: MapDrawing?
) -> Bool {
    activityState == .default
        && !isActionDockExpanded
        && isDrawingCanvasVisible
        && selectedDrawing != nil
}

func shouldShowNormalModeCanvasInfoPalette(
    activityState: MapActivityState,
    isActionDockExpanded: Bool,
    isDrawingCanvasVisible: Bool,
    hasCanvasContent: Bool,
    selectedDrawing: MapDrawing?
) -> Bool {
    activityState == .default
        && !isActionDockExpanded
        && isDrawingCanvasVisible
        && hasCanvasContent
        && selectedDrawing == nil
}

func buildBrowseSelectedDrawingPreviewStats(
    drawing: MapDrawing,
    selectedPoiDistanceDisplay: String?
) -> [DrawingStatItem] {
    var stats: [DrawingStatItem] = []
    if drawing.featureType == .poi {
        stats.append(DrawingStatItem(label: "Distance", value: selectedPoiDistanceDisplay ?? "--"))
    }
    if let measurement = drawing.measurementStat() {
        stats.append(measurement)
    }
    return stats
}

func selectedDrawingNotesPreview(_ notes: String) -> String? {
    let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

func browseSelectedDrawingActionSpacing() -> CGFloat {
    12
}

func browseSelectedDrawingActionVerticalPadding() -> CGFloat {
    2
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

struct CanvasInfoDraftValues: Equatable {
    let title: String
    let notes: String
}

func rebaseSavedCanvasInfoDraft(
    previousCanvas: SavedCanvas,
    updatedCanvas: SavedCanvas,
    title: String,
    notes: String
) -> CanvasInfoDraftValues {
    let hasDraftChanges = hasCanvasInfoChanges(
        target: .savedCanvas(previousCanvas),
        currentCanvasName: nil,
        currentCanvasNotes: "",
        title: title,
        notes: notes
    )
    return hasDraftChanges
        ? CanvasInfoDraftValues(title: title, notes: notes)
        : CanvasInfoDraftValues(title: updatedCanvas.name, notes: updatedCanvas.notes)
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

func canvasPickerOpenWIPLabel() -> String {
    "Open current WIP"
}

func canvasPickerEmptyMessage() -> String {
    "No saved canvases for this region yet."
}

func canvasSaveDialogTitle() -> String {
    "Save canvas"
}

func canvasSaveDialogSupportingText() -> String {
    "A name is required."
}

func defaultCanvasCopyName(_ originalName: String) -> String {
    let baseName = originalName.trimmingCharacters(in: .whitespacesAndNewlines)
    return "\(baseName.isEmpty ? "Untitled" : baseName) - Copy"
}

func canvasInfoTitleFieldLabel() -> String {
    "Title"
}

func canvasInfoRequiredTitleMessage() -> String {
    "Title is required for saved canvases."
}

struct CanvasInfoStatItem: Equatable, Sendable {
    let label: String
    let value: String
}

func buildCanvasInfoStats(drawings: [MapDrawing]) -> [CanvasInfoStatItem] {
    var countsByType: [DrawingFeatureType: Int] = [:]
    drawings.forEach { countsByType[$0.featureType, default: 0] += 1 }

    let orderedTypes: [DrawingFeatureType] = [.poi, .line, .polygon, .rectangle, .ellipse]
    var items: [CanvasInfoStatItem] = orderedTypes.compactMap { featureType -> CanvasInfoStatItem? in
        guard let count = countsByType[featureType], count > 0 else {
            return nil
        }
        return CanvasInfoStatItem(label: featureType.statsLabel, value: String(count))
    }
    items.append(CanvasInfoStatItem(label: "Total drawings", value: String(drawings.count)))
    return items
}

struct DrawingPaletteActionSpec {
    let kind: DrawingPaletteActionKind
    let isEnabled: Bool
    let action: () -> Void
}

enum DrawingPaletteActionKind: Equatable {
    case undo
    case redo
    case deleteSelectedDrawing
    case save
    case export
    case openCanvasPicker
    case openCanvasInfo
    case close

    var systemImage: String {
        switch self {
        case .undo:
            "arrow.uturn.backward"
        case .redo:
            "arrow.uturn.forward"
        case .deleteSelectedDrawing:
            "trash.fill"
        case .save:
            "square.and.arrow.down.fill"
        case .export:
            "square.and.arrow.up"
        case .openCanvasPicker:
            "folder"
        case .openCanvasInfo:
            "info.circle"
        case .close:
            "xmark"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .undo:
            "Undo"
        case .redo:
            "Redo"
        case .deleteSelectedDrawing:
            "Delete selected drawing"
        case .save:
            "Save canvas"
        case .export:
            "Export GeoJSON"
        case .openCanvasPicker:
            "Open saved canvases"
        case .openCanvasInfo:
            "Canvas info"
        case .close:
            "Close drawing tools"
        }
    }

    var tint: Color? {
        switch self {
        case .deleteSelectedDrawing:
            .red
        case .save:
            .green
        default:
            nil
        }
    }
}

struct DrawingPaletteActionLayout {
    let primaryActions: [DrawingPaletteActionSpec]
    let secondaryActions: [DrawingPaletteActionSpec]
    let closeAction: DrawingPaletteActionSpec
    let showOverflowToggle: Bool
}

func buildDrawingPaletteToolRows(isWideLayout: Bool) -> [[DrawingToolMode]] {
    if isWideLayout {
        return [DrawingToolMode.allCasesForPalette]
    }
    return [
        [.hand, .poi, .line, .polygon],
        [.rectangle, .ellipse, .eraser]
    ]
}

func buildDrawingPaletteActionLayout(
    width: CGFloat,
    actionSpecs: [DrawingPaletteActionSpec]
) -> DrawingPaletteActionLayout {
    let closeAction = actionSpecs.first { $0.kind == .close } ?? DrawingPaletteActionSpec(kind: .close, isEnabled: true, action: {})
    let orderedActions = actionSpecs.filter { $0.kind != .close }
    let allFitWithoutOverflow = drawingPaletteActionRowWidth(orderedActions.count) + DrawingPaletteLayout.closeOnlyWidth <= width

    if allFitWithoutOverflow {
        return DrawingPaletteActionLayout(
            primaryActions: orderedActions,
            secondaryActions: [],
            closeAction: closeAction,
            showOverflowToggle: false
        )
    }

    let availableLeadingWidth = max(width - DrawingPaletteLayout.overflowToggleAndCloseWidth, 0)
    var leadingCount = 0
    for index in 1...orderedActions.count {
        if drawingPaletteActionRowWidth(index) <= availableLeadingWidth {
            leadingCount = index
        } else {
            break
        }
    }
    let primaryActions = Array(orderedActions.prefix(leadingCount))
    let secondaryActions = Array(orderedActions.dropFirst(primaryActions.count))

    return DrawingPaletteActionLayout(
        primaryActions: primaryActions,
        secondaryActions: secondaryActions,
        closeAction: closeAction,
        showOverflowToggle: !secondaryActions.isEmpty
    )
}

private func drawingPaletteActionRowWidth(_ actionCount: Int) -> CGFloat {
    guard actionCount > 0 else {
        return 0
    }
    return (DrawingPaletteLayout.buttonDiameter * CGFloat(actionCount))
        + (DrawingPaletteLayout.compactRowSpacing * CGFloat(actionCount - 1))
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
    static let wideToolsMinWidth: CGFloat = 292
    static let closeOnlyWidth: CGFloat = buttonDiameter
    static let overflowToggleAndCloseWidth: CGFloat = 68
}

struct DrawingPaletteView: View {
    let canvasState: DrawingCanvasState
    let selectedPoiDistanceDisplay: String?
    let isTrackingSelectedLine: Bool
    var canSave = true
    var canCopyOrExport = true
    let onToolSelected: (DrawingToolMode) -> Void
    let onColorSelected: (DrawingColor) -> Void
    let onOpenCanvasPicker: () -> Void
    let onOpenCanvasInfo: () -> Void
    let onSave: () -> Void
    let onExport: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onDeleteSelectedDrawing: () -> Void
    let onCancelActiveShape: () -> Void
    let onCompleteActiveShape: () -> Void
    let onDeselectSelectedDrawing: () -> Void
    let onEditSelectedDrawingTitle: () -> Void
    let onShowSelectedDrawingStats: () -> Void
    let onTrackSelectedLine: () -> Void
    let onClose: () -> Void

    @State private var availableWidth: CGFloat = 0
    @State private var compactActionsExpanded = false

    private var selectedDrawing: MapDrawing? {
        guard let selectedDrawingID = canvasState.selectedDrawingID else {
            return nil
        }
        return canvasState.drawings.first { $0.id == selectedDrawingID }
    }

    private var canTrackSelectedLine: Bool {
        selectedDrawing?.isTrackableLineDrawing == true
    }

    private var toolRows: [[DrawingToolMode]] {
        buildDrawingPaletteToolRows(isWideLayout: availableWidth >= DrawingPaletteLayout.wideToolsMinWidth)
    }

    private var actionLayout: DrawingPaletteActionLayout {
        buildDrawingPaletteActionLayout(width: availableWidth, actionSpecs: actionSpecs)
    }

    private var actionSpecs: [DrawingPaletteActionSpec] {
        [
            DrawingPaletteActionSpec(kind: .undo, isEnabled: canvasState.canUndo, action: onUndo),
            DrawingPaletteActionSpec(kind: .redo, isEnabled: canvasState.canRedo, action: onRedo),
            DrawingPaletteActionSpec(
                kind: .deleteSelectedDrawing,
                isEnabled: selectedDrawing != nil,
                action: onDeleteSelectedDrawing
            ),
            DrawingPaletteActionSpec(
                kind: .save,
                isEnabled: canvasState.hasCanvasContent && canSave,
                action: onSave
            ),
            DrawingPaletteActionSpec(
                kind: .export,
                isEnabled: canCopyOrExport && canExportCommittedDrawings(
                    hasCommittedDrawings: canvasState.hasDrawings,
                    hasActiveStroke: canvasState.hasActiveStroke
                ),
                action: onExport
            ),
            DrawingPaletteActionSpec(kind: .openCanvasPicker, isEnabled: true, action: onOpenCanvasPicker),
            DrawingPaletteActionSpec(kind: .openCanvasInfo, isEnabled: true, action: onOpenCanvasInfo),
            DrawingPaletteActionSpec(kind: .close, isEnabled: true, action: onClose)
        ]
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
                    onEditTitle: onEditSelectedDrawingTitle,
                    onShowStats: onShowSelectedDrawingStats,
                    onTrackSelectedLine: onTrackSelectedLine
                )
            } else {
                VStack(alignment: .leading, spacing: DrawingPaletteLayout.compactRowSpacing) {
                    ForEach(Array(toolRows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: DrawingPaletteLayout.compactRowSpacing) {
                            ForEach(row, id: \.rawValue) { tool in
                                DrawingToolButton(
                                    tool: tool,
                                    isSelected: canvasState.selectedTool == tool,
                                    action: { onToolSelected(tool) }
                                )
                                .tutorialTarget(tool == .line ? .drawingLineTool : nil)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .tutorialTarget(.drawingToolRow)
            }

            DrawingPalettePrimaryActionsRow(
                primaryActions: actionLayout.primaryActions,
                closeAction: actionLayout.closeAction,
                showOverflowToggle: actionLayout.showOverflowToggle,
                compactActionsExpanded: compactActionsExpanded,
                onCompactActionsExpandedChange: { compactActionsExpanded = $0 }
            )
            if actionLayout.secondaryActions.isEmpty == false && compactActionsExpanded {
                DrawingPaletteSecondaryActionsRow(actionSpecs: actionLayout.secondaryActions)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DrawingPaletteLayout.horizontalPadding)
        .padding(.vertical, DrawingPaletteLayout.verticalPadding)
        .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: DrawingPaletteLayout.cornerRadius, style: .continuous))
        .tutorialTarget(.drawingPalette)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        availableWidth = proxy.size.width
                    }
                    .onChange(of: proxy.size.width) { _, newValue in
                        availableWidth = newValue
                    }
                    .onChange(of: actionLayout.showOverflowToggle) { _, newValue in
                        if !newValue {
                            compactActionsExpanded = false
                        }
                    }
            }
        }
    }
}

private struct DrawingPalettePrimaryActionsRow: View {
    let primaryActions: [DrawingPaletteActionSpec]
    let closeAction: DrawingPaletteActionSpec
    let showOverflowToggle: Bool
    let compactActionsExpanded: Bool
    let onCompactActionsExpandedChange: (Bool) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(spacing: DrawingPaletteLayout.compactRowSpacing) {
                ForEach(Array(primaryActions.enumerated()), id: \.offset) { _, spec in
                    DrawingPaletteActionButton(spec: spec)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: DrawingPaletteLayout.compactRowSpacing) {
                if showOverflowToggle {
                    DrawingPaletteOverflowToggleButton(
                        expanded: compactActionsExpanded,
                        onClick: { onCompactActionsExpandedChange(!compactActionsExpanded) }
                    )
                }
                DrawingPaletteActionButton(spec: closeAction)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DrawingPaletteSecondaryActionsRow: View {
    let actionSpecs: [DrawingPaletteActionSpec]

    var body: some View {
        HStack(spacing: DrawingPaletteLayout.compactRowSpacing) {
            ForEach(Array(actionSpecs.enumerated()), id: \.offset) { _, spec in
                DrawingPaletteActionButton(spec: spec)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DrawingPaletteActionButton: View {
    let spec: DrawingPaletteActionSpec

    private var tutorialTarget: TutorialTargetID? {
        switch spec.kind {
        case .openCanvasPicker:
            .drawingPickerButton
        case .openCanvasInfo:
            .drawingInfoButton
        default:
            nil
        }
    }

    var body: some View {
        DrawingPaletteCircleButton(
            systemImage: spec.kind.systemImage,
            tint: spec.kind.tint,
            isEnabled: spec.isEnabled,
            accessibilityLabel: spec.kind.accessibilityLabel,
            action: spec.action
        )
        .tutorialTarget(tutorialTarget)
    }
}

private struct DrawingPaletteOverflowToggleButton: View {
    let expanded: Bool
    let onClick: () -> Void

    var body: some View {
        DrawingPaletteCircleButton(
            systemImage: expanded ? "chevron.up" : "ellipsis",
            accessibilityLabel: expanded ? "Hide extra drawing actions" : "Show extra drawing actions",
            action: onClick
        )
    }
}

struct CanvasPickerSheetView: View {
    let rows: [LibraryPlanRow]
    let currentUserID: String
    let currentCanvasID: String?
    let regionName: String?
    let hasWipCanvas: Bool
    let onDismiss: () -> Void
    let onNewCanvas: () -> Void
    let onOpenWipCanvas: () -> Void
    let onImport: () -> Void
    let onCanvasSelected: (SavedCanvas) -> Void
    let onCanvasExportRequested: (SavedCanvas) -> Void
    var onCanvasCopyRequested: (SavedCanvas, String, Bool) -> Void = { _, _, _ in }
    let onCanvasInfoRequested: (SavedCanvas) -> Void
    let onCanvasDeleteRequested: (SavedCanvas, Bool) async -> Void
    let onCloudPlanOpenRequested: (CloudOnlyPlanRow) async -> Void
    let onCloudPlanRestoreRequested: (CloudOnlyPlanRow) async -> Void
    let isShowingCanvasInfo: Binding<Bool>
    let canvasInfoSheet: (SavedCanvas) -> AnyView
    @State private var selectedCanvasInfo: SavedCanvas?
    @State private var pendingDeleteConfirmation: SavedCanvasDeleteConfirmationState?
    @State private var ownershipFilter: PlanOwnershipFilter = .all

    private var filteredRows: [LibraryPlanRow] {
        rows.filter { ownershipFilter.includes(isShared: planRowIsShared($0, currentUserID: currentUserID)) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PlanOwnershipFilterView(selection: $ownershipFilter)
                }

                if hasWipCanvas {
                    Section("Current draft") {
                        Button(canvasPickerOpenWIPLabel(), action: onOpenWipCanvas)
                    }
                }

                Section {
                    if filteredRows.isEmpty {
                        Text(canvasPickerEmptyMessage())
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredRows, id: \.id) { row in
                            switch row {
                            case let .local(local):
                                LibraryCanvasRowView(
                                    row: local,
                                    onOpenRequested: { onCanvasSelected(local.canvas) },
                                    onExportRequested: { onCanvasExportRequested(local.canvas) },
                                    onCopyRequested: { canvas, name, enableSync in
                                        onCanvasCopyRequested(canvas, name, enableSync)
                                    },
                                    onInfoRequested: {
                                        selectedCanvasInfo = local.canvas
                                        onCanvasInfoRequested(local.canvas)
                                    },
                                    onDeleteRequested: { pendingDeleteConfirmation = SavedCanvasDeleteConfirmationState(canvas: local.canvas) },
                                    isCurrent: local.canvas.id == currentCanvasID
                                )
                            case let .cloud(cloud):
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
            .navigationTitle(regionName.map { "Plans for \($0)" } ?? "Plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onDismiss)
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button("Import", action: onImport)
                    Button("New canvas", action: onNewCanvas)
                }
            }

        }
        .sheet(item: $pendingDeleteConfirmation) { state in
            LibraryDeleteConfirmationSheet(
                itemLabel: "plan",
                hasCloudCopy: state.hasCloudCopy,
                onDismiss: { pendingDeleteConfirmation = nil },
                onConfirm: { deleteCloudCopy in
                    await onCanvasDeleteRequested(state.canvas, deleteCloudCopy)
                }
            )
            .presentationDetents([.height(state.hasCloudCopy ? 240 : 190)])
        }
        .sheet(isPresented: Binding(
            get: { isShowingCanvasInfo.wrappedValue && selectedCanvasInfo != nil },
            set: {
                if !$0 {
                    selectedCanvasInfo = nil
                    isShowingCanvasInfo.wrappedValue = false
                }
            }
        )) {
            if let selectedCanvasInfo {
                canvasInfoSheet(selectedCanvasInfo)
            }
        }
    }
}

struct CanvasCopyDialogView: View {
    let sourceName: String
    let onDismiss: () -> Void
    let onConfirm: (_ name: String, _ enableSync: Bool) -> Void

    @State private var name: String
    @State private var enableSync = false
    @State private var nameSelection: TextSelection?
    @FocusState private var isNameFocused: Bool

    init(
        sourceName: String,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping (_ name: String, _ enableSync: Bool) -> Void
    ) {
        self.sourceName = sourceName
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
        _name = State(initialValue: defaultCanvasCopyName(sourceName))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Plan name", text: $name, selection: $nameSelection)
                        .focused($isNameFocused)
                        .textInputAutocapitalization(.sentences)
                }
                Section {
                    Toggle("Enable Sync", isOn: $enableSync)
                } footer: {
                    Text("Create a separate cloud plan after creation.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Create Copy")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                isNameFocused = true
            }
            .onChange(of: isNameFocused) { _, isFocused in
                guard isFocused else { return }
                nameSelection = TextSelection(range: name.startIndex..<name.endIndex)
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isNameFocused = false
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create Copy") {
                        onConfirm(
                            name.trimmingCharacters(in: .whitespacesAndNewlines),
                            enableSync
                        )
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct CanvasSaveDialogView: View {
    @Binding var canvasName: String
    let showsCloudOnlyOptions: Bool
    var copyOnly = false
    var canCreateCopy = true
    @Binding var cloudOnlyPlanSaveChoice: CloudOnlyPlanSaveChoice
    @Binding var syncCopyToCloud: Bool
    let onDismiss: () -> Void
    let onConfirm: () -> Void
    @FocusState private var isNameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Canvas name", text: $canvasName)
                        .focused($isNameFocused)
                } footer: {
                    Text(canvasSaveDialogSupportingText())
                }
                if showsCloudOnlyOptions {
                    Section("Save destination") {
                        if copyOnly {
                            Text(
                                canCreateCopy
                                    ? "Saving creates a separate copy of this shared plan."
                                    : "Copying/exporting is restricted for this shared plan."
                            )
                            .foregroundStyle(.secondary)
                        } else if canCreateCopy {
                            Picker("Save destination", selection: $cloudOnlyPlanSaveChoice) {
                                ForEach(CloudOnlyPlanSaveChoice.allCases) { choice in
                                    Text(choice.label).tag(choice)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .accessibilityLabel("Save destination")
                        } else {
                            LabeledContent("Save destination", value: CloudOnlyPlanSaveChoice.updateCloud.label)
                            Text("Create local copy is unavailable.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if canCreateCopy && (copyOnly || cloudOnlyPlanSaveChoice == .createCopy) {
                            Toggle("Sync to cloud", isOn: $syncCopyToCloud)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(canvasSaveDialogTitle())
            .onChange(of: cloudOnlyPlanSaveChoice) { _, _ in
                isNameFocused = false
            }
            .onAppear {
                if !canCreateCopy {
                    cloudOnlyPlanSaveChoice = .updateCloud
                    syncCopyToCloud = false
                }
                isNameFocused = true
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isNameFocused = false
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: onConfirm)
                        .disabled(
                            canvasName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                (copyOnly && !canCreateCopy)
                        )
                }
            }
        }
    }
}

enum CanvasInfoDetailsField: Hashable {
    case title
    case notes
}

struct CanvasInfoDetailsSectionView: View {
    @Binding var title: String
    @Binding var notes: String
    let requiresNonBlankTitle: Bool
    var isEditable = true
    @FocusState.Binding var focusedField: CanvasInfoDetailsField?

    private var isTitleMissing: Bool {
        requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Section("Details") {
            if isEditable {
                TextField(canvasInfoTitleFieldLabel(), text: $title)
                    .focused($focusedField, equals: .title)
                TextField("Notes", text: $notes, axis: .vertical)
                    .focused($focusedField, equals: .notes)
                    .lineLimit(4, reservesSpace: true)
            } else {
                LabeledContent("Title", value: title.isEmpty ? "—" : title)
                LabeledContent("Notes", value: notes.isEmpty ? "—" : notes)
            }
            if isTitleMissing && isEditable {
                Text(canvasInfoRequiredTitleMessage())
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

struct CanvasInfoStatsSectionView: View {
    let stats: [CanvasInfoStatItem]

    var body: some View {
        Section("Stats") {
            ForEach(stats, id: \.label) { stat in
                HStack {
                    Text(stat.label)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    SelectableTextView(
                        text: stat.value,
                        textColor: .secondaryLabel,
                        textAlignment: .right
                    )
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }
}

struct DrawingStatsSheetView: View {
    private enum Field {
        case title
        case notes
    }

    @Binding var sheetState: DrawingStatsSheetState?
    let actionDockSide: MapActionDockSide
    let onCancel: () -> Void
    let onDismiss: () -> Void

    @State private var title = ""
    @State private var notes = ""
    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            Form {
                if let drawing = sheetState?.drawing {
                    Section("Details") {
                        if sheetState?.isEditable == true {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Name")
                                    .foregroundStyle(.secondary)
                                TextField("Name", text: $title)
                                    .focused($focusedField, equals: .title)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Notes")
                                    .foregroundStyle(.secondary)
                                TextField("Notes", text: $notes, axis: .vertical)
                                    .focused($focusedField, equals: .notes)
                                    .lineLimit(4, reservesSpace: true)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Name")
                                    .foregroundStyle(.secondary)
                                SelectableTextView(text: title.isEmpty ? "—" : title)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Notes")
                                    .foregroundStyle(.secondary)
                                SelectableTextView(text: notes.isEmpty ? "—" : notes)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    Section("Drawing") {
                        ForEach(buildDrawingBasicStats(drawing), id: \.label) { stat in
                            HStack {
                                Text(stat.label)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 12)
                                SelectableTextView(
                                    text: stat.value,
                                    textColor: .secondaryLabel,
                                    textAlignment: .right
                                )
                                .frame(maxWidth: .infinity, alignment: .trailing)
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
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Drawing info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
                if sheetState?.isEditable == true {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: onDismiss)
                    }
                } else {
                    ToolbarItem(placement: sheetMainActionToolbarPlacement(for: actionDockSide)) {
                        Button("Done", action: onDismiss)
                    }
                }
            }
            .onAppear {
                title = sheetState?.title ?? ""
                notes = sheetState?.notes ?? ""
                focusedField = sheetState?.focusTitleOnOpen == true ? .title : nil
            }
            .onChange(of: sheetState?.drawing.id) { _, _ in
                title = sheetState?.title ?? ""
                notes = sheetState?.notes ?? ""
                focusedField = sheetState?.focusTitleOnOpen == true ? .title : nil
            }
            .onChange(of: title) { _, newValue in
                guard sheetState?.title != newValue else {
                    return
                }
                sheetState?.title = newValue
            }
            .onChange(of: notes) { _, newValue in
                guard sheetState?.notes != newValue else {
                    return
                }
                sheetState?.notes = newValue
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
    @Environment(\.appActiveColor) private var chartColor

    let profile: ElevationProfile

    var body: some View {
        ElevationProfileChartView(
            profile: profile,
            color: chartColor,
            height: 144
        )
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

struct BrowseSelectedDrawingPaletteView: View {
    let drawing: MapDrawing
    let selectedPoiDistanceDisplay: String?
    let canTrackSelectedLine: Bool
    let isTrackingSelectedLine: Bool
    let onShowStats: () -> Void
    let onTrackSelectedLine: () -> Void

    var body: some View {
        SelectedDrawingSummaryView(
            drawing: drawing,
            stats: buildBrowseSelectedDrawingPreviewStats(
                drawing: drawing,
                selectedPoiDistanceDisplay: selectedPoiDistanceDisplay
            ),
            canTrackSelectedLine: canTrackSelectedLine,
            isTrackingSelectedLine: isTrackingSelectedLine,
            onShowStats: onShowStats,
            onTrackSelectedLine: onTrackSelectedLine,
            notesMaxLines: 3,
            actionSpacing: browseSelectedDrawingActionSpacing(),
            actionVerticalPadding: browseSelectedDrawingActionVerticalPadding()
        )
        .frame(maxWidth: 280, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: DrawingPaletteLayout.cornerRadius, style: .continuous))
    }
}

struct NormalModeCanvasInfoPaletteView: View {
    let onOpenInfo: () -> Void

    var body: some View {
        Button(action: onOpenInfo) {
            Image(systemName: "info.circle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(MapChromeStyle.foreground)
                .frame(width: MapChromeLayout.utilityButtonSize, height: MapChromeLayout.utilityButtonSize)
                .background(MapChromeStyle.secondaryBackground, in: RoundedRectangle(cornerRadius: DrawingPaletteLayout.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Canvas info")
    }
}

private struct SelectedDrawingInfoView: View {
    let drawing: MapDrawing
    let selectedPoiDistanceDisplay: String?
    let canTrackSelectedLine: Bool
    let isTrackingSelectedLine: Bool
    let onDeselect: () -> Void
    let onEditTitle: () -> Void
    let onShowStats: () -> Void
    let onTrackSelectedLine: () -> Void

    var body: some View {
        SelectedDrawingSummaryView(
            drawing: drawing,
            stats: buildSelectedDrawingPreviewStats(drawing: drawing, selectedPoiDistanceDisplay: selectedPoiDistanceDisplay),
            canTrackSelectedLine: canTrackSelectedLine,
            isTrackingSelectedLine: isTrackingSelectedLine,
            onShowStats: onShowStats,
            onTrackSelectedLine: onTrackSelectedLine,
            onDeselect: onDeselect,
            onEditTitle: onEditTitle
        )
    }
}

private struct SelectedDrawingSummaryView: View {
    let drawing: MapDrawing
    let stats: [DrawingStatItem]
    let canTrackSelectedLine: Bool
    let isTrackingSelectedLine: Bool
    let onShowStats: () -> Void
    let onTrackSelectedLine: () -> Void
    var onDeselect: (() -> Void)? = nil
    var onEditTitle: (() -> Void)? = nil
    var notesMaxLines: Int? = nil
    var actionSpacing: CGFloat = 6
    var actionVerticalPadding: CGFloat = 0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let onEditTitle {
                    Button(action: onEditTitle) {
                        Text(drawingNameDisplayValue(drawing.name))
                            .font(.headline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit drawing name")
                } else {
                    Text(drawingNameDisplayValue(drawing.name))
                        .font(.headline)
                }
                if let notesMaxLines,
                   let notes = selectedDrawingNotesPreview(drawing.notes) {
                    Text(notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(notesMaxLines)
                }
                ForEach(stats, id: \.label) { stat in
                    DrawingStatRow(stat: stat)
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: actionSpacing) {
                DrawingActionLink(label: "Info", verticalPadding: actionVerticalPadding, action: onShowStats)
                if canTrackSelectedLine || isTrackingSelectedLine {
                    DrawingActionLink(
                        label: isTrackingSelectedLine ? "Tracking" : "Track",
                        isEnabled: !isTrackingSelectedLine,
                        verticalPadding: actionVerticalPadding,
                        action: onTrackSelectedLine
                    )
                }
                if let onDeselect {
                    DrawingActionLink(label: "Deselect", verticalPadding: actionVerticalPadding, action: onDeselect)
                }
            }
        }
    }
}

private struct DrawingStatRow: View {
    let stat: DrawingStatItem
    @State private var copyFeedbackID = 0

    var body: some View {
        Button {
            guard let copyText = stat.copyText else {
                return
            }
            UIPasteboard.general.string = copyText
            copyFeedbackID += 1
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
        .sensoryFeedback(.success, trigger: copyFeedbackID)
    }
}

private struct DrawingActionLink: View {
    let label: String
    var isEnabled = true
    var verticalPadding: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .foregroundStyle(MapChromeStyle.foreground.opacity(isEnabled ? 1 : MapChromeStyle.disabledForegroundAlpha))
            .disabled(!isEnabled)
            .font(.body.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4 + verticalPadding)
            .background(MapChromeStyle.secondaryBackground.opacity(isEnabled ? 1 : MapChromeStyle.disabledForegroundAlpha), in: Capsule())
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
                .foregroundStyle(isSelected ? MapChromeStyle.background : MapChromeStyle.foreground)
                .frame(width: DrawingPaletteLayout.buttonDiameter, height: DrawingPaletteLayout.buttonDiameter)
                .background(isSelected ? MapChromeStyle.foreground : MapChromeStyle.secondaryBackground, in: Circle())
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
                .foregroundStyle((tint ?? MapChromeStyle.foreground).opacity(isEnabled ? 1 : 0.45))
                .frame(width: DrawingPaletteLayout.buttonDiameter, height: DrawingPaletteLayout.buttonDiameter)
                .background((tint ?? MapChromeStyle.secondaryBackground).opacity(tint == nil ? 1 : 0.18), in: Circle())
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
                        .stroke(selected ? MapChromeStyle.foreground : Color.clear, lineWidth: 2)
                }
                .frame(width: DrawingPaletteLayout.colorSwatchDiameter, height: DrawingPaletteLayout.colorSwatchDiameter)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.displayName)
    }
}

extension DrawingToolMode {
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
