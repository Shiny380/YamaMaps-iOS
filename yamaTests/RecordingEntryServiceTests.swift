import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingEntryServiceTests {
    @Test func entryGuardRequiresActiveRegion() {
        #expect(resolveRecordingEntryGuard(hasActiveRegion: false, hasRecordingDraft: false) == .noActiveRegion)
    }

    @Test func entryGuardAllowsExistingDraftWithoutLocationCheck() {
        #expect(resolveRecordingEntryGuard(hasActiveRegion: true, hasRecordingDraft: true) == .allowExistingDraft)
    }

    @Test func entryGuardRequiresLocationCheckForNewDraft() {
        #expect(resolveRecordingEntryGuard(hasActiveRegion: true, hasRecordingDraft: false) == .requiresLocationCheck)
    }

    @Test func locationValidationContinuesWhenResolvedLocationIsInsideRegion() {
        #expect(resolveActiveRegionLocationValidationResult(hasResolvedLocation: true, isUserInsideActiveRegion: true) == .continue)
    }

    @Test func locationValidationCancelsWhenResolvedLocationIsOutsideRegion() {
        #expect(resolveActiveRegionLocationValidationResult(hasResolvedLocation: true, isUserInsideActiveRegion: false) == .cancelOutsideActiveRegion)
    }

    @Test func locationValidationShowsUnavailableWhenLocationCannotBeResolved() {
        #expect(resolveActiveRegionLocationValidationResult(hasResolvedLocation: false, isUserInsideActiveRegion: false) == .locationUnavailable)
    }

    @Test func beginEntryBlocksWhenNoActiveRegion() async {
        let resolver = FakeRecordingCurrentLocationResolver(location: nil)
        let service = RecordingEntryService(currentLocationResolver: resolver, nowUptimeSeconds: { 100 })

        let result = await service.beginRouteRecordingForActiveRegion(
            hasActiveRegion: false,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .authorizedWhenInUse),
            activeRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1)
        )

        #expect(result == .blockedNoActiveRegion)
        #expect(resolver.resolveCallCount == 0)
    }

    @Test func beginEntryAllowsExistingDraftWithoutResolver() async {
        let resolver = FakeRecordingCurrentLocationResolver(location: nil)
        let service = RecordingEntryService(currentLocationResolver: resolver, nowUptimeSeconds: { 100 })
        let snapshot = RecordingSessionSnapshot(status: .paused, points: [RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1)])

        let result = await service.beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: snapshot,
            locationState: MapLocationState(permission: .denied),
            activeRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1)
        )

        #expect(result == .enterRecordSession)
        #expect(resolver.resolveCallCount == 0)
    }

    @Test func beginEntryRequestsPermissionForNewDraftWithoutLocationPermission() async {
        let resolver = FakeRecordingCurrentLocationResolver(location: nil)
        let service = RecordingEntryService(currentLocationResolver: resolver, nowUptimeSeconds: { 100 })

        let result = await service.beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .denied),
            activeRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1)
        )

        #expect(result == .requestLocationPermission)
        #expect(resolver.resolveCallCount == 0)
    }

    @Test func beginEntryUsesFreshCurrentLocationWhenAvailable() async {
        let resolver = FakeRecordingCurrentLocationResolver(location: nil)
        let service = RecordingEntryService(currentLocationResolver: resolver, nowUptimeSeconds: { 100 })
        let currentLocation = MapCurrentLocation(
            latitude: 0,
            longitude: 0,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 95,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )

        let result = await service.beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .authorizedWhenInUse, currentLocation: currentLocation),
            activeRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1)
        )

        #expect(result == .enterRecordSession)
        #expect(resolver.resolveCallCount == 0)
    }

    @Test func beginEntryResolvesCurrentLocationAndRejectsOutsideRegion() async {
        let resolver = FakeRecordingCurrentLocationResolver(location: MapCurrentLocation(
            latitude: 5,
            longitude: 5,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 95,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        ))
        let service = RecordingEntryService(currentLocationResolver: resolver, nowUptimeSeconds: { 100 })

        let result = await service.beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .authorizedWhenInUse),
            activeRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1)
        )

        #expect(result == .notifyOutsideRegion)
        #expect(resolver.resolveCallCount == 1)
    }

    @Test func beginEntryResolvesCurrentLocationAndHandlesUnavailableFix() async {
        let resolver = FakeRecordingCurrentLocationResolver(location: nil)
        let service = RecordingEntryService(currentLocationResolver: resolver, nowUptimeSeconds: { 100 })

        let result = await service.beginRouteRecordingForActiveRegion(
            hasActiveRegion: true,
            sessionSnapshot: RecordingSessionSnapshot(),
            locationState: MapLocationState(permission: .authorizedWhenInUse),
            activeRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1)
        )

        #expect(result == .notifyLocationUnavailable)
        #expect(resolver.resolveCallCount == 1)
    }
}

@MainActor
private final class FakeRecordingCurrentLocationResolver: RecordingCurrentLocationResolving {
    let location: MapCurrentLocation?
    var resolveCallCount = 0

    init(location: MapCurrentLocation?) {
        self.location = location
    }

    func resolveCurrentLocation() async throws -> MapCurrentLocation? {
        resolveCallCount += 1
        return location
    }
}
