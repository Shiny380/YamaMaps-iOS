import Foundation
import Testing
@testable import yama

@MainActor
struct MapTrackingResetPolicyTests {
    @Test func passiveOutsideRegionResetMatchesAndroidDecisionTree() {
        let firstViolation = MapTrackingResetPolicy.resolvePassiveTrackingUpdateDecision(
            isTrackingActive: true,
            isUserInsideActiveRegion: false,
            hasShownOutsideRegionNotice: false
        )
        let repeatedViolation = MapTrackingResetPolicy.resolvePassiveTrackingUpdateDecision(
            isTrackingActive: true,
            isUserInsideActiveRegion: false,
            hasShownOutsideRegionNotice: true
        )
        let insideRegion = MapTrackingResetPolicy.resolvePassiveTrackingUpdateDecision(
            isTrackingActive: true,
            isUserInsideActiveRegion: true,
            hasShownOutsideRegionNotice: false
        )
        let notTracking = MapTrackingResetPolicy.resolvePassiveTrackingUpdateDecision(
            isTrackingActive: false,
            isUserInsideActiveRegion: false,
            hasShownOutsideRegionNotice: false
        )

        #expect(firstViolation == MapPassiveTrackingUpdateDecision(shouldResetTracking: true, shouldNotifyOutsideRegion: true))
        #expect(repeatedViolation == MapPassiveTrackingUpdateDecision(shouldResetTracking: false, shouldNotifyOutsideRegion: false))
        #expect(insideRegion == MapPassiveTrackingUpdateDecision(shouldResetTracking: false, shouldNotifyOutsideRegion: false))
        #expect(notTracking == MapPassiveTrackingUpdateDecision(shouldResetTracking: false, shouldNotifyOutsideRegion: false))
    }

    @Test func passiveFailureResetMatchesAndroidDecisionTree() {
        let activeFirstFailure = MapTrackingResetPolicy.resolvePassiveLocationFailureDecision(
            isTrackingActive: true,
            hasShownUnavailableNotice: false
        )
        let activeRepeatedFailure = MapTrackingResetPolicy.resolvePassiveLocationFailureDecision(
            isTrackingActive: true,
            hasShownUnavailableNotice: true
        )
        let inactiveFailure = MapTrackingResetPolicy.resolvePassiveLocationFailureDecision(
            isTrackingActive: false,
            hasShownUnavailableNotice: false
        )

        #expect(activeFirstFailure == MapPassiveLocationFailureDecision(shouldResetTracking: true, shouldNotifyUnavailable: true))
        #expect(activeRepeatedFailure == MapPassiveLocationFailureDecision(shouldResetTracking: true, shouldNotifyUnavailable: false))
        #expect(inactiveFailure == MapPassiveLocationFailureDecision(shouldResetTracking: false, shouldNotifyUnavailable: false))
    }

    @Test func cameraFollowCheckUsesAndroidEpsilon() {
        let userLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100)
        )
        let matchingCamera = SavedMapCamera(
            latitude: -36.4560499,
            longitude: 148.2636788,
            zoom: 10,
            bearing: 0,
            pitch: 0
        )
        let driftedCamera = SavedMapCamera(
            latitude: -36.4560605,
            longitude: 148.2636900,
            zoom: 10,
            bearing: 0,
            pitch: 0
        )

        #expect(MapTrackingResetPolicy.isCameraTargetFollowingUser(camera: matchingCamera, userLocation: userLocation))
        #expect(MapTrackingResetPolicy.isCameraTargetFollowingUser(camera: driftedCamera, userLocation: userLocation) == false)
    }

    @Test func cameraTargetComparisonUsesSameEpsilonForProgrammaticRecenters() {
        let requestedCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 10,
            bearing: 0,
            pitch: 0
        )
        let matchingCamera = SavedMapCamera(
            latitude: -36.4560499,
            longitude: 148.2636788,
            zoom: 10,
            bearing: 8,
            pitch: 3
        )
        let driftedCamera = SavedMapCamera(
            latitude: -36.4560605,
            longitude: 148.2636900,
            zoom: 10,
            bearing: 8,
            pitch: 3
        )

        #expect(MapTrackingResetPolicy.isCameraTargetFollowingCamera(camera: matchingCamera, targetCamera: requestedCamera))
        #expect(MapTrackingResetPolicy.isCameraTargetFollowingCamera(camera: driftedCamera, targetCamera: requestedCamera) == false)
    }
}
