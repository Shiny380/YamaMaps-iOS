import Testing
@testable import yama

@MainActor
struct CanvasCloseSupportTests {
    @Test func hasUnsavedCanvasChangesFalseForBlankDraft() {
        #expect(!hasUnsavedCanvasChanges(drawingCanvasSession: DrawingCanvasSessionState()))
    }

    @Test func hasUnsavedCanvasChangesFalseWhenDraftMatchesSavedCanvas() {
        let savedCanvas = savedCanvas(
            id: "canvas-1",
            info: CanvasInfo(title: "Ridge", notes: "notes"),
            drawings: [sampleDrawing(id: "7")]
        )
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = savedCanvas.id
        session.currentCanvasInfo = savedCanvas.info
        session.currentCanvasBaseline = CanvasDraftBaseline.fromSavedCanvas(savedCanvas)
        session.canvasState.loadCanvas(savedDrawings: savedCanvas.drawings)

        #expect(!hasUnsavedCanvasChanges(drawingCanvasSession: session))
    }

    @Test func hasUnsavedCanvasChangesTrueWhenDraftInfoChanges() {
        let savedCanvas = savedCanvas(id: "canvas-1", info: CanvasInfo(title: "Ridge", notes: "notes"))
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = savedCanvas.id
        session.currentCanvasInfo = CanvasInfo(title: "Ridge 2", notes: "notes")
        session.currentCanvasBaseline = CanvasDraftBaseline.fromSavedCanvas(savedCanvas)

        #expect(hasUnsavedCanvasChanges(drawingCanvasSession: session))
    }

    @Test func hasUnsavedCanvasChangesTrueWhenAppliedDrawingMetadataChanges() {
        let savedCanvas = savedCanvas(id: "canvas-1", drawings: [sampleDrawing(id: "7")])
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = savedCanvas.id
        session.currentCanvasInfo = savedCanvas.info
        session.currentCanvasBaseline = CanvasDraftBaseline.fromSavedCanvas(savedCanvas)
        session.canvasState.loadCanvas(savedDrawings: savedCanvas.drawings)
        session.canvasState.updateDrawingInfo(drawingID: "7", title: "Lookout", notes: "Great view")

        #expect(hasUnsavedCanvasChanges(drawingCanvasSession: session))
    }

    @Test func requestCanvasCloseIfDirtyDefersWhenDraftDirty() {
        let session = DrawingCanvasSessionState()
        session.currentCanvasName = "Draft"
        var pendingAction: PendingCanvasCloseAction?
        var showDialog = false
        var continued = false

        requestCanvasCloseIfDirty(
            drawingCanvasSession: session,
            setPendingCanvasCloseAction: { pendingAction = $0 },
            setShowUnsavedCanvasChangesDialog: { showDialog = $0 },
            continueClose: { continued = true }
        )

        #expect(!continued)
        #expect(showDialog)
        #expect(pendingAction != nil)
    }

    @Test func requestCanvasCloseIfDirtyContinuesImmediatelyWhenClean() {
        var pendingAction: PendingCanvasCloseAction?
        var showDialog = false
        var continued = false

        requestCanvasCloseIfDirty(
            drawingCanvasSession: DrawingCanvasSessionState(),
            setPendingCanvasCloseAction: { pendingAction = $0 },
            setShowUnsavedCanvasChangesDialog: { showDialog = $0 },
            continueClose: { continued = true }
        )

        #expect(continued)
        #expect(!showDialog)
        #expect(pendingAction == nil)
    }

    @Test func continueAndCancelPendingCanvasCloseMatchAndroidFlow() {
        var continued = false
        var pendingAction: PendingCanvasCloseAction? = PendingCanvasCloseAction(continueClose: { continued = true })
        var showDialog = true

        continuePendingCanvasClose(
            pendingCanvasCloseAction: pendingAction,
            setPendingCanvasCloseAction: { pendingAction = $0 },
            setShowUnsavedCanvasChangesDialog: { showDialog = $0 }
        )

        #expect(continued)
        #expect(!showDialog)
        #expect(pendingAction == nil)

        pendingAction = PendingCanvasCloseAction(continueClose: { continued = true })
        showDialog = true
        cancelPendingCanvasClose(
            setPendingCanvasCloseAction: { pendingAction = $0 },
            setShowUnsavedCanvasChangesDialog: { showDialog = $0 }
        )

        #expect(!showDialog)
        #expect(pendingAction == nil)
    }

