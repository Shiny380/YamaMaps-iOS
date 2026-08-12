import Foundation

enum RecordingLocationRecoveryDecision: Equatable, Sendable {
    case none
    case restart(nextRestartAllowedElapsedRealtimeMilliseconds: Int64)
}

enum RecordingLocationRecoveryPolicy {
    static let callbackStallThresholdMilliseconds: Int64 = 30_000
    static let initialRestartBackoffMilliseconds: Int64 = 30_000
    static let secondRestartBackoffMilliseconds: Int64 = 60_000
    static let maximumRestartBackoffMilliseconds: Int64 = 120_000

    static func resolve(
        isRecording: Bool,
        hasSubscription: Bool,
        lastCallbackElapsedRealtimeMilliseconds: Int64?,
        nowElapsedRealtimeMilliseconds: Int64,
        consecutiveRestartCount: Int,
        nextRestartAllowedElapsedRealtimeMilliseconds: Int64
    ) -> RecordingLocationRecoveryDecision {
        guard isRecording,
              hasSubscription,
              let lastCallbackElapsedRealtimeMilliseconds,
              nowElapsedRealtimeMilliseconds - lastCallbackElapsedRealtimeMilliseconds >= callbackStallThresholdMilliseconds,
              nowElapsedRealtimeMilliseconds >= nextRestartAllowedElapsedRealtimeMilliseconds else {
            return .none
        }

        let nextRestartCount = consecutiveRestartCount + 1
        return .restart(
            nextRestartAllowedElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds +
                restartBackoffMilliseconds(for: nextRestartCount)
        )
    }

    static func restartBackoffMilliseconds(for restartCount: Int) -> Int64 {
        switch restartCount {
        case 1:
            initialRestartBackoffMilliseconds
        case 2:
            secondRestartBackoffMilliseconds
        default:
            maximumRestartBackoffMilliseconds
        }
    }
}
