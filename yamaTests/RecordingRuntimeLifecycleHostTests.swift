import SwiftUI
import Testing
@testable import yama

@MainActor
struct RecordingRuntimeLifecycleHostTests {
    @Test func startRefreshesLocationAndNotificationPermissionAndSyncsShell() async {
        var events: [String] = []
        let host = RecordingRuntimeLifecycleHost(
            configureNotifications: {
                events.append("configure")
            },
            locationPermissionRefresher: {
                events.append("location")
                return true
            },
            notificationPermissionRefresher: {
                events.append("notification")
                return true
            },
            backgroundShellHandler: {
                events.append("sync")
                return .keepRunning
            }
        )

        await host.start()

        #expect(host.hasStarted)
        #expect(events == ["configure", "location", "notification", "sync"])
    }

    @Test func activeSceneRunsLocationHealthCheckAfterShellSynchronization() async {
        var events: [String] = []
        let host = RecordingRuntimeLifecycleHost(
            configureNotifications: {},
            locationPermissionRefresher: { true },
            notificationPermissionRefresher: { true },
            backgroundShellHandler: {
                events.append("sync")
                return .keepRunning
            },
            locationHealthChecker: {
                events.append("health")
            }
        )

        await host.start()
        events.removeAll()
        await host.handleScenePhase(.background)
        await host.handleScenePhase(.active)

        #expect(events == ["sync", "sync", "health"])
    }

    @Test func scenePhaseHandlingRefreshesPermissionsOnActiveOnly() async {
        var events: [String] = []
        let host = RecordingRuntimeLifecycleHost(
            configureNotifications: {
                events.append("configure")
            },
            locationPermissionRefresher: {
                events.append("location")
                return true
            },
            notificationPermissionRefresher: {
                events.append("notification")
                return true
            },
            backgroundShellHandler: {
                events.append("sync")
                return .keepRunning
            }
        )

        await host.start()
        events.removeAll()

        await host.handleScenePhase(.inactive)
        await host.handleScenePhase(.background)
        await host.handleScenePhase(.active)

        #expect(events == ["sync", "location", "notification", "sync"])
    }
}