    @Test func resolveCanvasCloseSaveDecisionMatchesAndroidRules() {
        let unchanged = resolveCanvasCloseSaveDecision(
            currentCanvasID: "canvas-1",
            currentCanvasName: "Ridge",
            savedCanvases: [savedCanvas(id: "canvas-1", info: CanvasInfo(title: "Ridge", notes: ""))]
        )
        let blankDraftName = resolveCanvasCloseSaveDecision(
            currentCanvasID: "canvas-1",
            currentCanvasName: "   ",
            savedCanvases: [savedCanvas(id: "canvas-1", info: CanvasInfo(title: "Ridge", notes: ""))]
        )
        let renamed = resolveCanvasCloseSaveDecision(
            currentCanvasID: "canvas-1",
            currentCanvasName: "New name",
            savedCanvases: [savedCanvas(id: "canvas-1", info: CanvasInfo(title: "Ridge", notes: ""))]
        )

        #expect(unchanged == CanvasCloseSaveDecision(shouldOverwriteCurrent: true, requestedName: "Ridge"))
        #expect(blankDraftName == CanvasCloseSaveDecision(shouldOverwriteCurrent: true, requestedName: "Ridge"))
        #expect(renamed == CanvasCloseSaveDecision(shouldOverwriteCurrent: false, requestedName: "New name"))
    }

    @Test func resolveCanvasCloseDialogPrefillNameFallsBackToSavedName() {
        let prefill = resolveCanvasCloseDialogPrefillName(
            currentCanvasID: "canvas-1",
            currentCanvasName: nil,
            savedCanvases: [savedCanvas(id: "canvas-1", info: CanvasInfo(title: "Ridge", notes: ""))]
        )

        #expect(prefill == "Ridge")
    }

    @Test func copyRestrictedPlanOpensReadOnly() {
        #expect(shouldOpenCopyRestrictedPlanReadOnly(canCopyOrExport: false))
        #expect(!shouldOpenCopyRestrictedPlanReadOnly(canCopyOrExport: true))
    }

    @Test func copyRestrictedEditorKeepsCurrentPlanWhenEnteringPlanning() {
        #expect(!shouldStartBlankPlanForPlanning(canEdit: true, canCopyOrExport: false))
    }

    @Test func copyRestrictedViewerStartsBlankPlanWhenEnteringPlanning() {
        #expect(shouldStartBlankPlanForPlanning(canEdit: false, canCopyOrExport: false))
    }

    @Test func requestNewCanvasWithCloseCheckRunsNewCanvasFlowAfterConfirmation() {
        var pendingAction: (() -> Void)?
        var cleared = false
        var updatedRegionID: String?
        var dismissed = false
        var entered = false

        requestNewCanvasWithCloseCheck(
            regionID: "region-1",
            requestCanvasCloseIfDirty: { pendingAction = $0 },
            clearTrackedLine: { cleared = true },
            clearActiveCanvas: { cleared = true },
            setRegionDraft: { regionID, _ in updatedRegionID = regionID },
            dismissPicker: { dismissed = true },
            enterDrawSession: { entered = true }
        )
        pendingAction?()

        #expect(cleared)
        #expect(updatedRegionID == "region-1")
        #expect(dismissed)
        #expect(entered)
    }

    @Test func requestSavedCanvasOpenWithCloseCheckMatchesAndroidRules() {
        let savedCanvas = savedCanvas(id: "canvas-2")
        var requestedPrompt = false
        var loadedCanvas: SavedCanvas?
        var dismissed = false
        var entered = false

        requestSavedCanvasOpenWithCloseCheck(
            regionID: "region-1",
            currentCanvasSourceID: "canvas-2",
            savedCanvas: savedCanvas,
            requestCanvasCloseIfDirty: { _ in requestedPrompt = true },
            clearTrackedLine: {},
            loadCanvas: { loadedCanvas = $0 },
            dismissPicker: { dismissed = true },
            completeCanvasOpen: { entered = true }
        )

        #expect(!requestedPrompt)
        #expect(loadedCanvas == nil)
        #expect(dismissed)
        #expect(entered)

        var deferredAction: (() -> Void)?
        loadedCanvas = nil
        dismissed = false
        entered = false
        requestSavedCanvasOpenWithCloseCheck(
            regionID: "region-1",
            currentCanvasSourceID: "canvas-1",
            savedCanvas: savedCanvas,
            requestCanvasCloseIfDirty: { deferredAction = $0 },
            clearTrackedLine: {},
            loadCanvas: { loadedCanvas = $0 },
            dismissPicker: { dismissed = true },
            completeCanvasOpen: { entered = true }
        )
        deferredAction?()

        #expect(loadedCanvas == savedCanvas)
        #expect(dismissed)
        #expect(entered)
    }

