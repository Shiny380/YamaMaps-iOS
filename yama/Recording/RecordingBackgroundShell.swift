import Foundation

enum RecordingServiceAction: String, Equatable, Sendable, Codable {
    case start
    case resume
    case pause
    case stop
}

struct RecordingServiceRestartResolution: Equatable, Sendable {
    let shouldStartPresentation: Bool
    let shouldSyncWithSession: Bool
    let shouldStopShell: Bool
}

func resolveRecordingServiceRestart(snapshot: RecordingSessionSnapshot) -> RecordingServiceRestartResolution {
    guard snapshot.hasDraft else {
        return RecordingServiceRestartResolution(shouldStartPresentation: false, shouldSyncWithSession: false, shouldStopShell: true)
    }
    return RecordingServiceRestartResolution(
        shouldStartPresentation: true,
        shouldSyncWithSession: snapshot.status == .recording,
        shouldStopShell: false
    )
}


enum RecordingBackgroundShellResult: Equatable, Sendable { case keepRunning, stopShell }

@MainActor
final class RecordingBackgroundShell {
    private let session: RecordingSessionStore
    private let captureController: any RecordingCaptureControlling
    private let hasLocationPermission: () -> Bool
    private let nowElapsedRealtimeMilliseconds: () -> Int64
    private let presentationPublisher: any RecordingPresentationPublishing

    private(set) var isPresentationRunning = false
    private var lastPresentedState: RecordingPresentationState?

    init(
        session: RecordingSessionStore,
        captureController: any RecordingCaptureControlling,
        hasLocationPermission: @escaping () -> Bool,
        nowElapsedRealtimeMilliseconds: @escaping () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1_000) },
        presentationPublisher: any RecordingPresentationPublishing
    ) {
        self.session = session
        self.captureController = captureController
        self.hasLocationPermission = hasLocationPermission
        self.nowElapsedRealtimeMilliseconds = nowElapsedRealtimeMilliseconds
        self.presentationPublisher = presentationPublisher
    }

    func handle(action: RecordingServiceAction?) async -> RecordingBackgroundShellResult {
        let snapshot = session.currentSnapshot()
        if snapshot.hasDraft, requiresPermissionLossFailSafe(action: action) {
            await applyLocationPermissionLossFailSafe()
            return .stopShell
        }

        guard let action else {
            let resolution = resolveRecordingServiceRestart(snapshot: snapshot)
            if resolution.shouldStartPresentation { await startPresentation(using: snapshot) }
            if resolution.shouldSyncWithSession {
                captureController.syncWithSession()
                await refreshPresentationIfNeeded()
            }
            if resolution.shouldStopShell {
                await stopPresentation()
                return .stopShell
            }
            return .keepRunning
        }

        switch action {
        case .stop:
            captureController.stop()
            await stopPresentation()
            return .stopShell
        case .pause:
            captureController.pause()
            let pausedSnapshot = session.currentSnapshot()
            if pausedSnapshot.hasDraft { await startPresentation(using: pausedSnapshot) }
            return .keepRunning
        case .start, .resume:
            break
        }


        await startPresentation(using: snapshot)
        switch action {
        case .start: await captureController.start()
        case .resume: await captureController.resume()
        case .pause, .stop: break
        }
        await refreshPresentationIfNeeded()
        return .keepRunning
    }

    func refreshPresentationIfNeeded() async {
        guard isPresentationRunning else { return }
        await startPresentation(using: session.currentSnapshot())
    }

    private func requiresPermissionLossFailSafe(action: RecordingServiceAction?) -> Bool {
        guard !hasLocationPermission() else { return false }
        switch action {
        case nil, .start, .resume:
            return true
        case .pause, .stop:
            return false
        }
    }

    private func applyLocationPermissionLossFailSafe() async {
        captureController.pause()
        session.pause(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
            interruptionReason: .permissionLost,
            interruptionMessage: RecordingPermissionMessage.alwaysLocationRequired
        )
        await stopPresentation()
    }

    private func startPresentation(using snapshot: RecordingSessionSnapshot) async {
        let state = resolveRecordingPresentationState(snapshot)
        let shouldPublish = !isPresentationRunning || lastPresentedState != state
        isPresentationRunning = true
        lastPresentedState = state
        if shouldPublish {
            await presentationPublisher.publish(state)
        }
    }

    private func stopPresentation() async {
        isPresentationRunning = false
        lastPresentedState = nil
        await presentationPublisher.clear()
    }
}
