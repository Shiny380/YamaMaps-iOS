import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingImportFlowTests {
    @Test func importGPXRecordingReturnsAndroidStylePickerOutcomeWithoutRouteAction() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = RecordingGPXRepository(filesDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("picked-track.gpx")
        try writeExternalGPXSource(to: sourceURL, regionID: "region-1", repository: repository)

        let outcome = try importGPXRecording(
            sourceURL: sourceURL,
            currentUserID: "user-1",
            activeRegionID: "region-1",
            rootAvailableRegion: nil,
            repository: repository
        )

        #expect(outcome.importedRecording.name == "Picked Track")
        #expect(outcome.loadedRoute.name == "Picked Track")
        #expect(outcome.refreshedSavedRecordings?.count == 1)
        #expect(outcome.successMessage(activeRegionID: "region-1") == "Imported Picked Track."
        )
    }

    @Test func importExternalGPXRecordingSavesBeforeShowingUnavailableRegionFollowup() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = RecordingGPXRepository(filesDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("picked-track.gpx")
        try writeExternalGPXSource(to: sourceURL, regionID: "region-2", repository: repository)

        let outcome = try importExternalGPXRecording(
            sourceURL: sourceURL,
            currentUserID: "user-1",
            activeRegionID: "region-1",
            selectedTarget: .online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))),
            rootAvailableRegion: nil,
            offlineRegions: [],
            repository: repository,
            onOpenRegionByID: { _ in .unresolved }
        )

        let savedRecordings = repository.listAllSavedRecordings(forUserID: "user-1")
        #expect(savedRecordings.count == 1)
        #expect(savedRecordings[0].name == "Picked Track")
        #expect(outcome.importedRecording == savedRecordings[0])
        #expect(outcome.loadedRoute.name == "Picked Track")
        #expect(outcome.routeStats.totalDistanceMeters > 0)
        #expect(outcome.refreshedSavedRecordings == nil)
        #expect(outcome.successMessage(activeRegionID: "region-1") == "Imported Picked Track into region region-2.")
        #expect(outcome.action == .showError("Imported GPX region not available in app."))
    }

    @Test func importExternalGPXRecordingRefreshesSavedRecordingsForActiveRegion() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = RecordingGPXRepository(filesDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("picked-track.gpx")
        try writeExternalGPXSource(to: sourceURL, regionID: "region-1", repository: repository)

        let outcome = try importExternalGPXRecording(
            sourceURL: sourceURL,
            currentUserID: "user-1",
            activeRegionID: "region-1",
            selectedTarget: .online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))),
            rootAvailableRegion: nil,
            offlineRegions: [],
            repository: repository,
            onOpenRegionByID: { _ in .online }
        )

        #expect(outcome.refreshedSavedRecordings?.count == 1)
        #expect(outcome.refreshedSavedRecordings?.first?.id == outcome.importedRecording.id)
    }

    @Test func resolveExternalGPXImportActionShowsRouteNowWhenAlreadyInTargetOnlineRegion() throws {
        let savedRecording = sampleSavedRecording(regionID: "region-1")
        let loadedRoute = sampleRoute(regionID: "region-1")

        let action = resolveExternalGPXImportAction(
            savedRecording: savedRecording,
            loadedRoute: loadedRoute,
            selectedTarget: .online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))),
            openResult: .online,
            offlineRegions: []
        )

        guard case let .showNow(displayed) = action else {
            Issue.record("Expected showNow action")
            return
        }
        #expect(displayed.recording.id == savedRecording.id)
        #expect(displayed.payload == RouteDisplayPayload(
            recordingID: savedRecording.id,
            regionID: "region-1",
            name: loadedRoute.name,
            pointCount: loadedRoute.points.count,
            startTrackingAfterDisplay: false
        ))
    }

    @Test func resolveExternalGPXImportActionQueuesPendingOfflineRouteWhenOfflinePackChanges() throws {
        let savedRecording = sampleSavedRecording(regionID: "region-2")
        let loadedRoute = sampleRoute(regionID: "region-2")
        let currentOfflineTarget = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-1",
            sourceRegionID: "region-1"
        ))
        let offlineRegion = OfflineRegionListItem(
            id: "pack-2",
            userLabel: "Pack 2",
            bounds: RegionBounds(north: -36.9, east: 145.2, south: -37.2, west: 144.9),
            sourceRegionID: "region-2"
        )

        let action = resolveExternalGPXImportAction(
            savedRecording: savedRecording,
            loadedRoute: loadedRoute,
            selectedTarget: .offline(currentOfflineTarget),
            openResult: .offline,
            offlineRegions: [offlineRegion]
        )

        #expect(action == .queuePending(
            .awaitOfflineRegion(
                payload: RouteDisplayPayload(
                    recordingID: savedRecording.id,
                    regionID: "region-2",
                    name: loadedRoute.name,
                    pointCount: loadedRoute.points.count,
                    startTrackingAfterDisplay: false
                ),
                originOfflineRegionID: "pack-1",
                targetOfflineRegionID: "pack-2"
            )
        ))
    }
}

private func writeExternalGPXSource(
    to sourceURL: URL,
    regionID: String,
    repository: RecordingGPXRepository
) throws {
    let route = sampleRoute(regionID: regionID)
    let stagingRepository = RecordingGPXRepository(filesDirectoryURL: sourceURL.deletingLastPathComponent())
    let stagedURL = try stagingRepository.saveRoute(
        userID: "staging-user",
        route: route,
        requestedFileName: "Picked Track.gpx"
    )
    let data = try Data(contentsOf: stagedURL)
    try FileManager.default.createDirectory(at: sourceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: sourceURL)
    _ = repository
}

private func sampleSavedRecording(regionID: String) -> SavedRouteRecording {
    SavedRouteRecording(
        id: "recording-1",
        name: "Picked Track",
        savedAtEpochMilliseconds: 1_700_000_000_000,
        updatedAtEpochMilliseconds: 1_700_000_000_000,
        backingFileURL: URL(fileURLWithPath: "/tmp/recording-1.gpx"),
        regionMetadata: RecordingRegionMetadata(
            regionID: regionID,
            regionName: nil,
            regionSlug: nil,
            source: "external_import"
        ),
        notes: ""
    )
}

private func sampleRoute(regionID: String) -> RecordedRoute {
    RecordedRoute(
        name: "Picked Track",
        exportedAtEpochMilliseconds: 1_700_000_000_000,
        recordedDurationMilliseconds: 60_000,
        points: [
            RecordedTrackPoint(latitude: -37.0, longitude: 145.0, timeEpochMilliseconds: 1_700_000_000_000),
            RecordedTrackPoint(latitude: -37.01, longitude: 145.01, timeEpochMilliseconds: 1_700_000_060_000)
        ],
        regionMetadata: RecordingRegionMetadata(
            regionID: regionID,
            regionName: nil,
            regionSlug: nil,
            source: "external_import"
        ),
        notes: ""
    )
}
