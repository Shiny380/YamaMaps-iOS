import Foundation
import Testing
@testable import yama

@MainActor
struct MapFollowModeCyclePolicyTests {
    @Test func noneToTrackingRecentersOnUserAndPreservesCameraShape() {
        let currentCamera = SavedMapCamera(
            latitude: -35.0,
            longitude: 149.0,
            zoom: 12.5,
            bearing: 42,
            pitch: 33
        )
        let currentLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100)
        )

        let result = MapFollowModeCyclePolicy.resolveNextState(
            followMode: .none,
            currentCamera: currentCamera,
            currentLocation: currentLocation
        )

        #expect(result.nextFollowMode == .tracking)
        #expect(
            result.camera == SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 12.5,
                bearing: 42,
                pitch: 33
            )
        )
    }

    @Test func trackingToTrackingCompassChangesModeOnly() {
        let currentLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100)
        )

        let result = MapFollowModeCyclePolicy.resolveNextState(
            followMode: .tracking,
            currentCamera: SavedMapCamera(
                latitude: -35.0,
                longitude: 149.0,
                zoom: 12.5,
                bearing: 42,
                pitch: 33
            ),
            currentLocation: currentLocation
        )

        #expect(result.nextFollowMode == .trackingCompass)
        #expect(result.camera == nil)
    }

    @Test func trackingCompassToNoneResetsBearingAndRecenters() {
        let currentCamera = SavedMapCamera(
            latitude: -35.0,
            longitude: 149.0,
            zoom: 12.5,
            bearing: 42,
            pitch: 33
        )
        let currentLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100)
        )

        let result = MapFollowModeCyclePolicy.resolveNextState(
            followMode: .trackingCompass,
            currentCamera: currentCamera,
            currentLocation: currentLocation
        )

        #expect(result.nextFollowMode == .none)
        #expect(
            result.camera == SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 12.5,
                bearing: 0,
                pitch: 33
            )
        )
    }

    @Test func cameraAdjustmentIsOptionalWhenNoObservedCameraExists() {
        let currentLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100)
        )

        let trackingResult = MapFollowModeCyclePolicy.resolveNextState(
            followMode: .none,
            currentCamera: nil,
            currentLocation: currentLocation
        )
        let resetResult = MapFollowModeCyclePolicy.resolveNextState(
            followMode: .trackingCompass,
            currentCamera: nil,
            currentLocation: currentLocation
        )

        #expect(trackingResult.nextFollowMode == .tracking)
        #expect(trackingResult.camera == nil)
        #expect(resetResult.nextFollowMode == .none)
        #expect(resetResult.camera == nil)
    }
}
