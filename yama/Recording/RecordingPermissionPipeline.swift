import Foundation

enum PendingRecordingAction: String, Equatable, Sendable, Codable {
    case start
    case resume
}

enum RecordingPermissionPipelineOutcome: Equatable, Sendable {
    case idle
    case requestNotificationPermission
    case requestLocationPermission
    case openSettings
    case requestAlwaysLocationPermission
    case continuePendingAction(PendingRecordingAction)
}

func resolveRecordingLocationPermissionInterruptionMessage(
    for permission: MapLocationPermissionState
) -> String {
    permission.isAuthorizedForMap
        ? "Background recording requires Always location permission"
        : "Location permission required to continue recording"
}

@MainActor
@Observable
final class RecordingPermissionPipeline {
    private static let alwaysAuthorizationRequestedKey = "recordingAlwaysAuthorizationRequested"

    private let userDefaults: UserDefaults
    private(set) var pendingAction: PendingRecordingAction?
    private var isAwaitingAlwaysAuthorization = false

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func prepareToRecord(
        action: PendingRecordingAction,
        notificationPermissionGranted: Bool,
        locationPermission: MapLocationPermissionState,
        session: RecordingSessionStore,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        isAwaitingAlwaysAuthorization = false
        if !notificationPermissionGranted {
            pendingAction = action
            return .requestNotificationPermission
        }

        if !locationPermission.isAuthorizedForMap {
            pendingAction = action
            return mapLocationPermissionOutcome(for: locationPermission)
        }
        if !locationPermission.isAuthorizedForBackgroundRecording {
            pendingAction = action
            return alwaysLocationPermissionOutcome()
        }

        session.ensureDraft(regionMetadata: resolveCurrentRecordingRegionMetadata())
        pendingAction = action
        return continuePendingAction(
            session: session,
            resolveCurrentRecordingRegionMetadata: resolveCurrentRecordingRegionMetadata
        )
    }

    func resolveNotificationPermissionResult(
        locationPermission: MapLocationPermissionState,
        session: RecordingSessionStore,
        resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?
    ) -> RecordingPermissionPipelineOutcome {
        // Notifications are optional presentation. Recording only requires location.
        guard pendingAction != nil else {
            return .idle
        }

        if !locationPermission.isAuthorizedForMap {
            return mapLocationPermissionOutcome(for: locationPermission)
        }
        if !locationPermission.isAuthorizedForBackgroundRecording {
            return alwaysLocationPermissionOutcome()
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
                interruptionMessage: resolveRecordingLocationPermissionInterruptionMessage(for: locationPermission)
            )
        }

        guard pendingAction != nil else {
            return .idle
        }
        guard locationPermission.isAuthorizedForBackgroundRecording else {
            guard isAwaitingAlwaysAuthorization else {
                return alwaysLocationPermissionOutcome()
            }
            userDefaults.set(true, forKey: Self.alwaysAuthorizationRequestedKey)
            return resolveAlwaysAuthorizationDenied(
                session: session,
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds
            )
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
        isAwaitingAlwaysAuthorization = false
        userDefaults.removeObject(forKey: Self.alwaysAuthorizationRequestedKey)
        return .continuePendingAction(pendingAction)
    }

    func clearPendingAction() {
        pendingAction = nil
        isAwaitingAlwaysAuthorization = false
    }

    private func mapLocationPermissionOutcome(
        for locationPermission: MapLocationPermissionState
    ) -> RecordingPermissionPipelineOutcome {
        locationPermission.canRequestAuthorization ? .requestLocationPermission : .openSettings
    }

    private func alwaysLocationPermissionOutcome() -> RecordingPermissionPipelineOutcome {
        guard !userDefaults.bool(forKey: Self.alwaysAuthorizationRequestedKey) else {
            return .openSettings
        }
        isAwaitingAlwaysAuthorization = true
        return .requestAlwaysLocationPermission
    }

    private func resolveAlwaysAuthorizationDenied(
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64
    ) -> RecordingPermissionPipelineOutcome {
        pendingAction = nil
        isAwaitingAlwaysAuthorization = false
        session.pause(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
            interruptionReason: .permissionLost,
            interruptionMessage: resolveRecordingLocationPermissionInterruptionMessage(for: .authorizedWhenInUse)
        )
        return .openSettings
    }

    private func resolveDeniedPermission(
        session: RecordingSessionStore,
        nowElapsedRealtimeMilliseconds: Int64,
        interruptionReason: RecordingInterruptionReason,
        interruptionMessage: String,
        outcome: RecordingPermissionPipelineOutcome = .idle
    ) -> RecordingPermissionPipelineOutcome {
        pendingAction = nil
        isAwaitingAlwaysAuthorization = false
        session.pause(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
            interruptionReason: interruptionReason,
            interruptionMessage: interruptionMessage
        )
        return outcome
    }
}
