import Testing
@testable import yama

@MainActor
struct MapSceneOpenRequestsTests {
    @Test func waitsForLibraryCanvasUntilRegionMatches() throws {
        let payload = LibraryCanvasOpenPayload(
            requestToken: 1,
            regionID: "region-2",
            canvasID: "canvas-1",
            canvasName: "Canvas One"
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))

        let resolved = resolveMapSceneOpenAction(
            libraryRequest: .canvas(payload),
            externalRequest: nil,
            selectedTarget: .online(target)
        )

        #expect(resolved == nil)
    }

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

    @Test func resolvePendingLibraryMapOpenActionWaitsForCanvasAndRecordingRegionsSeparately() {
        let canvasPayload = LibraryCanvasOpenPayload(
            requestToken: 7,
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Canvas One"
        )
        let recordingPayload = LibraryRecordingOpenPayload(
            requestToken: 9,
            route: RouteDisplayPayload(
                recordingID: "rec-9",
                regionID: "region-3",
                name: "Morning Route",
                pointCount: 12,
                startTrackingAfterDisplay: true
            )
        )

        #expect(resolvePendingLibraryMapOpenAction(
            request: .canvas(canvasPayload),
            activeCanvasRegionID: "region-2",
            activeRecordingRegionID: nil
        ) == nil)
        #expect(resolvePendingLibraryMapOpenAction(
            request: .canvas(canvasPayload),
            activeCanvasRegionID: "region-1",
            activeRecordingRegionID: nil
        ) == .openCanvas(canvasPayload))
        #expect(resolvePendingLibraryMapOpenAction(
            request: .recording(recordingPayload),
            activeCanvasRegionID: nil,
            activeRecordingRegionID: "region-2"
        ) == nil)
        #expect(resolvePendingLibraryMapOpenAction(
            request: .recording(recordingPayload),
            activeCanvasRegionID: nil,
            activeRecordingRegionID: "region-3"
        ) == .openRecording(recordingPayload))
    }

    @Test func resolvesLibraryRecordingWhenRegionMatches() throws {
        let payload = LibraryRecordingOpenPayload(
            requestToken: 2,
            route: RouteDisplayPayload(
                recordingID: "rec-2",
                regionID: "region-2",
                name: "Morning Route",
                pointCount: 12
            )
        )
        let target = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-2",
            sourceRegionID: "region-2"
        ))

        let resolved = resolveMapSceneOpenAction(
            libraryRequest: .recording(payload),
            externalRequest: nil,
            selectedTarget: .offline(target)
        )

        #expect(resolved == .openRecording(payload))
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

    @Test func resolvesImportedGeoJSONWhenRegionMatches() throws {
        let payload = ImportedGeoJSONOpenPayload(
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Imported Canvas"
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))

        let resolved = resolveMapSceneOpenAction(
            libraryRequest: nil,
            externalRequest: .geoJSON(payload),
            selectedTarget: .online(target)
        )

        #expect(resolved == .openImportedGeoJSON(payload))
    }

    @Test func cloudActivityOpenActionIsNotTreatedAsPersistedRecording() {
        let payload = CloudActivityMapOpenPayload(
            requestToken: 4,
            activityID: "activity-4",
            regionID: "region-9",
            route: RecordedRoute(
                name: "Cloud walk",
                exportedAtEpochMilliseconds: 1_000,
                recordedDurationMilliseconds: nil,
                points: []
            )
        )

        #expect(resolveRecordingResolvedMapOpenAction(.openCloudActivity(payload)) == nil)
    }

    @Test func resolveCommunityCanvasResolvedMapOpenActionMatchesCommunityCase() {
        let payload = CommunityCanvasOpenPayload(
            requestToken: 3,
            regionID: "region-9",
            title: "Published",
            notes: "Notes",
            drawings: []
        )

        #expect(resolveCommunityCanvasResolvedMapOpenAction(.openCommunityCanvas(payload)) == payload)
    }
}
