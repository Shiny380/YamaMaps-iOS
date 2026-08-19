import Foundation
import Testing
@testable import yama

struct MapLocationButtonPolicyTests {
    @Test func requestsPermissionWhenAuthorizationIsUndetermined() {
        let action = MapLocationButtonPolicy.resolveAction(
            locationState: MapLocationState(permission: .notDetermined),
            nowUptimeSeconds: 100,
            activeRegionBounds: nil
        )

        #expect(action == .requestPermission)
    }

    @Test func opensSettingsWhenPermissionIsDenied() {
        let action = MapLocationButtonPolicy.resolveAction(
            locationState: MapLocationState(permission: .denied),
            nowUptimeSeconds: 100,
            activeRegionBounds: nil
        )

        #expect(action == .openSettings)
    }

    @Test func resolvesCurrentLocationWhenFixIsMissingOrStale() {
        let staleLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )

        let missingAction = MapLocationButtonPolicy.resolveAction(
            locationState: MapLocationState(permission: .authorizedWhenInUse),
            nowUptimeSeconds: 100,
            activeRegionBounds: nil
        )
        let staleAction = MapLocationButtonPolicy.resolveAction(
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: staleLocation
            ),
            nowUptimeSeconds: 26,
            activeRegionBounds: nil
        )

        #expect(missingAction == .resolveCurrentLocation)
        #expect(staleAction == .resolveCurrentLocation)
    }

    @Test func notifiesOutsideRegionWhenFreshFixIsOutOfBounds() {
        let location = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )

        let action = MapLocationButtonPolicy.resolveAction(
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: location,
                followMode: .tracking
            ),
            nowUptimeSeconds: 20,
            activeRegionBounds: RegionBounds(
                north: -36.40,
                east: 148.30,
                south: -36.45,
                west: 148.27
            )
        )

        #expect(action == .notifyOutsideRegion)
    }

    @Test func cyclesFollowModeWhenFreshFixIsInsideBounds() {
        let location = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )

        let action = MapLocationButtonPolicy.resolveAction(
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: location,
                followMode: .none
            ),
            nowUptimeSeconds: 20,
            activeRegionBounds: RegionBounds(
                north: -36.45,
                east: 148.27,
                south: -36.47,
                west: 148.25
            )
        )

        #expect(action == .cycleFollowMode)
    }

    @Test func activeRegionCheckAllowsNilBoundsAndInclusiveEdges() {
        let edgeLocation = MapCurrentLocation(
            latitude: -36.45,
            longitude: 148.27,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )

        #expect(MapLocationButtonPolicy.isInsideActiveRegion(currentLocation: edgeLocation, activeRegionBounds: nil))
        #expect(
            MapLocationButtonPolicy.isInsideActiveRegion(
                currentLocation: edgeLocation,
                activeRegionBounds: RegionBounds(
                    north: -36.45,
                    east: 148.27,
                    south: -36.47,
                    west: 148.25
                )
            )
        )
    }
}
