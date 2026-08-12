import Foundation

enum RecordingServiceAction: String, Equatable, Sendable, Codable {
    case start
    case resume
    case pause
    case stop
}

struct RecordingServiceRestartResolution: Equatable, Sendable {
    let shouldEnterForeground: Bool
    let shouldSyncWithSession: Bool
    let shouldStopSelf: Bool
}

func resolveRecordingServiceRestart(
    snapshot: RecordingSessionSnapshot,
    hasNotificationPermission: Bool
) -> RecordingServiceRestartResolution {
    guard snapshot.hasDraft else {
        return RecordingServiceRestartResolution(
            shouldEnterForeground: false,
            shouldSyncWithSession: false,
            shouldStopSelf: true
        )
    }
    guard hasNotificationPermission else {
        return RecordingServiceRestartResolution(
            shouldEnterForeground: false,
            shouldSyncWithSession: false,
            shouldStopSelf: true
        )
    }
    return RecordingServiceRestartResolution(
        shouldEnterForeground: true,
        shouldSyncWithSession: snapshot.status == .recording,
        shouldStopSelf: false
    )
}

enum RecordingNotificationAction: Equatable, Sendable {
    case start
    case resume
    case pause
}

struct RecordingNotificationModel: Equatable, Sendable {
    let title: String
    let contentText: String
    let action: RecordingNotificationAction
    let isOngoing: Bool
}

func resolveRecordingNotificationAction(_ snapshot: RecordingSessionSnapshot) -> RecordingNotificationAction {
    if snapshot.status == .recording {
        return .pause
    }
    return snapshot.points.isEmpty ? .start : .resume
}

func resolveRecordingNotificationContentText(_ snapshot: RecordingSessionSnapshot) -> String {
    switch snapshot.status {
    case .recording:
        snapshot.recordingWarningMessage ?? "Recording in progress"
    case .paused:
        snapshot.interruptionMessage ?? "Recording paused"
    case .idle:
        "Recording ready"
    }
}

enum RecordingBackgroundShellResult: Equatable, Sendable {
    case keepRunning
    case stopShell
}

@MainActor
final class RecordingBackgroundShell {
    private let session: RecordingSessionStore
    private let captureController: any RecordingCaptureControlling
    private let hasNotificationPermission: () -> Bool
    private let hasLocationPermission: () -> Bool
    private let nowElapsedRealtimeMilliseconds: () -> Int64
    private let publishNotification: (RecordingNotificationModel) -> Void
    private let clearNotification: () -> Void

    private(set) var isForegroundRunning = false
    private(set) var lastNotification: RecordingNotificationModel?

    init(
        session: RecordingSessionStore,
        captureController: any RecordingCaptureControlling,
        hasNotificationPermission: @escaping () -> Bool,
        hasLocationPermission: @escaping () -> Bool,
        nowElapsedRealtimeMilliseconds: @escaping () -> Int64 = {
            Int64(ProcessInfo.processInfo.systemUptime * 1_000)
        },
        publishNotification: @escaping (RecordingNotificationModel) -> Void = { _ in },
        clearNotification: @escaping () -> Void = {}
    ) {
        self.session = session
        self.captureController = captureController
        self.hasNotificationPermission = hasNotificationPermission
        self.hasLocationPermission = hasLocationPermission
        self.nowElapsedRealtimeMilliseconds = nowElapsedRealtimeMilliseconds
        self.publishNotification = publishNotification
        self.clearNotification = clearNotification
    }

    func handle(action: RecordingServiceAction?) async -> RecordingBackgroundShellResult {
        let snapshot = session.currentSnapshot()
        if snapshot.hasDraft,
           requiresPermissionLossFailSafe(action: action) {
            applyLocationPermissionLossFailSafe()
            return .stopShell
        }

        guard let action else {
            let restartResolution = resolveRecordingServiceRestart(
                snapshot: snapshot,
                hasNotificationPermission: hasNotificationPermission()
            )
            if restartResolution.shouldEnterForeground {
                startForeground(using: snapshot)
            }
            if restartResolution.shouldSyncWithSession {
                captureController.syncWithSession()
                refreshNotificationIfNeeded()
            }
            if restartResolution.shouldStopSelf {
                stopForeground()
                return .stopShell
            }
            return .keepRunning
        }

        switch action {
        case .stop:
            captureController.stop()
            stopForeground()
            return .stopShell
        case .pause:
            captureController.pause()
            let pausedSnapshot = session.currentSnapshot()
            if pausedSnapshot.hasDraft && hasNotificationPermission() {
                startForeground(using: pausedSnapshot)
            }
            return .keepRunning
        case .start, .resume:
            break
        }

        guard hasNotificationPermission() else {
            captureController.pause()
            session.pause(
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                interruptionReason: .notificationPermissionRequired,
                interruptionMessage: "Notification permission required to continue recording"
            )
            stopForeground()
            return .stopShell
        }

        startForeground(using: snapshot)
        switch action {
        case .start:
            await captureController.start()
        case .resume:
            await captureController.resume()
        case .pause, .stop:
            break
        }
        refreshNotificationIfNeeded()
        return .keepRunning
    }

    func refreshNotificationIfNeeded() {
        guard isForegroundRunning else {
            return
        }
        startForeground(using: session.currentSnapshot())
    }

    private func requiresPermissionLossFailSafe(action: RecordingServiceAction?) -> Bool {
        guard !hasLocationPermission() else {
            return false
        }

        switch action {
        case nil, .start, .resume:
            return true
        case .pause, .stop:
            return false
        }
    }

    private func applyLocationPermissionLossFailSafe() {
        captureController.pause()
        session.pause(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
            interruptionReason: .permissionLost,
            interruptionMessage: "Location permission required to continue recording"
        )
        stopForeground()
    }

    private func startForeground(using snapshot: RecordingSessionSnapshot) {
        let model = RecordingNotificationModel(
            title: "Route recording",
            contentText: resolveRecordingNotificationContentText(snapshot),
            action: resolveRecordingNotificationAction(snapshot),
            isOngoing: true
        )
        let shouldPublish = !isForegroundRunning || lastNotification != model
        isForegroundRunning = true
        lastNotification = model
        if shouldPublish {
            publishNotification(model)
        }
    }

    private func stopForeground() {
        isForegroundRunning = false
        lastNotification = nil
        clearNotification()
    }
}
