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
        var actions: [RecordingServiceAction] = []
        let metadata = RecordingRegionMetadata(regionID: "region-1", regionName: "Region 1", regionSlug: "region-1", source: "online")

        await continuePendingRecordingAction(
            action: .resume,
            session: session,
            resolveCurrentRecordingRegionMetadata: { metadata },
            handleRecordingAction: { actions.append($0) }
        )

        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().regionMetadata == metadata)
        #expect(actions == [.resume])
    }

    @Test func applyRecordingExitStopsCaptureAndClearsDraftWhenNeeded() {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        var stopCount = 0
        var activity: MapActivityState = .record
        var dismissedSave = false
        var dismissedCancel = false
        var clearedPending = false

        applyRecordingExit(
            trigger: .discard,
            session: session,
            setActivityState: { activity = $0 },
            stopRecording: { stopCount += 1 },
            dismissSaveDialog: { dismissedSave = true },
            dismissCancelDialog: { dismissedCancel = true },
            clearPendingPermissionAction: { clearedPending = true }
        )

        #expect(activity == .default)
        #expect(session.currentSnapshot().status == .idle)
        #expect(stopCount == 1)
        #expect(dismissedSave)
        #expect(dismissedCancel)
        #expect(clearedPending)
    }
}
