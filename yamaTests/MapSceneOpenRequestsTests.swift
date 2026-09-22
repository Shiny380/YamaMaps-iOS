import Testing
@testable import yama

@MainActor
struct MapSceneOpenRequestsTests {
    @Test func cloudOnlyActivitySourceBuildsRestoreRow() {
        let source = CloudOnlyActivitySource(
            activity: ActivityCloudSummary(
                activityID: "activity-1",
                name: "Cloud walk",
                version: 2,
                sizeBytes: 10,
                createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-01T00:00:00Z"
            ),
            gpx: Data(),
            fallbackRegionMetadata: RecordingRegionMetadata(
                regionID: "region-1",
                regionName: "Region One",
                regionSlug: nil,
                source: "cloud"
            )
        )

        #expect(source.cloudOnlyRow.activity == source.activity)
        #expect(source.cloudOnlyRow.inferredRegionID == "region-1")
        #expect(source.cloudOnlyRow.regionDisplayLabel == "Region One")
    }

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

    @Test func cloudOnlyPlanOpenRetainsCloudSourceInDraft() {
        let summary = GeoJSONPrivateDocumentListItem(
            documentID: "cloud-plan",
            name: "Cloud plan",
            version: 3,
            sizeBytes: 4_096,
            publishedSlug: nil
        )
        let payload = CloudOnlyPlanMapOpenPayload(
            requestToken: 5,
            regionID: "region-9",
            summary: summary,
            title: "Cloud plan",
            notes: "Notes",
            drawings: []
        )
        let session = DrawingCanvasSessionState()

        loadCloudOnlyPlanIntoSession(payload: payload, drawingCanvasSession: session)

        #expect(session.currentCanvasSourceID == nil)
        #expect(session.currentCloudOnlyPlanSource?.summary == summary)
        #expect(session.draft(forRegionID: "region-9")?.cloudOnlyPlanSource?.summary == summary)
    }

    @Test func cloudActivityOpenActionIsNotTreatedAsPersistedRecording() {
        let payload = CloudActivityMapOpenPayload(
            requestToken: 4,
            regionID: "region-9",
            source: CloudOnlyActivitySource(
                activity: ActivityCloudSummary(
                    activityID: "activity-4",
                    name: "Cloud walk",
                    version: 1,
                    sizeBytes: 1,
                    createdAt: "2026-01-01T00:00:00Z",
                    updatedAt: "2026-01-01T00:00:00Z"
                ),
                gpx: Data(),
                fallbackRegionMetadata: nil
            ),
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
