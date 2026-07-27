import Testing
@testable import yama

@MainActor
struct MapScreenCanvasEffectsTests {
    @Test func targetChangeStopsTrackingBeforeRestoration() {
        var events: [MapScreenCanvasEffectStep] = []

        performMapScreenCanvasEffect(
            trigger: .targetChange,
            stopLineTracking: { events.append(.stopLineTracking) },
            syncCanvasInfoEditorRestoration: { events.append(.syncCanvasInfoEditorRestoration) },
            syncDrawingStatsRestoration: { events.append(.syncDrawingStatsRestoration) }
        )

        #expect(events == [.stopLineTracking, .syncCanvasInfoEditorRestoration, .syncDrawingStatsRestoration])
    }

    @Test func regionNavigationChangeStopsTrackingBeforeRestoration() {
        var events: [MapScreenCanvasEffectStep] = []

        performMapScreenCanvasEffect(
            trigger: .regionNavigationChange,
            stopLineTracking: { events.append(.stopLineTracking) },
            syncCanvasInfoEditorRestoration: { events.append(.syncCanvasInfoEditorRestoration) },
            syncDrawingStatsRestoration: { events.append(.syncDrawingStatsRestoration) }
        )

        #expect(events == [.stopLineTracking, .syncCanvasInfoEditorRestoration, .syncDrawingStatsRestoration])
    }

    @Test func activityChangeRestoresWithoutStoppingTracking() {
        var events: [MapScreenCanvasEffectStep] = []

        performMapScreenCanvasEffect(
            trigger: .activityChange,
            stopLineTracking: { events.append(.stopLineTracking) },
            syncCanvasInfoEditorRestoration: { events.append(.syncCanvasInfoEditorRestoration) },
            syncDrawingStatsRestoration: { events.append(.syncDrawingStatsRestoration) }
        )

        #expect(events == [.syncCanvasInfoEditorRestoration, .syncDrawingStatsRestoration])
    }

    @Test func regionOpenResetClearsTrackedLineBeforeDismissingCanvasUi() {
        let drawingCanvasSession = DrawingCanvasSessionState()
        drawingCanvasSession.loadedCanvasRegionID = "region-1"
        drawingCanvasSession.setDraft(CanvasDraft(info: CanvasInfo(title: "Draft", notes: "Notes")), forRegionID: "region-1")

        var events: [String] = []
        var pendingDiscardedRegionID: String?
        var skipDraftRestore = false

        resetDrawingSessionForRegionOpen(
            drawingCanvasSession: drawingCanvasSession,
            clearTrackedLine: { events.append("clearTrackedLine") },
            discardCurrentDraft: true,
            uiDrawingCanvasVisible: false,
            setActivityState: { _ in events.append("setActivityState") },
            setDrawingCanvasVisible: { _ in events.append("setDrawingCanvasVisible") },
            setPendingDiscardedCanvasRegionID: {
                pendingDiscardedRegionID = $0
                events.append("setPendingDiscardedCanvasRegionID")
            },
            dismissPresentedCanvasUI: { events.append("dismissPresentedCanvasUI") },
            setSkipDraftRestoreForNextRegionLoad: {
                skipDraftRestore = $0
                events.append("setSkipDraftRestoreForNextRegionLoad")
            }
        )

        #expect(pendingDiscardedRegionID == "region-1")
        #expect(skipDraftRestore)
        #expect(events.first == "setPendingDiscardedCanvasRegionID")
        #expect(events.contains("clearTrackedLine"))
        #expect(events.contains("dismissPresentedCanvasUI"))
        #expect(events.firstIndex(of: "clearTrackedLine")! < events.firstIndex(of: "dismissPresentedCanvasUI")!)
    }

    @Test func drawingActivityCleanupClosesLayersBeforeCachingDraft() {
        var events: [String] = []

        handleDrawingActivityCleanup(
            activityState: .record,
            cacheCurrentDraft: { events.append("cacheCurrentDraft") },
            drawingCanvasState: DrawingCanvasState(),
            closeLayersSheet: { events.append("closeLayersSheet") }
        )

        #expect(events == ["closeLayersSheet", "cacheCurrentDraft"])
    }
}
