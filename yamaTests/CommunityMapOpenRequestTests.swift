import Testing
@testable import yama

@MainActor
struct CommunityMapOpenRequestTests {
    @Test func communityPlanInfoAutoOpenTreatsMissingAuthorAsExternal() {
        #expect(shouldAutoOpenCommunityPlanInfo(
            notes: "Important notes",
            authorUserID: nil,
            currentUserID: "viewer"
        ))
        #expect(shouldAutoOpenCommunityPlanInfo(
            notes: "Important notes",
            authorUserID: "   ",
            currentUserID: "viewer"
        ))
        #expect(shouldAutoOpenCommunityPlanInfo(
            notes: "Important notes",
            authorUserID: "owner",
            currentUserID: "viewer"
        ))
        #expect(!shouldAutoOpenCommunityPlanInfo(
            notes: "Important notes",
            authorUserID: "owner",
            currentUserID: "owner"
        ))
        #expect(!shouldAutoOpenCommunityPlanInfo(
            notes: "   ",
            authorUserID: nil,
            currentUserID: "viewer"
        ))
        #expect(!shouldAutoOpenCommunityPlanInfo(
            notes: "Important notes",
            authorUserID: nil,
            currentUserID: nil
        ))
    }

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

    @Test func loadPublishedCanvasIntoSessionClearsLocalSourceLinkage() {
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: -37.0, longitude: 145.0)],
            color: .red,
            info: CanvasInfo(title: "POI", notes: "")
        )
        let author = GeoJSONPublishedAuthor(
            userID: "user-1",
            username: "dan",
            displayName: "Daniel",
            avatarPath: "user-1/avatar.webp"
        )
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = "canvas-1"

        loadPublishedCanvasIntoSession(
            regionID: "region-9",
            title: "Published",
            notes: "Remote",
            drawings: [drawing],
            author: author,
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
        #expect(session.currentCommunityPublishedAuthor == author)
        #expect(session.draft(forRegionID: "region-9")?.communityPublishedAuthor == author)
    }
}
