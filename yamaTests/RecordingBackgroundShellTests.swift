import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingBackgroundShellTests {
    @Test func serviceRestartStopsWithoutDraftOrNotificationPermission() {
        let noDraft = resolveRecordingServiceRestart(
            snapshot: RecordingSessionSnapshot(),
            hasNotificationPermission: true
        )
        let missingPermission = resolveRecordingServiceRestart(
            snapshot: RecordingSessionSnapshot(status: .recording, hasStartedRecording: true),
            hasNotificationPermission: false
        )

        #expect(noDraft.shouldStopSelf)
        #expect(noDraft.shouldEnterForeground == false)
        #expect(missingPermission.shouldStopSelf)
        #expect(missingPermission.shouldEnterForeground == false)
    }

    @Test func serviceRestartSyncsOnlyForRecordingSessions() {
        let recording = resolveRecordingServiceRestart(
            snapshot: RecordingSessionSnapshot(status: .recording, hasStartedRecording: true),
            hasNotificationPermission: true
        )
        let paused = resolveRecordingServiceRestart(
            snapshot: RecordingSessionSnapshot(status: .paused, hasStartedRecording: true),
            hasNotificationPermission: true
        )

        #expect(recording.shouldEnterForeground)
        #expect(recording.shouldSyncWithSession)
        #expect(paused.shouldEnterForeground)
        #expect(paused.shouldSyncWithSession == false)
    }

    @Test func notificationContentUsesWarningAndInterruptionMessages() {
        #expect(resolveRecordingNotificationContentText(
            RecordingSessionSnapshot(status: .recording, recordingWarningMessage: "GPS weak")
        ) == "GPS weak")
        #expect(resolveRecordingNotificationContentText(
            RecordingSessionSnapshot(status: .paused, interruptionMessage: "Permission lost")
        ) == "Permission lost")
        #expect(resolveRecordingNotificationContentText(RecordingSessionSnapshot()) == "Recording ready")
    }

    @Test func startWithoutNotificationPermissionFailsSafeIntoPausedDraft() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let controller = FakeShellCaptureController(session: session)
        let shell = RecordingBackgroundShell(
            session: session,
            captureController: controller,
            hasNotificationPermission: { false },
            hasLocationPermission: { true },
            nowElapsedRealtimeMilliseconds: { 1_000 }
        )

        let result = await shell.handle(action: .start)

        #expect(result == .stopShell)
        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .notificationPermissionRequired)
        #expect(controller.events == ["pause"])
        #expect(shell.isForegroundRunning == false)
    }

    @Test func restartWithoutActionForegroundsPausedDraftAndKeepsRunning() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        var notifications: [RecordingNotificationModel] = []
        let shell = RecordingBackgroundShell(
            session: session,
            captureController: FakeShellCaptureController(session: session),
            hasNotificationPermission: { true },
            hasLocationPermission: { true },
            publishNotification: { notifications.append($0) }
        )

        let result = await shell.handle(action: nil)

        #expect(result == .keepRunning)
        #expect(shell.isForegroundRunning)
        #expect(notifications.last?.action == .start)
        #expect(notifications.last?.contentText == "Recording paused")
    }

    @Test func refreshSkipsEquivalentNotificationModel() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        var notifications: [RecordingNotificationModel] = []
        let shell = RecordingBackgroundShell(
            session: session,
            captureController: FakeShellCaptureController(session: session),
            hasNotificationPermission: { true },
            hasLocationPermission: { true },
            publishNotification: { notifications.append($0) }
        )

        _ = await shell.handle(action: nil)
        shell.refreshNotificationIfNeeded()

        #expect(notifications.count == 1)
    }

    @Test func pauseActionRefreshesForegroundNotificationForExistingDraft() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        session.start(nowElapsedRealtimeMilliseconds: 100)
        var notifications: [RecordingNotificationModel] = []
        let controller = FakeShellCaptureController(session: session)
        let shell = RecordingBackgroundShell(
            session: session,
            captureController: controller,
            hasNotificationPermission: { true },
            hasLocationPermission: { true },
            publishNotification: { notifications.append($0) }
        )

        let result = await shell.handle(action: .pause)

        #expect(result == .keepRunning)
        #expect(controller.events == ["pause"])
        #expect(shell.isForegroundRunning)
        #expect(notifications.last?.action == .start)
    }

    @Test func restartWithoutLocationPermissionFailsSafeIntoPausedDraft() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        session.start(nowElapsedRealtimeMilliseconds: 100)
        let controller = FakeShellCaptureController(session: session)
        var didClearNotification = false
        let shell = RecordingBackgroundShell(
            session: session,
            captureController: controller,
            hasNotificationPermission: { true },
            hasLocationPermission: { false },
            nowElapsedRealtimeMilliseconds: { 1_000 },
            clearNotification: { didClearNotification = true }
        )

        let result = await shell.handle(action: nil)

        #expect(result == .stopShell)
        #expect(controller.events == ["pause"])
        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .permissionLost)
        #expect(session.currentSnapshot().interruptionMessage == "Location permission required to continue recording")
        #expect(didClearNotification)
    }

    @Test func stopActionStopsCaptureAndShell() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        session.start(nowElapsedRealtimeMilliseconds: 100)
        let controller = FakeShellCaptureController(session: session)
        var didClearNotification = false
        let shell = RecordingBackgroundShell(
            session: session,
            captureController: controller,
            hasNotificationPermission: { true },
            hasLocationPermission: { true },
            clearNotification: { didClearNotification = true }
        )

        let result = await shell.handle(action: .stop)

        #expect(result == .stopShell)
        #expect(controller.events == ["stop"])
        #expect(didClearNotification)
        #expect(shell.isForegroundRunning == false)
    }
}

@MainActor
private final class FakeShellCaptureController: RecordingCaptureControlling {
    private let session: RecordingSessionStore
    var events: [String] = []

    init(session: RecordingSessionStore) {
        self.session = session
    }

    func start() async {
        events.append("start")
        session.start(nowElapsedRealtimeMilliseconds: 100)
    }

    func resume() async {
        events.append("resume")
        session.resume(nowElapsedRealtimeMilliseconds: 100)
    }

    func pause() {
        events.append("pause")
        session.pause(nowElapsedRealtimeMilliseconds: 100)
    }

    func stop() {
        events.append("stop")
        session.pause(nowElapsedRealtimeMilliseconds: 100)
    }

    func syncWithSession() { events.append("sync") }
    func checkLocationHealth() { events.append("health") }
}
