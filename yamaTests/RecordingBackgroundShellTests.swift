import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingBackgroundShellTests {
    @Test func serviceRestartOnlyStopsWithoutDraft() {
        let noDraft = resolveRecordingServiceRestart(snapshot: RecordingSessionSnapshot())
        let recordingDraft = resolveRecordingServiceRestart(
            snapshot: RecordingSessionSnapshot(status: .recording, hasStartedRecording: true)
        )

        #expect(noDraft.shouldStopShell)
        #expect(!recordingDraft.shouldStopShell)
    }

    @Test func presentationStateMapsStableRecordingState() {
        let snapshot = RecordingSessionSnapshot(
            status: .recording,
            accumulatedRecordedMilliseconds: 2_000,
            activeRecordingStartedElapsedRealtimeMilliseconds: 100,
            hasStartedRecording: true,
            recordingWarningMessage: "GPS weak"
        )

        let state = resolveRecordingPresentationState(snapshot)

        #expect(state.status == .recording)
        #expect(state.message == "GPS weak")
        #expect(state.primaryAction == .pause)
        #expect(state.accumulatedRecordedMilliseconds == 2_000)
        #expect(state.activeRecordingStartedElapsedRealtimeMilliseconds == 100)
        #expect(state == resolveRecordingPresentationState(snapshot))
    }

    @Test func presentationStateMapsPausedAndIdleStates() {
        let paused = resolveRecordingPresentationState(RecordingSessionSnapshot(
            status: .paused,
            accumulatedRecordedMilliseconds: 2_000,
            hasStartedRecording: true,
            interruptionMessage: "Permission lost"
        ))
        let idle = resolveRecordingPresentationState(RecordingSessionSnapshot())

        #expect(paused.message == "Permission lost")
        #expect(paused.primaryAction == .start)
        #expect(paused.activeRecordingStartedElapsedRealtimeMilliseconds == nil)
        #expect(idle.message == "Recording ready")
        #expect(idle.primaryAction == .start)
    }

    @Test func startContinuesWithoutPresentationPermission() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let controller = FakeShellCaptureController(session: session)
        let publisher = FakePresentationPublisher()
        let shell = makeShell(session: session, controller: controller, publisher: publisher)

        let result = await shell.handle(action: .start)

        #expect(result == .keepRunning)
        #expect(session.currentSnapshot().status == .recording)
        #expect(controller.events == ["start"])
        #expect(publisher.states.count == 2)
    }

    @Test func restartPublishesPausedDraftOnce() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let publisher = FakePresentationPublisher()
        let shell = makeShell(session: session, publisher: publisher)

        _ = await shell.handle(action: nil)
        await shell.refreshPresentationIfNeeded()

        #expect(publisher.states.count == 1)
        #expect(publisher.states.last?.primaryAction == .start)
        #expect(publisher.states.last?.message == "Recording paused")
    }

    @Test func pauseRefreshesPresentation() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        session.start(nowElapsedRealtimeMilliseconds: 100)
        let controller = FakeShellCaptureController(session: session)
        let publisher = FakePresentationPublisher()
        let shell = makeShell(session: session, controller: controller, publisher: publisher)

        let result = await shell.handle(action: .pause)

        #expect(result == .keepRunning)
        #expect(controller.events == ["pause"])
        #expect(publisher.states.last?.primaryAction == .start)
    }

    @Test func locationPermissionLossClearsPresentation() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        session.start(nowElapsedRealtimeMilliseconds: 100)
        let controller = FakeShellCaptureController(session: session)
        let publisher = FakePresentationPublisher()
        let shell = makeShell(session: session, controller: controller, publisher: publisher, hasLocationPermission: false)

        let result = await shell.handle(action: nil)

        #expect(result == .stopShell)
        #expect(controller.events == ["pause"])
        #expect(publisher.clearCount == 1)
    }

    @Test func stopClearsPresentation() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        session.start(nowElapsedRealtimeMilliseconds: 100)
        let controller = FakeShellCaptureController(session: session)
        let publisher = FakePresentationPublisher()
        let shell = makeShell(session: session, controller: controller, publisher: publisher)

        let result = await shell.handle(action: .stop)

        #expect(result == .stopShell)
        #expect(controller.events == ["stop"])
        #expect(publisher.clearCount == 1)
    }

    private func makeShell(
        session: RecordingSessionStore,
        controller: FakeShellCaptureController? = nil,
        publisher: FakePresentationPublisher,
        hasLocationPermission: Bool = true
    ) -> RecordingBackgroundShell {
        RecordingBackgroundShell(
            session: session,
            captureController: controller ?? FakeShellCaptureController(session: session),
            hasLocationPermission: { hasLocationPermission },
            nowElapsedRealtimeMilliseconds: { 1_000 },
            presentationPublisher: publisher
        )
    }
}

@MainActor
private final class FakePresentationPublisher: RecordingPresentationPublishing {
    var states: [RecordingPresentationState] = []
    var clearCount = 0

    func publish(_ state: RecordingPresentationState) async { states.append(state) }
    func clear() async { clearCount += 1 }
}

@MainActor
private final class FakeShellCaptureController: RecordingCaptureControlling {
    private let session: RecordingSessionStore
    var events: [String] = []

    init(session: RecordingSessionStore) { self.session = session }
    func start() async { events.append("start"); session.start(nowElapsedRealtimeMilliseconds: 100) }
    func resume() async { events.append("resume"); session.resume(nowElapsedRealtimeMilliseconds: 100) }
    func pause() { events.append("pause"); session.pause(nowElapsedRealtimeMilliseconds: 100) }
    func stop() { events.append("stop"); session.pause(nowElapsedRealtimeMilliseconds: 100) }
    func syncWithSession() { events.append("sync") }
    func checkLocationHealth() { events.append("health") }
}
