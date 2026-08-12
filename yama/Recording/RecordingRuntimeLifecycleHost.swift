import SwiftUI

@MainActor
final class RecordingRuntimeLifecycleHost {
    private let configureNotifications: () -> Void
    private let locationPermissionRefresher: () -> Bool
    private let notificationPermissionRefresher: () async -> Bool
    private let backgroundShellHandler: () async -> RecordingBackgroundShellResult
    private let locationHealthChecker: () -> Void

    private(set) var hasStarted = false

    init(
        runtime: SharedRecordingRuntime? = nil,
        configureNotifications: (() -> Void)? = nil,
        locationPermissionRefresher: (() -> Bool)? = nil,
        notificationPermissionRefresher: (() async -> Bool)? = nil,
        backgroundShellHandler: (() async -> RecordingBackgroundShellResult)? = nil,
        locationHealthChecker: (() -> Void)? = nil
    ) {
        let runtime = runtime ?? RecordingRuntime.shared
        self.configureNotifications = configureNotifications ?? {
            runtime.configureNotifications()
        }
        self.locationPermissionRefresher = locationPermissionRefresher ?? {
            runtime.refreshLocationPermission()
        }
        self.notificationPermissionRefresher = notificationPermissionRefresher ?? {
            await runtime.refreshNotificationPermission()
        }
        self.backgroundShellHandler = backgroundShellHandler ?? {
            await runtime.backgroundShell.handle(action: nil)
        }
        self.locationHealthChecker = locationHealthChecker ?? {
            runtime.captureController.checkLocationHealth()
        }
    }

    func start() async {
        guard !hasStarted else {
            return
        }
        hasStarted = true
        configureNotifications()
        await synchronizeForActiveScene()
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        if !hasStarted {
            await start()
            return
        }

        switch phase {
        case .active:
            await synchronizeForActiveScene()
        case .background:
            await synchronizeForBackgroundScene()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    private func synchronizeForActiveScene() async {
        await synchronizeBackgroundShell(
            refreshLocationPermission: true,
            refreshNotificationPermission: true
        )
    }

    private func synchronizeForBackgroundScene() async {
        await synchronizeBackgroundShell(
            refreshLocationPermission: false,
            refreshNotificationPermission: false
        )
    }

    private func synchronizeBackgroundShell(
        refreshLocationPermission: Bool,
        refreshNotificationPermission: Bool
    ) async {
        if refreshLocationPermission {
            _ = locationPermissionRefresher()
        }
        if refreshNotificationPermission {
            _ = await notificationPermissionRefresher()
        }
        _ = await backgroundShellHandler()
        if refreshLocationPermission {
            locationHealthChecker()
        }
    }
}
