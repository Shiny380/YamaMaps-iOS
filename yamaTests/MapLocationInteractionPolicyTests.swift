import Foundation
import Testing
@testable import yama

struct MapLocationInteractionPolicyTests {
    @Test func buttonTapRequestsPermissionAndWaitsForResolution() {
        let result = MapLocationInteractionPolicy.resolveButtonTap(
            state: MapLocationInteractionState(
                locationState: MapLocationState(permission: .notDetermined)
            ),
            currentCamera: nil,
            nowUptimeSeconds: 100,
            activeRegionBounds: nil
        )

        #expect(result.requestsPermission)
        #expect(result.state.isAwaitingButtonResolution)
        #expect(result.state.locationState.followMode == .none)
        #expect(result.toastMessage == nil)
    }

    @Test func buttonTapOpensSettingsWhenPermissionIsDenied() {
        let result = MapLocationInteractionPolicy.resolveButtonTap(
            state: MapLocationInteractionState(
                locationState: MapLocationState(permission: .denied)
            ),
            currentCamera: nil,
            nowUptimeSeconds: 100,
            activeRegionBounds: nil
        )

        #expect(result.opensSettings)
        #expect(result.requestsPermission == false)
        #expect(result.state.isAwaitingButtonResolution == false)
    }

    @Test func authorizationGrantCompletesPendingFollowActivationWhenFreshFixExists() {
        let currentLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 40,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )
        let state = MapLocationInteractionState(
            locationState: MapLocationState(
                permission: .notDetermined,
                currentLocation: currentLocation
            ),
            isAwaitingButtonResolution: true
        )
        let currentCamera = SavedMapCamera(
            latitude: -35,
            longitude: 149,
            zoom: 11,
            bearing: 25,
            pitch: 10
        )

        let result = MapLocationInteractionPolicy.resolveAuthorizationChange(
            state: state,
            permission: .authorizedWhenInUse,
            currentCamera: currentCamera,
            nowUptimeSeconds: 50,
            activeRegionBounds: nil
        )

