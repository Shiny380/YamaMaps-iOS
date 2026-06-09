import Testing
@testable import yama

@MainActor
struct MapSceneUIStateTests {
    @Test func uiStateDefaultsToDefaultActivityWithoutPresentedModal() {
        let state = MapSceneUIState()

        #expect(state.activityState == .default)
        #expect(state.activeSheet == nil)
        #expect(state.activeDialog == nil)
        #expect(state.isPresentingModal == false)
    }

    @Test func presentingSheetKeepsOtherTransientFields() {
        let state = MapSceneUIState(
            canvasPicker: MapScenePickerState(searchText: "ridge"),
            editor: MapSceneEditorState(title: "Draft", notes: "Notes", fileName: "draft")
        )

        let updated = state.presenting(sheet: .layers)

        #expect(updated.activeSheet == .layers)
        #expect(updated.activeDialog == nil)
        #expect(updated.canvasPicker.searchText == "ridge")
        #expect(updated.editor.title == "Draft")
    }

    @Test func presentingDialogMarksStateAsModal() {
        let updated = MapSceneUIState().presenting(dialog: .saveCanvas)

        #expect(updated.activeDialog == .saveCanvas)
        #expect(updated.isPresentingModal)
    }

    @Test func clearingPresentationClearsBothSheetAndDialog() {
        let state = MapSceneUIState(
            activityState: .draw,
            activeSheet: .canvasPicker,
            activeDialog: .unsavedCanvasChanges,
            selectedPOIDistanceDisplay: " 120m "
        )

        let cleared = state.clearingPresentation()

        #expect(cleared.activityState == .draw)
        #expect(cleared.activeSheet == nil)
        #expect(cleared.activeDialog == nil)
        #expect(cleared.selectedPOIDistanceDisplay == "120m")
    }

    @Test func changingActivityPreservesPresentationState() {
        let state = MapSceneUIState(activeSheet: .recordingPicker)

        let updated = state.changingActivity(to: .record)

        #expect(updated.activityState == .record)
        #expect(updated.activeSheet == .recordingPicker)
    }

    @Test func settingActionDockSidePreservesOtherTransientState() {
        let state = MapSceneUIState(
            activityState: .draw,
            actionDockSide: .bottomRight,
            activeSheet: .layers,
            selectedPOIDistanceDisplay: "25m",
            isDrawingCanvasVisible: true,
            isDisplayedRouteVisible: false
        )

        let updated = state.settingActionDockSide(.bottomLeft)

        #expect(updated.actionDockSide == .bottomLeft)
        #expect(updated.activityState == .draw)
        #expect(updated.activeSheet == .layers)
        #expect(updated.selectedPOIDistanceDisplay == "25m")
        #expect(updated.isDrawingCanvasVisible)
        #expect(updated.isDisplayedRouteVisible == false)
    }

    @Test func settingDrawingCanvasVisibilityPreservesOtherTransientState() {
        let state = MapSceneUIState(
            activityState: .draw,
            activeSheet: .layers,
            selectedPOIDistanceDisplay: "25m",
            isDrawingCanvasVisible: true,
            isDisplayedRouteVisible: false
        )

        let updated = state.settingDrawingCanvasVisible(false)

        #expect(updated.isDrawingCanvasVisible == false)
        #expect(updated.isDisplayedRouteVisible == false)
        #expect(updated.activityState == .draw)
        #expect(updated.activeSheet == .layers)
        #expect(updated.selectedPOIDistanceDisplay == "25m")
    }

    @Test func settingDisplayedRouteVisibilityPreservesOtherTransientState() {
        let state = MapSceneUIState(
            activityState: .record,
            activeDialog: .saveRoute,
            isDrawingCanvasVisible: false,
            isDisplayedRouteVisible: true
        )

        let updated = state.settingDisplayedRouteVisible(false)

        #expect(updated.isDisplayedRouteVisible == false)
        #expect(updated.isDrawingCanvasVisible == false)
        #expect(updated.activityState == .record)
        #expect(updated.activeDialog == .saveRoute)
    }
}
