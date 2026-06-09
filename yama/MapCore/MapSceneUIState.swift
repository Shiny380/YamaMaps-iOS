import Foundation

enum MapActionDockSide: String, Equatable, Sendable, Codable {
    case bottomLeft
    case bottomRight
}

enum MapActivityState: String, Equatable, Sendable, Codable {
    case `default`
    case createRegion
    case draw
    case record
}

enum MapSceneSheet: String, Equatable, Sendable, Codable {
    case canvasPicker
    case recordingPicker
    case drawingStats
    case layers
}

enum MapSceneDialog: String, Equatable, Sendable, Codable {
    case collaborationPlan
    case unsavedCanvasChanges
    case saveCanvas
    case saveRoute
    case recordingCancel
}

struct MapScenePickerState: Equatable, Sendable, Codable {
    let searchText: String

    init(searchText: String = "") {
        self.searchText = searchText
    }
}

struct MapSceneEditorState: Equatable, Sendable, Codable {
    let title: String
    let notes: String
    let fileName: String

    init(title: String = "", notes: String = "", fileName: String = "") {
        self.title = title
        self.notes = notes
        self.fileName = fileName
    }
}

struct MapSceneUIState: Equatable, Sendable, Codable {
    let activityState: MapActivityState
    let actionDockSide: MapActionDockSide
    let activeSheet: MapSceneSheet?
    let activeDialog: MapSceneDialog?
    let canvasPicker: MapScenePickerState
    let recordingPicker: MapScenePickerState
    let editor: MapSceneEditorState
    let selectedPOIDistanceDisplay: String?
    let isDrawingCanvasVisible: Bool
    let isDisplayedRouteVisible: Bool

    init(
        activityState: MapActivityState = .default,
        actionDockSide: MapActionDockSide = .bottomRight,
        activeSheet: MapSceneSheet? = nil,
        activeDialog: MapSceneDialog? = nil,
        canvasPicker: MapScenePickerState = MapScenePickerState(),
        recordingPicker: MapScenePickerState = MapScenePickerState(),
        editor: MapSceneEditorState = MapSceneEditorState(),
        selectedPOIDistanceDisplay: String? = nil,
        isDrawingCanvasVisible: Bool = true,
        isDisplayedRouteVisible: Bool = true
    ) {
        self.activityState = activityState
        self.actionDockSide = actionDockSide
        self.activeSheet = activeSheet
        self.activeDialog = activeDialog
        self.canvasPicker = canvasPicker
        self.recordingPicker = recordingPicker
        self.editor = editor
        self.selectedPOIDistanceDisplay = selectedPOIDistanceDisplay?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.isDrawingCanvasVisible = isDrawingCanvasVisible
        self.isDisplayedRouteVisible = isDisplayedRouteVisible
    }

    var isPresentingModal: Bool {
        activeSheet != nil || activeDialog != nil
    }

    func presenting(sheet: MapSceneSheet) -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            activeSheet: sheet,
            activeDialog: activeDialog,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isDrawingCanvasVisible,
            isDisplayedRouteVisible: isDisplayedRouteVisible
        )
    }

    func presenting(dialog: MapSceneDialog) -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            activeSheet: activeSheet,
            activeDialog: dialog,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isDrawingCanvasVisible,
            isDisplayedRouteVisible: isDisplayedRouteVisible
        )
    }

    func changingActivity(to activityState: MapActivityState) -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            activeSheet: activeSheet,
            activeDialog: activeDialog,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isDrawingCanvasVisible,
            isDisplayedRouteVisible: isDisplayedRouteVisible
        )
    }

    func settingActionDockSide(_ actionDockSide: MapActionDockSide) -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            activeSheet: activeSheet,
            activeDialog: activeDialog,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isDrawingCanvasVisible,
            isDisplayedRouteVisible: isDisplayedRouteVisible
        )
    }

    func clearingPresentation() -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isDrawingCanvasVisible,
            isDisplayedRouteVisible: isDisplayedRouteVisible
        )
    }

    func settingDrawingCanvasVisible(_ isVisible: Bool) -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            activeSheet: activeSheet,
            activeDialog: activeDialog,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isVisible,
            isDisplayedRouteVisible: isDisplayedRouteVisible
        )
    }

    func settingDisplayedRouteVisible(_ isVisible: Bool) -> MapSceneUIState {
        MapSceneUIState(
            activityState: activityState,
            actionDockSide: actionDockSide,
            activeSheet: activeSheet,
            activeDialog: activeDialog,
            canvasPicker: canvasPicker,
            recordingPicker: recordingPicker,
            editor: editor,
            selectedPOIDistanceDisplay: selectedPOIDistanceDisplay,
            isDrawingCanvasVisible: isDrawingCanvasVisible,
            isDisplayedRouteVisible: isVisible
        )
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
