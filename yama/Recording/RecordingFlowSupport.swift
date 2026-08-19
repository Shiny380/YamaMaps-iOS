import Foundation

protocol RecordingCaptureControlling: AnyObject {
    @MainActor func start() async
    @MainActor func resume() async
    @MainActor func pause()
    @MainActor func stop()
    @MainActor func syncWithSession()
    @MainActor func checkLocationHealth()
}

enum RecordingExitTrigger: Equatable, Sendable {
    case close
    case saveSuccess
    case discard
}

struct RecordingExitResolution: Equatable, Sendable {
    let nextActivityState: MapActivityState
    let shouldStopBackgroundCapture: Bool
    let shouldClearDraft: Bool
}

func resolveRecordingExit(_ trigger: RecordingExitTrigger) -> RecordingExitResolution {
    switch trigger {
    case .close:
        RecordingExitResolution(
            nextActivityState: .default,
            shouldStopBackgroundCapture: false,
            shouldClearDraft: false
        )
    case .saveSuccess, .discard:
        RecordingExitResolution(
            nextActivityState: .default,
            shouldStopBackgroundCapture: true,
            shouldClearDraft: true
        )
    }
}

func startOrResumeRecording(
    snapshot: RecordingSessionSnapshot,
    start: () -> Void,
    resume: () -> Void
) {
    if snapshot.status == .paused || snapshot.hasStartedRecording {
        resume()
    } else {
        start()
    }
}

@MainActor
func continuePendingRecordingAction(
    action: PendingRecordingAction?,
    session: RecordingSessionStore,
    resolveCurrentRecordingRegionMetadata: () -> RecordingRegionMetadata?,
    handleRecordingAction: (RecordingServiceAction) async -> Void
) async {
    guard let action else {
        return
    }

    session.ensureDraft(regionMetadata: resolveCurrentRecordingRegionMetadata())
    switch action {
    case .start:
        await handleRecordingAction(.start)
    case .resume:
        await handleRecordingAction(.resume)
    }
}

@MainActor
func applyRecordingExit(
    trigger: RecordingExitTrigger,
    session: RecordingSessionStore,
    setActivityState: (MapActivityState) -> Void,
    stopRecording: (() -> Void)? = nil,
    dismissSaveDialog: () -> Void = {},
    dismissCancelDialog: () -> Void = {},
    clearPendingPermissionAction: () -> Void = {}
) {
    let resolution = resolveRecordingExit(trigger)
    clearPendingPermissionAction()
    dismissSaveDialog()
    dismissCancelDialog()

    if resolution.shouldStopBackgroundCapture {
        stopRecording?()
    }
    if resolution.shouldClearDraft {
        session.clearDraft()
    }
    setActivityState(resolution.nextActivityState)
}