    @Test func loadSavedCanvasIntoSessionSyncsCurrentCanvasAndDraft() {
        let session = DrawingCanvasSessionState()
        let savedCanvas = savedCanvas(
            id: "canvas-2",
            info: CanvasInfo(title: "Ridge", notes: "notes"),
            drawings: [sampleDrawing(id: "9")]
        )

        loadSavedCanvasIntoSession(regionID: "region-1", savedCanvas: savedCanvas, drawingCanvasSession: session)

        #expect(session.currentCanvasSourceID == savedCanvas.id)
        #expect(session.currentCanvasInfo == savedCanvas.info)
        #expect(session.currentCanvasBaseline == CanvasDraftBaseline.fromSavedCanvas(savedCanvas))
        #expect(session.canvasState.drawings == savedCanvas.drawings)
        #expect(session.draft(forRegionID: "region-1")?.sourceCanvasID == savedCanvas.id)
        #expect(session.draft(forRegionID: "region-1")?.info == savedCanvas.info)
        #expect(session.draft(forRegionID: "region-1")?.baseline == CanvasDraftBaseline.fromSavedCanvas(savedCanvas))
    }

    @Test func applyDraftCanvasInfoToSessionUpdatesActiveSessionAndDraft() {
        let session = DrawingCanvasSessionState()
        applyDraftCanvasInfoToSession(
            drawingCanvasSession: session,
            regionID: "region-1",
            sourceCanvasID: "canvas-7",
            title: "Survey A",
            notes: "tree line"
        )

        #expect(session.currentCanvasSourceID == "canvas-7")
        #expect(session.currentCanvasName == "Survey A")
        #expect(session.currentCanvasNotes == "tree line")
        #expect(session.draft(forRegionID: "region-1")?.sourceCanvasID == "canvas-7")
    }

    @Test func deletingSavedCanvasUnlinksButPreservesDraft() {
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = "canvas-9"
        session.currentCanvasInfo = CanvasInfo(title: "Ridge", notes: "notes")
        session.setDraft(
            CanvasDraft(
                sourceCanvasID: "canvas-9",
                info: CanvasInfo(title: "Ridge", notes: "notes"),
                drawings: [sampleDrawing(id: "7")]
            ),
            forRegionID: "region-1"
        )

        detachDeletedCanvasFromDrafts(
            drawingCanvasSession: session,
            activeCanvasRegionID: "region-1",
            regionID: "region-1",
            deletedCanvasID: "canvas-9"
        )

        #expect(session.currentCanvasSourceID == nil)
        #expect(session.currentCanvasBaseline == .empty)
        #expect(session.draft(forRegionID: "region-1")?.sourceCanvasID == nil)
        #expect(session.draft(forRegionID: "region-1")?.baseline == .empty)
        #expect(session.draft(forRegionID: "region-1")?.drawings == [sampleDrawing(id: "7")])
    }

    @Test func syncingSavedCanvasMetadataPropagatesToLinkedDrafts() {
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = "canvas-5"
        session.currentCanvasInfo = CanvasInfo(title: "Old", notes: "old")
        session.setDraft(
            CanvasDraft(
                sourceCanvasID: "canvas-5",
                info: CanvasInfo(title: "Old", notes: "old"),
                drawings: [sampleDrawing(id: "7")]
            ),
            forRegionID: "region-1"
        )
        let updatedCanvas = savedCanvas(id: "canvas-5", info: CanvasInfo(title: "New", notes: "new"))

        syncSavedCanvasToDrafts(
            drawingCanvasSession: session,
            activeCanvasRegionID: "region-1",
            regionID: "region-1",
            savedCanvas: updatedCanvas
        )

        #expect(session.currentCanvasInfo == updatedCanvas.info)
        #expect(session.currentCanvasBaseline == CanvasDraftBaseline.fromSavedCanvas(updatedCanvas))
        #expect(session.draft(forRegionID: "region-1")?.info == updatedCanvas.info)
        #expect(session.draft(forRegionID: "region-1")?.baseline == CanvasDraftBaseline.fromSavedCanvas(updatedCanvas))
    }

    private func savedCanvas(
        id: String = "canvas-1",
        info: CanvasInfo? = nil,
        drawings: [MapDrawing] = []
    ) -> SavedCanvas {
        SavedCanvas(
            id: id,
            userID: "user-1",
            regionID: "region-1",
            info: info ?? CanvasInfo(title: "Canvas", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: drawings
        )
    }

    private func sampleDrawing(id: String) -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: .line,
            points: [
                GeoPoint(latitude: -33.86, longitude: 151.20),
                GeoPoint(latitude: -33.87, longitude: 151.21)
            ]
        )
    }
}
