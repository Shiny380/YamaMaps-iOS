import Foundation
import Testing
@testable import yama

struct RecordingInfoEditorStateTests {
    @Test func loadedRecordingInfoStatsFromDisplayedRouteReturnsLoadedStateWhenIDsMatch() {
        let displayed = displayedSavedRecording(id: "recording-1")

        #expect(
            loadedRecordingInfoStatsFromDisplayedRoute(
                savedRecordingID: "recording-1",
                displayedSavedRoute: displayed
            ) == .loaded(
                recordedDurationMilliseconds: 120_000,
                stats: displayed.stats,
                elevationProfile: displayed.elevationProfile
            )
        )
    }

    @Test func loadedRecordingInfoStatsFromDisplayedRouteReturnsNilWhenIDsDiffer() {
        #expect(
            loadedRecordingInfoStatsFromDisplayedRoute(
                savedRecordingID: "recording-2",
                displayedSavedRoute: displayedSavedRecording(id: "recording-1")
            ) == nil
        )
    }

    @Test func loadedRecordingInfoStatsFromRouteCalculatesStatsAndProfile() {
        let route = RecordedRoute(
            name: "Morning run",
            exportedAtEpochMilliseconds: 1_710_000_500_000,
            recordedDurationMilliseconds: 300_000,
            points: routePoints,
            notes: "Steady"
        )

        #expect(
            loadedRecordingInfoStatsFromRoute(route) == .loaded(
                recordedDurationMilliseconds: 300_000,
                stats: calculateRecordedRouteStats(route),
                elevationProfile: deriveRecordedRouteElevationProfile(route.points)
            )
        )
    }

    @Test func loadRecordingInfoStatsFromRepositoryReturnsFailedWhenRouteMissing() {
        let repository = RecordingGPXRepository(filesDirectoryURL: temporaryDirectory())
        let missing = savedRecording(id: "recording-1")

        #expect(loadRecordingInfoStatsFromRepository(savedRecording: missing, repository: repository) == .failed)
    }

    @Test func recordingInfoConfirmLabelUsesCloseWhenUnchanged() {
        let editor = RecordingInfoEditorSession(savedRecording: savedRecording(id: "recording-1"))
        #expect(recordingInfoConfirmLabel(editor: editor, title: " Morning run ", notes: "Steady") == "Close")
        #expect(recordingInfoConfirmLabel(editor: editor, title: "Morning run revised", notes: "Steady") == "Apply")
    }

    @Test func openingInfoEditorForPickerSelectionUsesSelectedRecording() {
        let selected = savedRecording(id: "recording-2")

        let state = openSavedRecordingInfoEditor(
            savedRecording: selected,
            displayedSavedRoute: displayedSavedRecording(id: "recording-1")
        )

        #expect(state.editor.savedRecording == selected)
        #expect(state.title == selected.name)
        #expect(state.notes == selected.notes)
        #expect(state.statsState == .unloaded)
    }

    @Test func applyUpdatedRecordingInfoToDisplayedSavedRecordingUpdatesMatchingRoute() {
        let displayed = displayedSavedRecording(id: "recording-1")
        let updatedRecording = SavedRouteRecording(
            id: "recording-1-renamed",
            name: "Summit Push",
            savedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            backingFileURL: URL(fileURLWithPath: "/tmp/route-1-renamed.gpx"),
            regionMetadata: RecordingRegionMetadata(regionID: "region-9", regionName: "Region 9", regionSlug: "region-9", source: "online"),
            notes: "Water near creek"
        )

        let updated = applyUpdatedRecordingInfoToDisplayedSavedRecording(
            displayedSavedRoute: displayed,
            originalRecordingID: "recording-1",
            updatedRecording: updatedRecording
        )

        #expect(updated?.recording == updatedRecording)
        #expect(updated?.payload.recordingID == "recording-1-renamed")
        #expect(updated?.payload.name == "Summit Push")
    }

    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func displayedSavedRecording(id: String) -> DisplayedSavedRecording {
        let recording = savedRecording(id: id)
        return DisplayedSavedRecording(
            recording: recording,
            payload: RouteDisplayPayload(recordingID: id, regionID: "region-1", name: recording.name, pointCount: routePoints.count),
            recordedDurationMilliseconds: 120_000,
            stats: calculateRecordedRouteStats(points: routePoints, recordedDurationMilliseconds: 120_000),
            points: routePoints
        )
    }

    private func savedRecording(id: String) -> SavedRouteRecording {
        SavedRouteRecording(
            id: id,
            name: "Morning run",
            savedAtEpochMilliseconds: 1_710_000_400_000,
            updatedAtEpochMilliseconds: 1_710_000_500_000,
            backingFileURL: URL(fileURLWithPath: "/tmp/\(id).gpx"),
            regionMetadata: RecordingRegionMetadata(
                regionID: "region-1",
                regionName: "Kosciuszko",
                regionSlug: "kosciuszko",
                source: "test"
            ),
            notes: "Steady"
        )
    }

    private var routePoints: [RecordedTrackPoint] {
        [
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1_710_000_000_000, elevationMeters: 100),
            RecordedTrackPoint(latitude: -35.99101688825, longitude: 148, timeEpochMilliseconds: 1_710_000_300_000, elevationMeters: 112)
        ]
    }
}
