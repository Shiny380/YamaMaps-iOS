import Testing
@testable import yama

@MainActor
struct MapSceneOpenRequestsTests {
    @Test func resolvesLibraryCanvasWhenRegionMatches() throws {
        let payload = LibraryCanvasOpenPayload(
            requestToken: 1,
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Canvas One"
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))

        let resolved = resolveMapSceneOpenAction(
            libraryRequest: .canvas(payload),
            externalRequest: nil,
            selectedTarget: .online(target)
        )

        #expect(resolved == .openCanvas(payload))
    }

    @Test func resolvesExternalGpxWhenRegionMatches() throws {
        let payload = RouteDisplayPayload(
            recordingID: "rec-1",
            regionID: "region-1",
            name: "Imported GPX",
            pointCount: 9
        )
        let target = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-1",
            sourceRegionID: "region-1"
        ))

        let resolved = resolveMapSceneOpenAction(
            libraryRequest: nil,
            externalRequest: .gpx(payload),
            selectedTarget: .offline(target)
        )

        #expect(resolved == .openImportedGPX(payload))
    }
}
