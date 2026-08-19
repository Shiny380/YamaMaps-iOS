import Foundation

enum RecordingEntryGuardResult: Equatable, Sendable {
    case noActiveRegion
    case allowExistingDraft
    case allowNewDraft
}

enum RecordingEntryOutcome: Equatable, Sendable {
    case blockedNoActiveRegion
    case requestLocationPermission
    case enterRecordSession
    case notifyOutsideRegion
    case notifyLocationUnavailable
}

func resolveRecordingEntryGuard(
    hasActiveRegion: Bool,
    hasRecordingDraft: Bool
) -> RecordingEntryGuardResult {
    switch (hasActiveRegion, hasRecordingDraft) {
    case (false, _):
        .noActiveRegion
    case (true, true):
        .allowExistingDraft
    case (true, false):
        .allowNewDraft
    }
}

@MainActor
final class RecordingEntryService {
    func beginRouteRecordingForActiveRegion(
        hasActiveRegion: Bool,
        sessionSnapshot: RecordingSessionSnapshot,
        locationState: MapLocationState
    ) async -> RecordingEntryOutcome {
        switch resolveRecordingEntryGuard(
            hasActiveRegion: hasActiveRegion,
            hasRecordingDraft: sessionSnapshot.hasDraft
        ) {
        case .noActiveRegion:
            return .blockedNoActiveRegion
        case .allowExistingDraft:
            return .enterRecordSession
        case .allowNewDraft:
            break
        }

        guard locationState.hasPermission else {
            return .requestLocationPermission
        }

        return .enterRecordSession
    }
}
