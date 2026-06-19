import Foundation

enum PendingRecordingAction: String, Equatable, Sendable, Codable {
    case start
    case resume
}

enum RecordingPermissionPipelineOutcome: Equatable, Sendable {
    case idle
    case requestNotificationPermission
    case requestLocationPermission
    case continuePendingAction(PendingRecordingAction)
}

@MainActor
@Observable
final class RecordingPermissionPipeline {
    private(set) var pendingAction: PendingRecordingAction?

    func prepareToRecord(
        action: PendingRecordingAction,
        notificationPermissionGranted: Bool,
        locationPermission: MapLocationPermissionState,
        session: RecordingSessionStore,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        if !notificationPermissionGranted {
            pendingAction = action
            return .requestNotificationPermission
        }

        if !locationPermission.isAuthorized {
            pendingAction = action
            return .requestLocationPermission
        }

        session.ensureDraft(regionMetadata: resolveCurrentRecordingRegionMetadata())
        pendingAction = action
        return continuePendingAction(
            session: session,
            resolveCurrentRecordingRegionMetadata: resolveCurrentRecordingRegionMetadata
        )
    }

    func resolveNotificationPermissionResult(
        granted: Bool,
        locationPermission: MapLocationPermissionState,
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        guard granted else {
            return resolveDeniedPermission(
                session: session,
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
                interruptionReason: .notificationPermissionRequired,
                interruptionMessage: "Notification permission required to continue recording"
            )
        }

        guard pendingAction != nil else {
            return .idle
        }

        if !locationPermission.isAuthorized {
            return .requestLocationPermission
        }

        return continuePendingAction(
            session: session,
            resolveCurrentRecordingRegionMetadata: resolveCurrentRecordingRegionMetadata
        )
    }

    func resolveLocationPermissionResult(
        granted: Bool,
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        guard granted else {
            return resolveDeniedPermission(
                session: session,
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
                interruptionReason: .permissionLost,
                interruptionMessage: "Location permission required to continue recording"
            )
        }

        guard pendingAction != nil else {
            return .idle
        }

        return continuePendingAction(
            session: session,
            resolveCurrentRecordingRegionMetadata: resolveCurrentRecordingRegionMetadata
        )
    }

    func continuePendingAction(
        session: RecordingSessionStore,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        guard let pendingAction else {
            return .idle
        }

        session.ensureDraft(regionMetadata: resolveCurrentRecordingRegionMetadata())
        self.pendingAction = nil
        return .continuePendingAction(pendingAction)
    }

    func clearPendingAction() {
        pendingAction = nil
    }

    private func resolveDeniedPermission(
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64,
        interruptionReason: RecordingInterruptionReason,
        interruptionMessage: String
    ) -> RecordingPermissionPipelineOutcome {
        pendingAction = nil
        session.pause(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
            interruptionReason: interruptionReason,
            interruptionMessage: interruptionMessage
        )
        return .idle
    }
}
