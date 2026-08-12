import Foundation

enum PendingRecordingAction: String, Equatable, Sendable, Codable {
    case start
    case resume
}

enum RecordingPermissionPipelineOutcome: Equatable, Sendable {
    case idle
    case requestNotificationPermission
    case requestLocationPermission
    case requestAlwaysLocationPermission
    case continuePendingAction(PendingRecordingAction)
}

@MainActor
@Observable
final class RecordingPermissionPipeline {
    private(set) var pendingAction: PendingRecordingAction?
    private var hasRequestedAlwaysAuthorization = false

    func prepareToRecord(
        action: PendingRecordingAction,
        notificationPermissionGranted: Bool,
        locationPermission: MapLocationPermissionState,
        session: RecordingSessionStore,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        hasRequestedAlwaysAuthorization = false
        if !notificationPermissionGranted {
            pendingAction = action
            return .requestNotificationPermission
        }

        if !locationPermission.isAuthorizedForMap {
            pendingAction = action
            return .requestLocationPermission
        }
        if !locationPermission.isAuthorizedForBackgroundRecording {
            pendingAction = action
            hasRequestedAlwaysAuthorization = true
            return .requestAlwaysLocationPermission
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

        if !locationPermission.isAuthorizedForMap {
            return .requestLocationPermission
        }
        if !locationPermission.isAuthorizedForBackgroundRecording {
            hasRequestedAlwaysAuthorization = true
            return .requestAlwaysLocationPermission
        }

        return continuePendingAction(
            session: session,
            resolveCurrentRecordingRegionMetadata: resolveCurrentRecordingRegionMetadata
        )
    }

    func resolveLocationPermissionResult(
        locationPermission: MapLocationPermissionState,
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        guard locationPermission.isAuthorizedForMap else {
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
        guard locationPermission.isAuthorizedForBackgroundRecording else {
            if hasRequestedAlwaysAuthorization {
                return resolveDeniedPermission(
                    session: session,
                    nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
                    interruptionReason: .permissionLost,
                    interruptionMessage: "Always location permission is required for background recording"
                )
            }
            hasRequestedAlwaysAuthorization = true
            return .requestAlwaysLocationPermission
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
        hasRequestedAlwaysAuthorization = false
        return .continuePendingAction(pendingAction)
    }

    func clearPendingAction() {
        pendingAction = nil
        hasRequestedAlwaysAuthorization = false
    }

    private func resolveDeniedPermission(
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64,
        interruptionReason: RecordingInterruptionReason,
        interruptionMessage: String
    ) -> RecordingPermissionPipelineOutcome {
        pendingAction = nil
        hasRequestedAlwaysAuthorization = false
        session.pause(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
            interruptionReason: interruptionReason,
            interruptionMessage: interruptionMessage
        )
        return .idle
    }
}
