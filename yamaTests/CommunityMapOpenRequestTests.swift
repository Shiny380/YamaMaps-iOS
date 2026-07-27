import Testing
@testable import yama

@MainActor
struct CommunityMapOpenRequestTests {
    @Test func resolvePendingCommunityMapOpenActionWaitsForTargetRegion() throws {
        let request = PendingCommunityMapOpenRequest(
            requestToken: 1,
            regionID: "region-2",
            title: "Published",
            notes: "Notes",
            drawings: []
        )

        #expect(resolvePendingCommunityMapOpenAction(request: request, activeCanvasRegionID: "region-1") == nil)
        let resolved = try #require(resolvePendingCommunityMapOpenAction(request: request, activeCanvasRegionID: "region-2"))
        #expect(resolved.requestToken == 1)
        #expect(resolved.regionID == "region-2")
    }

    @Test func applyPublishedCanvasOpenPresentationShowsCanvasInDefaultMode() {
        var events: [String] = []

        applyPublishedCanvasOpenPresentation(
            setDrawingCanvasVisible: { isVisible in events.append("visible:\(isVisible)") },
            setActivityState: { state in events.append("state:\(state.rawValue)") }
        )

        #expect(events == ["visible:true", "state:default"])
    }

    @Test func loadPublishedCanvasIntoSessionClearsLocalSourceLinkage() {
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: -37.0, longitude: 145.0)],
            color: .red,
            info: CanvasInfo(title: "POI", notes: "")
        )
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = "canvas-1"

        loadPublishedCanvasIntoSession(
            regionID: "region-9",
            title: "Published",
            notes: "Remote",
            drawings: [drawing],
            drawingCanvasSession: session
        )

        #expect(session.loadedCanvasRegionID == "region-9")
        #expect(session.currentCanvasSourceID == nil)
        #expect(session.currentCanvasName == "Published")
        #expect(session.currentCanvasNotes == "Remote")
        #expect(session.canvasState.snapshotDrawings().count == 1)
        #expect(session.draft(forRegionID: "region-9")?.sourceCanvasID == nil)
        #expect(session.currentCanvasBaseline.kind == .published)
        #expect(session.currentCanvasBaseline.canvasID == nil)
        #expect(session.currentCanvasBaseline.drawings.count == 1)
    }
}
