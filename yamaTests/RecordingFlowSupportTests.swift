import Testing
@testable import yama

@MainActor
struct RecordingFlowSupportTests {
    @Test func recordingExitPoliciesMatchCloseSaveAndDiscardBehavior() {
        let close = resolveRecordingExit(.close)
        let save = resolveRecordingExit(.saveSuccess)
        let discard = resolveRecordingExit(.discard)

        #expect(close.nextActivityState == .default)
        #expect(close.shouldStopBackgroundCapture == false)
        #expect(close.shouldClearDraft == false)
        #expect(save.shouldStopBackgroundCapture)
        #expect(save.shouldClearDraft)
        #expect(discard.shouldStopBackgroundCapture)
        #expect(discard.shouldClearDraft)
    }

    @Test func startOrResumeRecordingChoosesResumeForPausedOrStartedDrafts() {
        var decisions: [String] = []
        startOrResumeRecording(
            snapshot: RecordingSessionSnapshot(status: .paused),
            start: { decisions.append("start") },
            resume: { decisions.append("resume") }
        )
        startOrResumeRecording(
            snapshot: RecordingSessionSnapshot(status: .idle, hasStartedRecording: true),
            start: { decisions.append("start") },
            resume: { decisions.append("resume") }
        )
        startOrResumeRecording(
            snapshot: RecordingSessionSnapshot(status: .idle),
            start: { decisions.append("start") },
            resume: { decisions.append("resume") }
        )

        #expect(decisions == ["resume", "resume", "start"])
    }

    @Test func continuePendingRecordingActionEnsuresDraftThenStartsRequestedAction() async {
        let session = RecordingSessionStore()
        let controller = FakeRecordingCaptureController()
        let metadata = RecordingRegionMetadata(regionID: "region-1", regionName: "Region 1", regionSlug: "region-1", source: "online")

        await continuePendingRecordingAction(
            action: .resume,
            session: session,
            resolveCurrentRecordingRegionMetadata: { metadata },
            captureController: controller
        )

        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().regionMetadata == metadata)
        #expect(controller.events == ["resume"])
    }

    @Test func applyRecordingExitStopsCaptureAndClearsDraftWhenNeeded() {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let controller = FakeRecordingCaptureController()
        var activity: MapActivityState = .record
        var dismissedSave = false
        var dismissedCancel = false
        var clearedPending = false

        applyRecordingExit(
            trigger: .discard,
            session: session,
            setActivityState: { activity = $0 },
            captureController: controller,
            dismissSaveDialog: { dismissedSave = true },
            dismissCancelDialog: { dismissedCancel = true },
            clearPendingPermissionAction: { clearedPending = true }
        )

        #expect(activity == .default)
        #expect(session.currentSnapshot().status == .idle)
        #expect(controller.events == ["stop"])
        #expect(dismissedSave)
        #expect(dismissedCancel)
        #expect(clearedPending)
    }
}

@MainActor
private final class FakeRecordingCaptureController: RecordingCaptureControlling {
    var events: [String] = []

    func start() async { events.append("start") }
    func resume() async { events.append("resume") }
    func pause() { events.append("pause") }
    func stop() { events.append("stop") }
    func syncWithSession() { events.append("sync") }
    func checkLocationHealth() { events.append("health") }
}
