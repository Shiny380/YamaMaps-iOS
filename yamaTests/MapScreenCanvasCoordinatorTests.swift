import Foundation
import Testing
@testable import yama

@MainActor
struct MapScreenCanvasCoordinatorTests {
    @Test func requestDrawingStatsDismissAppliesEditableDrawingInfoAndClosesSheet() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "line-1",
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ]
        )
        coordinator.drawingCanvasState.loadCanvas(savedDrawings: [drawing])
        coordinator.trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: "Lookout",
            notes: "Great view",
            isEditable: true
        )

        coordinator.requestDrawingStatsDismiss()

        #expect(coordinator.trackingState.drawingStatsSheetState == nil)
        #expect(coordinator.drawingCanvasState.drawings.first?.name == "Lookout")
        #expect(coordinator.drawingCanvasState.drawings.first?.notes == "Great view")
    }

    @Test func openSelectedDrawingStatsPreservesTitleFocusIntent() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: 0, longitude: 0)]
        )

        coordinator.openSelectedDrawingStats(
            selectedDrawing: drawing,
            isEditable: true,
            focusTitleOnOpen: true
        )

        #expect(coordinator.trackingState.drawingStatsSheetState?.focusTitleOnOpen == true)
    }

    @Test func requestDrawingStatsDismissLeavesReadOnlyDrawingUnchanged() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: 0, longitude: 0)]
        )
        coordinator.drawingCanvasState.loadCanvas(savedDrawings: [drawing])
        coordinator.trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: "Read only",
            notes: "Ignored",
            isEditable: false
        )

        coordinator.requestDrawingStatsDismiss()

        #expect(coordinator.trackingState.drawingStatsSheetState == nil)
        #expect(coordinator.drawingCanvasState.drawings.first?.name == "")
        #expect(coordinator.drawingCanvasState.drawings.first?.notes == "")
    }

    @Test func cancelDrawingStatsDismissDiscardsEditableChangesAndClosesSheet() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "line-2",
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ],
            info: CanvasInfo(title: "Original", notes: "Keep")
        )
        coordinator.drawingCanvasState.loadCanvas(savedDrawings: [drawing])
        coordinator.trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: "Changed",
            notes: "Discard me",
            isEditable: true
        )

        coordinator.cancelDrawingStatsDismiss()

        #expect(coordinator.trackingState.drawingStatsSheetState == nil)
        #expect(coordinator.drawingCanvasState.drawings.first?.name == "Original")
        #expect(coordinator.drawingCanvasState.drawings.first?.notes == "Keep")
    }

    @Test func requestCanvasInfoDismissAppliesDraftChangesAndClosesSheet() {
        var session = DrawingCanvasSessionState()
        session.currentCanvasInfo = CanvasInfo(title: "Original", notes: "Keep")
        let coordinator = makeCoordinator(drawingCanvasSession: session) { title, notes in
            session.currentCanvasInfo = CanvasInfo(title: title, notes: notes)
        }

        coordinator.openCanvasInfoEditor()
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Updated"

        coordinator.requestCanvasInfoDismiss()

        #expect(coordinator.presentationState.infoEditor.isPresenting == false)
        #expect(session.currentCanvasInfo?.title == "Changed")
        #expect(session.currentCanvasInfo?.notes == "Updated")
    }

    @Test func cancelCanvasInfoDismissDiscardsDraftChangesAndClosesSheet() {
        var session = DrawingCanvasSessionState()
        session.currentCanvasInfo = CanvasInfo(title: "Original", notes: "Keep")
        let coordinator = makeCoordinator(drawingCanvasSession: session) { title, notes in
            session.currentCanvasInfo = CanvasInfo(title: title, notes: notes)
        }

        coordinator.openCanvasInfoEditor()
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Discard me"

        coordinator.cancelCanvasInfoDismiss()

        #expect(coordinator.presentationState.infoEditor.isPresenting == false)
        #expect(session.currentCanvasInfo?.title == "Original")
        #expect(session.currentCanvasInfo?.notes == "Keep")
    }

    @Test func requestCanvasInfoDismissAppliesSavedCanvasChangesAndClosesSheet() async {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Original", notes: "Keep"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        var updatedCanvas: SavedCanvas?
        var updatedTitle: String?
        var updatedNotes: String?
        let coordinator = makeCoordinator(onUpdateSavedCanvasInfo: { canvas, title, notes in
            updatedCanvas = canvas
            updatedTitle = title
            updatedNotes = notes
            return canvas
        })

        coordinator.openSavedCanvasInfo(savedCanvas)
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Updated"

        coordinator.requestCanvasInfoDismiss()
        await waitUntil { updatedCanvas != nil }

        #expect(updatedCanvas?.id == savedCanvas.id)
        #expect(updatedTitle == "Changed")
        #expect(updatedNotes == "Updated")
        #expect(coordinator.presentationState.infoEditor.isPresenting == false)
    }

    private func makeCoordinator(
        drawingCanvasSession: DrawingCanvasSessionState? = nil,
        onApplyDraftCanvasInfo: @escaping (_ title: String, _ notes: String) -> Void = { _, _ in },
        onUpdateSavedCanvasInfo: @escaping (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas = { savedCanvas, _, _ in savedCanvas }
    ) -> MapScreenCanvasCoordinator {
        MapScreenCanvasCoordinator(
            dependencies: .init(
                drawingCanvasSession: drawingCanvasSession ?? DrawingCanvasSessionState(),
                recordingRepository: RecordingGPXRepository(),
                onBeginDrawing: {},
                onRequestCloseDrawing: { _ in },
                onLoadSavedCanvas: { _ in },
                onDeleteSavedCanvas: { _ in },
                onSaveActiveCanvas: { _, _, _ in nil },
                onApplyDraftCanvasInfo: onApplyDraftCanvasInfo,
                onUpdateSavedCanvasInfo: onUpdateSavedCanvasInfo,
                planRegionResolver: PlanRegionResolver(exactRegionIDs: [:], candidates: []),
                onImportGeoJSONCanvas: { _ in fatalError("unused") },
                onOpenRegionByID: { _ in .unresolved },
                onClearDisplayedRoute: {},
                onActivityStateChange: { _ in }
            )
        )
    }

    private func waitUntil(
        _ predicate: @escaping @MainActor () -> Bool,
        attempts: Int = 20
    ) async {
        for _ in 0..<attempts {
            if predicate() {
                return
            }
            await Task.yield()
        }
    }
}
