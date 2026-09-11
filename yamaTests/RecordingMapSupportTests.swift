import Foundation
import Testing
@testable import yama

struct RecordingMapSupportTests {
    @Test func displayedSavedRecordingSyncActionClearsUpdatesAndLoadsAsNeeded() {
        let payload = RouteDisplayPayload(
            recordingID: "route-1",
            regionID: "region-1",
            name: "Morning Route",
            pointCount: 2,
            startTrackingAfterDisplay: false
        )
        let current = DisplayedSavedRecording(
            recording: savedRecording(id: "route-1", regionID: "region-1", backingFileURL: URL(fileURLWithPath: "/tmp/route-1.gpx")),
            payload: RouteDisplayPayload(
                recordingID: "route-1",
                regionID: "region-1",
                name: "Old Name",
                pointCount: 2,
                startTrackingAfterDisplay: false
            ),
            recordedDurationMilliseconds: 120_000,
            stats: RecordedRouteStats(totalDistanceMeters: 1000, totalAscentMeters: 50, totalDescentMeters: 40, averagePaceMillisecondsPerKilometer: 300_000),
            points: samplePoints()
        )

        #expect(resolveDisplayedSavedRecordingSyncAction(routeDisplay: nil, currentDisplayedSavedRecording: current) == .clear)
        #expect(resolveDisplayedSavedRecordingSyncAction(routeDisplay: payload, currentDisplayedSavedRecording: nil) == .load(payload))
        #expect(resolveDisplayedSavedRecordingSyncAction(routeDisplay: payload, currentDisplayedSavedRecording: current) == .updateCurrent(payload))
        #expect(resolveDisplayedSavedRecordingSyncAction(routeDisplay: current.payload, currentDisplayedSavedRecording: current) == .keepCurrent)
    }

    @Test func updatingTransientDisplayedRecordingKeepsTransientState() {
        let current = DisplayedSavedRecording(
            recording: savedRecording(id: "cloud-1", regionID: "region-1", backingFileURL: URL(fileURLWithPath: "/tmp/cloud-1.gpx")),
            payload: RouteDisplayPayload(recordingID: "cloud-1", regionID: "region-1", name: "Cloud route", pointCount: 2),
            recordedDurationMilliseconds: nil,
            stats: RecordedRouteStats(totalDistanceMeters: 1000, totalAscentMeters: 0, totalDescentMeters: 0, averagePaceMillisecondsPerKilometer: nil),
            points: samplePoints(),
            isTransient: true
        )

        let updated = updateDisplayedSavedRecording(
            current,
            payload: RouteDisplayPayload(recordingID: "cloud-1", regionID: "region-1", name: "Cloud route", pointCount: 2)
        )

        #expect(updated.isTransient)
    }

    @Test func resolveRecordingResolvedMapOpenActionExtractsRecordingAndImportedGPX() {
        let route = RouteDisplayPayload(recordingID: "route-1", regionID: "region-1", name: "Morning", pointCount: 2)
        let libraryAction = resolveRecordingResolvedMapOpenAction(
            .openRecording(LibraryRecordingOpenPayload(requestToken: 1, route: route))
        )
        let importedAction = resolveRecordingResolvedMapOpenAction(.openImportedGPX(route))

        #expect(libraryAction == .open(route))
        #expect(importedAction == .open(route))
        #expect(resolveRecordingResolvedMapOpenAction(nil) == nil)
    }

    @Test func loadDisplayedSavedRecordingFallsBackToAllUserRecordings() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = RecordingGPXRepository(filesDirectoryURL: root)
        let route = RecordedRoute(
            name: "Morning Route",
            exportedAtEpochMilliseconds: 1_700_000_000_000,
            recordedDurationMilliseconds: 120_000,
            points: samplePoints(),
            regionMetadata: RecordingRegionMetadata(
                regionID: "region-1",
                regionName: "Region One",
                regionSlug: "region_one",
                source: "online",
                mapOpenKey: "online:region-1",
                bounds: RecordingRegionBounds(north: 1, east: 1, south: 0, west: 0)
            ),
            notes: "Steady climb"
        )
        let savedURL = try repository.saveRoute(
            userID: "user-1",
            route: route,
            requestedFileName: "morning-route"
        )
        let payload = RouteDisplayPayload(
            recordingID: savedURL.deletingPathExtension().lastPathComponent,
            regionID: "region-1",
            name: "Morning Route",
            pointCount: 2,
            startTrackingAfterDisplay: true
        )

        let displayed = try #require(
            loadDisplayedSavedRecording(
                repository: repository,
                userID: "user-1",
                routeDisplay: payload,
                regionScopedRecordings: []
            )
        )

        #expect(displayed.recording.id == savedURL.deletingPathExtension().lastPathComponent)
        #expect(displayed.payload.startTrackingAfterDisplay)
        #expect(displayed.payload.pointCount == 2)
        #expect(displayed.points == samplePoints())
        #expect(displayed.recording.notes == "Steady climb")
    }

    private func samplePoints() -> [RecordedTrackPoint] {
        [
            RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1_000, elevationMeters: 100),
            RecordedTrackPoint(latitude: 0.01, longitude: 0.01, timeEpochMilliseconds: 61_000, elevationMeters: 120)
        ]
    }

    private func savedRecording(id: String, regionID: String, backingFileURL: URL) -> SavedRouteRecording {
        SavedRouteRecording(
            id: id,
            name: "Route",
            savedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            backingFileURL: backingFileURL,
            regionMetadata: RecordingRegionMetadata(
                regionID: regionID,
                regionName: "Region",
                regionSlug: "region",
                source: "online",
                mapOpenKey: "online:\(regionID)",
                bounds: RecordingRegionBounds(north: 1, east: 1, south: 0, west: 0)
            ),
            notes: ""
        )
    }
}
