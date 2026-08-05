import Foundation

struct CanvasInfoEditorRestoreState: Equatable, Sendable {
    let target: CanvasInfoEditorRestoreTarget
    let savedCanvasID: String?
    let savedCanvasRegionID: String?
    let title: String
    let notes: String
    let isEditable: Bool
}

enum CanvasInfoEditorRestoreTarget: Equatable, Sendable {
    case draft
    case savedCanvas
}

struct RestoredCanvasInfoEditor: Equatable, Sendable {
    let target: CanvasInfoEditorTarget
    let title: String
    let notes: String
    let isEditable: Bool
}

func makeCanvasInfoEditorRestoreState(
    target: CanvasInfoEditorTarget?,
    title: String,
    notes: String,
    isEditable: Bool
) -> CanvasInfoEditorRestoreState? {
    switch target {
    case nil:
        return nil
    case .draft:
        return CanvasInfoEditorRestoreState(
            target: .draft,
            savedCanvasID: nil,
            savedCanvasRegionID: nil,
            title: title,
            notes: notes,
            isEditable: isEditable
        )
    case let .savedCanvas(savedCanvas):
        return CanvasInfoEditorRestoreState(
            target: .savedCanvas,
            savedCanvasID: savedCanvas.id,
            savedCanvasRegionID: savedCanvas.regionID,
            title: title,
            notes: notes,
            isEditable: isEditable
        )
    }
}

func restoreCanvasInfoEditor(
    restoreState: CanvasInfoEditorRestoreState?,
    savedCanvases: [SavedCanvas]
) -> RestoredCanvasInfoEditor? {
    guard let restoreState else {
        return nil
    }

    switch restoreState.target {
    case .draft:
        return RestoredCanvasInfoEditor(
            target: .draft,
            title: restoreState.title,
            notes: restoreState.notes,
            isEditable: restoreState.isEditable
        )
    case .savedCanvas:
        guard let savedCanvas = savedCanvases.first(where: {
            $0.id == restoreState.savedCanvasID && $0.regionID == restoreState.savedCanvasRegionID
        }) else {
            return nil
        }
        return RestoredCanvasInfoEditor(
            target: .savedCanvas(savedCanvas),
            title: restoreState.title,
            notes: restoreState.notes,
            isEditable: restoreState.isEditable
        )
    }
}

struct RecordingInfoEditorRestoreState: Equatable, Sendable {
    let recordingID: String
    let title: String
    let notes: String
}

struct RestoredRecordingInfoEditor: Equatable, Sendable {
    let editor: RecordingInfoEditorSession
    let title: String
    let notes: String
    let statsState: RecordingInfoStatsState
}

func makeRecordingInfoEditorRestoreState(
    editor: RecordingInfoEditorSession?,
    title: String,
    notes: String
) -> RecordingInfoEditorRestoreState? {
    guard let editor else {
        return nil
    }
    return RecordingInfoEditorRestoreState(
        recordingID: editor.savedRecording.id,
        title: title,
        notes: notes
    )
}

func restoreRecordingInfoEditor(
    restoreState: RecordingInfoEditorRestoreState?,
    displayedSavedRoute: DisplayedSavedRecording?,
    savedRecordings: [SavedRouteRecording]
) -> RestoredRecordingInfoEditor? {
    guard let restoreState else {
        return nil
    }

    let savedRecording = displayedSavedRoute?.recording.takeIf { $0.id == restoreState.recordingID }
        ?? savedRecordings.first(where: { $0.id == restoreState.recordingID })
        ?? nil
    guard let savedRecording else {
        return nil
    }

    return RestoredRecordingInfoEditor(
        editor: RecordingInfoEditorSession(savedRecording: savedRecording),
        title: restoreState.title,
        notes: restoreState.notes,
        statsState: loadedRecordingInfoStatsFromDisplayedRoute(
            savedRecordingID: savedRecording.id,
            displayedSavedRoute: displayedSavedRoute
        ) ?? .unloaded
    )
}

struct DrawingStatsSheetRestoreState: Equatable, Sendable {
    let drawingID: String
    let title: String
    let notes: String
    let isEditable: Bool
    let focusTitleOnOpen: Bool

    init(
        drawingID: String,
        title: String,
        notes: String,
        isEditable: Bool,
        focusTitleOnOpen: Bool = false
    ) {
        self.drawingID = drawingID
        self.title = title
        self.notes = notes
        self.isEditable = isEditable
        self.focusTitleOnOpen = focusTitleOnOpen
    }
}

func makeDrawingStatsSheetRestoreState(_ sheetState: DrawingStatsSheetState?) -> DrawingStatsSheetRestoreState? {
    guard let sheetState else {
        return nil
    }
    return DrawingStatsSheetRestoreState(
        drawingID: sheetState.drawing.id,
        title: sheetState.title,
        notes: sheetState.notes,
        isEditable: sheetState.isEditable,
        focusTitleOnOpen: sheetState.focusTitleOnOpen
    )
}

func restoreDrawingStatsSheet(
    restoreState: DrawingStatsSheetRestoreState?,
    drawings: [MapDrawing],
    lineElevationState: DrawingStatsLineElevationState = .idle
) -> DrawingStatsSheetState? {
    guard let restoreState,
          let drawing = drawings.first(where: { $0.id == restoreState.drawingID }) else {
        return nil
    }

    return DrawingStatsSheetState(
        drawing: drawing,
        title: restoreState.title,
        notes: restoreState.notes,
        isEditable: restoreState.isEditable,
        focusTitleOnOpen: restoreState.focusTitleOnOpen,
        lineElevationState: lineElevationState
    )
}

private extension SavedRouteRecording {
    func takeIf(_ predicate: (SavedRouteRecording) -> Bool) -> SavedRouteRecording? {
        predicate(self) ? self : nil
    }
}