        #expect(result.state.isAwaitingButtonResolution == false)
        #expect(result.state.locationState.followMode == .tracking)
        #expect(
            result.camera == SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 11,
                bearing: 25,
                pitch: 10
            )
        )
    }

    @Test func locationUpdateCompletesPendingResolutionAfterFreshFixArrives() {
        let staleLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 1,
            horizontalAccuracyMeters: 5,
            sourceDescription: nil
        )
        let freshLocation = MapCurrentLocation(
            latitude: -36.4000000,
            longitude: 148.2500000,
            timestamp: Date(timeIntervalSince1970: 150),
            capturedAtUptimeSeconds: 90,
            horizontalAccuracyMeters: 4,
            sourceDescription: "Core Location"
        )
        let waitingState = MapLocationInteractionPolicy.resolveButtonTap(
            state: MapLocationInteractionState(
                locationState: MapLocationState(
                    permission: .authorizedWhenInUse,
                    currentLocation: staleLocation
                )
            ),
            currentCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 9, bearing: 42, pitch: 0),
            nowUptimeSeconds: 40,
            activeRegionBounds: nil
        ).state

        let result = MapLocationInteractionPolicy.resolveLocationUpdate(
            state: waitingState,
            location: freshLocation,
            currentCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 9, bearing: 42, pitch: 0),
            nowUptimeSeconds: 100,
            activeRegionBounds: nil
        )

        #expect(result.state.isAwaitingButtonResolution == false)
        #expect(result.state.locationState.followMode == .tracking)
        #expect(result.camera?.latitude == freshLocation.latitude)
        #expect(result.camera?.longitude == freshLocation.longitude)
    }

    @Test func cachedInRegionLocationCompletesPendingFollowWithoutFreshness() {
        let cachedLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 1,
            horizontalAccuracyMeters: 500,
            sourceDescription: "Core Location"
        )
        let result = MapLocationInteractionPolicy.resolveButtonTap(
            state: MapLocationInteractionState(
                locationState: MapLocationState(
                    permission: .authorizedWhenInUse,
                    currentLocation: cachedLocation
                )
            ),
            currentCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 9, bearing: 42, pitch: 0),
            nowUptimeSeconds: 100,
            activeRegionBounds: RegionBounds(north: -36.4, east: 148.3, south: -36.5, west: 148.2)
        )

        #expect(result.state.isAwaitingButtonResolution == false)
        #expect(result.state.locationState.followMode == .tracking)
        #expect(result.camera?.latitude == cachedLocation.latitude)
        #expect(result.camera?.longitude == cachedLocation.longitude)
    }

    @Test func cachedOutsideRegionLocationNeverMovesCamera() {
        let cachedLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 1,
            horizontalAccuracyMeters: 500,
            sourceDescription: "Core Location"
        )
        let result = MapLocationInteractionPolicy.resolveButtonTap(
            state: MapLocationInteractionState(
                locationState: MapLocationState(
                    permission: .authorizedWhenInUse,
                    currentLocation: cachedLocation
                )
            ),
            currentCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 9, bearing: 42, pitch: 0),
            nowUptimeSeconds: 100,
            activeRegionBounds: RegionBounds(north: -36.4, east: 148.3, south: -36.45, west: 148.27)
        )

        #expect(result.state.isAwaitingButtonResolution == false)
        #expect(result.state.locationState.followMode == .none)
        #expect(result.camera == nil)
        #expect(result.toastMessage == MapLocationInteractionPolicy.outsideRegionMessage)
    }

    @Test func pendingResolutionShowsOutsideRegionToastAndResetsTracking() {
        let outsideLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 20,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )
        let state = MapLocationInteractionState(
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: outsideLocation,
                followMode: .tracking
            ),
            isAwaitingButtonResolution: true
        )

        let result = MapLocationInteractionPolicy.resolveLocationUpdate(
            state: state,
            location: outsideLocation,
            currentCamera: nil,
            nowUptimeSeconds: 25,
            activeRegionBounds: RegionBounds(
                north: -36.40,
                east: 148.30,
                south: -36.45,
                west: 148.27
            )
        )

        #expect(result.state.locationState.followMode == .none)
        #expect(result.state.isAwaitingButtonResolution == false)
        #expect(result.toastMessage == MapLocationInteractionPolicy.outsideRegionMessage)
    }

    @Test func locationFailureNotifiesOnlyOnceWhileAwaitingOrTracking() {
        let waitingState = MapLocationInteractionState(
            locationState: MapLocationState(permission: .authorizedWhenInUse),
            isAwaitingButtonResolution: true
        )

        let firstResult = MapLocationInteractionPolicy.resolveLocationFailure(state: waitingState)
        let secondResult = MapLocationInteractionPolicy.resolveLocationFailure(state: firstResult.state)

        #expect(firstResult.toastMessage == MapLocationInteractionPolicy.unavailableMessage)
        #expect(firstResult.state.locationState.followMode == .none)
        #expect(firstResult.state.isAwaitingButtonResolution == false)
        #expect(secondResult.toastMessage == nil)
    }

    @Test func locationFailureKeepsTrackingWhenCachedLocationExists() {
        let cachedLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 1,
            horizontalAccuracyMeters: 500,
            sourceDescription: "Core Location"
        )
        let state = MapLocationInteractionState(
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: cachedLocation,
                followMode: .tracking
            )
        )

        let result = MapLocationInteractionPolicy.resolveLocationFailure(state: state)

        #expect(result.state.locationState.currentLocation?.latitude == cachedLocation.latitude)
        #expect(result.state.locationState.currentLocation?.longitude == cachedLocation.longitude)
        #expect(result.state.locationState.followMode == .tracking)
        #expect(result.toastMessage == nil)
    }

    @Test func locationFailureStopsTrackingWhenPermissionIsLost() {
        let cachedLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 1,
            horizontalAccuracyMeters: 500,
            sourceDescription: "Core Location"
        )
        let state = MapLocationInteractionState(
            locationState: MapLocationState(
                permission: .denied,
                currentLocation: cachedLocation,
                followMode: .tracking
            )
        )

        let result = MapLocationInteractionPolicy.resolveLocationFailure(state: state)

        #expect(result.state.locationState.followMode == .none)
        #expect(result.toastMessage == MapLocationInteractionPolicy.unavailableMessage)
    }

    @Test func trackingResetClearsCustomFollowStateWithoutToast() {
        let state = MapLocationInteractionState(
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                followMode: .trackingCompass
            ),
            isAwaitingButtonResolution: true,
            hasShownUnavailableNotice: true,
            hasShownOutsideRegionNotice: true
        )

        let result = MapLocationInteractionPolicy.resolveTrackingReset(state: state)

        #expect(result.state.locationState.followMode == .none)
        #expect(result.state.isAwaitingButtonResolution == false)
        #expect(result.state.hasShownUnavailableNotice)
        #expect(result.state.hasShownOutsideRegionNotice == false)
        #expect(result.toastMessage == nil)
    }
}
