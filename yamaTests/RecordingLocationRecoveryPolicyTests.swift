import CoreLocation
import Testing
@testable import yama

struct RecordingLocationRecoveryPolicyTests {
    @Test func activeRouteConfigurationDisablesAutomaticPausing() {
        let configuration = RecordingLocationManagerConfiguration.activeRouteRecording

        #expect(configuration.activityType == .fitness)
        #expect(configuration.pausesLocationUpdatesAutomatically == false)
        #expect(configuration.allowsBackgroundLocationUpdates)
        #expect(configuration.showsBackgroundLocationIndicator)
        #expect(RecordingLocationManagerConfiguration.inactive.allowsBackgroundLocationUpdates == false)
    }

    @Test func doesNotRestartBeforeCallbackSilenceThreshold() {
        let decision = RecordingLocationRecoveryPolicy.resolve(
            isRecording: true,
            hasSubscription: true,
            lastCallbackElapsedRealtimeMilliseconds: 1_000,
            nowElapsedRealtimeMilliseconds: 30_999,
            consecutiveRestartCount: 0,
            nextRestartAllowedElapsedRealtimeMilliseconds: 0
        )

        #expect(decision == .none)
    }

    @Test func restartsAtThresholdWithBoundedBackoff() {
        let first = RecordingLocationRecoveryPolicy.resolve(
            isRecording: true,
            hasSubscription: true,
            lastCallbackElapsedRealtimeMilliseconds: 1_000,
            nowElapsedRealtimeMilliseconds: 31_000,
            consecutiveRestartCount: 0,
            nextRestartAllowedElapsedRealtimeMilliseconds: 0
        )
        let second = RecordingLocationRecoveryPolicy.restartBackoffMilliseconds(for: 2)
        let capped = RecordingLocationRecoveryPolicy.restartBackoffMilliseconds(for: 3)

        #expect(first == .restart(nextRestartAllowedElapsedRealtimeMilliseconds: 61_000))
        #expect(second == 60_000)
        #expect(capped == 120_000)
    }
}
