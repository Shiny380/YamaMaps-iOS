import Testing
@testable import yama

@MainActor
struct RecordingEntryServiceTests {
    @Test func entryGuardRequiresActiveRegion() {
        #expect(resolveRecordingEntryGuard(hasActiveRegion: false, hasRecordingDraft: false) == .noActiveRegion)
    }

    @Test func entryGuardAllowsExistingDraft() {
        #expect(resolveRecordingEntryGuard(hasActiveRegion: true, hasRecordingDraft: true) == .allowExistingDraft)
    }

    @Test func entryGuardAllowsNewDraftWithoutLocationCheck() {
        #expect(resolveRecordingEntryGuard(hasActiveRegion: true, hasRecordingDraft: false) == .allowNewDraft)
    }

    @Test func beginEntryBlocksWhenNoActiveRegion() async {
        let result = await RecordingEntryService().beginRouteRecordingForActiveRegion(
            hasActiveRegion: false,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .authorizedWhenInUse)
        )

        #expect(result == .blockedNoActiveRegion)
    }

    @Test func beginEntryAllowsExistingDraftWithoutLocationPermission() async {
        let snapshot = RecordingSessionSnapshot(
            status: .paused,
            points: [RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1)]
        )
        let result = await RecordingEntryService().beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: snapshot,
            locationState: MapLocationState(permission: .denied)
        )

        #expect(result == .enterRecordSession)
    }

    @Test func beginEntryRequestsPermissionForNewDraftWithoutLocationPermission() async {
        let result = await RecordingEntryService().beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .denied)
        )

        #expect(result == .requestLocationPermission)
    }

    @Test func beginEntryAllowsNewDraftWithoutCurrentLocation() async {
        let result = await RecordingEntryService().beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .authorizedWhenInUse)
        )

        #expect(result == .enterRecordSession)
    }
}
