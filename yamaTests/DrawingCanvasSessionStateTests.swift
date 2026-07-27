import Testing
@testable import yama

@MainActor
struct DrawingCanvasSessionStateTests {
    @Test func snapshotCurrentDraftDoesNotPersistSelectionState() {
        let session = DrawingCanvasSessionState()
        session.loadedCanvasRegionID = "region-3"
        session.canvasState.setTool(.line)
        session.canvasState.updatePathSnapEnabled(false)
        session.canvasState.startStroke(point: GeoPoint(latitude: -35.0, longitude: 149.0))
        session.canvasState.appendPoint(GeoPoint(latitude: -35.001, longitude: 149.001))
        session.canvasState.finishStroke()
        let drawingID = try! #require(session.canvasState.drawings.first?.id)
        session.canvasState.selectDrawing(drawingID)

        session.cacheCurrentDraft(regionID: "region-3")
        session.canvasState.clearSelectionState()
        session.loadDraftForRegion("region-3")

        let restoredSession = DrawingCanvasSessionState()
        restoredSession.setDraft(try! #require(session.draft(forRegionID: "region-3")), forRegionID: "region-3")
        restoredSession.loadDraftForRegion("region-3")

        #expect(session.canvasState.selectedDrawingID == nil)
        #expect(restoredSession.canvasState.drawings.isEmpty == false)
        #expect(restoredSession.canvasState.snapshotHistory().undoHistory.isEmpty == false)
        #expect(restoredSession.canvasState.isPathSnapEnabled == false)
    }

    @Test func loadDraftForRegionRestoresSavedCanvasLinkAndDrawings() {
        let session = DrawingCanvasSessionState()
        let savedDrawing = MapDrawing(
            id: "7",
            featureType: .line,
            points: [
                GeoPoint(latitude: -33.86, longitude: 151.20),
                GeoPoint(latitude: -33.87, longitude: 151.21)
            ],
            info: CanvasInfo(title: "Fence line", notes: "east side")
        )
        session.setDraft(
            CanvasDraft(
                sourceCanvasID: "canvas-7",
                info: CanvasInfo(title: "Survey A", notes: "tree line"),
                drawings: [savedDrawing],
                baseline: CanvasDraftBaseline(
                    kind: .saved,
                    canvasID: "canvas-7",
                    info: CanvasInfo(title: "Survey A", notes: "tree line"),
                    drawings: [savedDrawing]
                )
            ),
            forRegionID: "region-1"
        )

        session.loadDraftForRegion("region-1")

        #expect(session.currentCanvasSourceID == "canvas-7")
        #expect(session.currentCanvasName == "Survey A")
        #expect(session.currentCanvasNotes == "tree line")
        #expect(session.currentCanvasBaseline == CanvasDraftBaseline(
            kind: .saved,
            canvasID: "canvas-7",
            info: CanvasInfo(title: "Survey A", notes: "tree line"),
            drawings: [savedDrawing]
        ))
        #expect(session.canvasState.drawings == [savedDrawing])
        #expect(session.canvasState.drawings.first?.name == "Fence line")
        #expect(session.canvasState.drawings.first?.notes == "east side")
    }

    @Test func cacheCurrentDraftPersistsSessionStateForLoadedRegion() {
        let session = DrawingCanvasSessionState()
        session.loadedCanvasRegionID = "region-2"
        session.currentCanvasSourceID = "canvas-2"
        session.currentCanvasName = "Inspection"
        session.currentCanvasNotes = "ridge notes"
        session.canvasState.setTool(.line)
        session.canvasState.startStroke(point: GeoPoint(latitude: -35.0, longitude: 149.0))
        session.canvasState.appendPoint(GeoPoint(latitude: -35.001, longitude: 149.001))
        session.canvasState.finishStroke()

        session.cacheCurrentDraft()
        let restored = try! #require(session.draft(forRegionID: "region-2"))

        #expect(restored.sourceCanvasID == "canvas-2")
        #expect(restored.name == "Inspection")
        #expect(restored.notes == "ridge notes")
        #expect(restored.baseline == .empty)
        #expect(restored.drawings.count == 1)

        session.clearActiveCanvas(resetHistory: true)

        #expect(session.currentCanvasSourceID == nil)
        #expect(session.currentCanvasName == nil)
        #expect(session.currentCanvasNotes == "")
        #expect(session.currentCanvasBaseline == .empty)
    }

    @Test func currentCanvasNameBlankValueNormalizesToNil() {
        let session = DrawingCanvasSessionState()

        session.currentCanvasNotes = "draft notes"
        session.currentCanvasName = "   "

        #expect(session.currentCanvasName == nil)
        #expect(session.currentCanvasNotes == "draft notes")
    }

    @Test func replaceCanvasSourceIDUpdatesActiveCanvasAndDraftReferences() {
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = "local-1"
        session.currentCanvasBaseline = CanvasDraftBaseline(
            kind: .saved,
            canvasID: "local-1",
            info: CanvasInfo(title: "Canvas", notes: ""),
            drawings: []
        )
        session.setDraft(
            CanvasDraft(
                sourceCanvasID: "local-1",
                baseline: CanvasDraftBaseline(
                    kind: .saved,
                    canvasID: "local-1",
                    info: CanvasInfo(title: "Canvas", notes: ""),
                    drawings: []
                )
            ),
            forRegionID: "region-a"
        )
        session.setDraft(
            CanvasDraft(
                sourceCanvasID: "other"
            ),
            forRegionID: "region-b"
        )

        session.replaceCanvasSourceID(oldCanvasID: "local-1", newCanvasID: "server-1")

        #expect(session.currentCanvasSourceID == "server-1")
        #expect(session.currentCanvasBaseline == CanvasDraftBaseline(
            kind: .saved,
            canvasID: "server-1",
            info: CanvasInfo(title: "Canvas", notes: ""),
            drawings: []
        ))
        #expect(session.draft(forRegionID: "region-a")?.sourceCanvasID == "server-1")
        #expect(session.draft(forRegionID: "region-a")?.baseline == CanvasDraftBaseline(
            kind: .saved,
            canvasID: "server-1",
            info: CanvasInfo(title: "Canvas", notes: ""),
            drawings: []
        ))
        #expect(session.draft(forRegionID: "region-b")?.sourceCanvasID == "other")
    }

    @Test func resolveCanvasRegionIDUsesOfflineSourceAlias() {
        let onlineTarget = SelectedMapTarget.online(SelectedOnlineMapTarget(regionID: "region-1")!)
        let offlineTarget = SelectedMapTarget.offline(SelectedOfflineMapTarget(offlineRegionID: "pack-1", sourceRegionID: "region-2")!)

        #expect(resolveCanvasRegionID(selectedTarget: onlineTarget, onlineRegionID: "region-1") == "region-1")
        #expect(
            resolveCanvasRegionID(
                selectedTarget: offlineTarget,
                offlineMetadata: OfflineRegionMetadata(sourceRegionID: "region-2"),
                onlineRegionID: "ignored"
            ) == "region-2"
        )
    }
}
