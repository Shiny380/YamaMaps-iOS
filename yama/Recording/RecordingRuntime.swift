import CoreLocation
import Foundation
import UserNotifications

private let authorizedNotificationStatuses: Set<UNAuthorizationStatus> = [.authorized, .provisional, .ephemeral]

@MainActor
final class SharedRecordingRuntime {
    let session: RecordingSessionStore
    let locationProvider: MapScreenRecordingLocationProvider
    let entryService: RecordingEntryService
    let captureController: RecordingCaptureController
    let notificationCoordinator: RecordingNotificationCoordinator
    let backgroundShell: RecordingBackgroundShell

    private let notificationPermissionState = RecordingNotificationPermissionState()

    init() {
        let session = RecordingSessionStore.shared
        let locationProvider = MapScreenRecordingLocationProvider()
        self.session = session
        self.locationProvider = locationProvider
        let notificationCoordinator = RecordingNotificationCoordinator()
        self.entryService = RecordingEntryService(currentLocationResolver: locationProvider)
        self.captureController = RecordingCaptureController(
            session: session,
            locationProvider: locationProvider,
            hasLocationPermission: { [locationProvider] in
                locationProvider.authorizationStatus == .authorizedAlways
            }
        )
        self.notificationCoordinator = notificationCoordinator
        self.backgroundShell = RecordingBackgroundShell(
            session: session,
            captureController: captureController,
            hasNotificationPermission: { [notificationPermissionState] in
                notificationPermissionState.isGranted
            },
            hasLocationPermission: { [locationProvider] in
                locationProvider.authorizationStatus == .authorizedAlways
            },
            publishNotification: { [notificationCoordinator] in
                notificationCoordinator.publish($0)
            },
            clearNotification: { [notificationCoordinator] in
                notificationCoordinator.clear()
            }
        )
        captureController.onRecordingStateChange = { [weak self] in
            self?.backgroundShell.refreshNotificationIfNeeded()
        }
        notificationCoordinator.setActionHandler { [weak self] action in
            guard let self else {
                return
            }
            _ = await self.refreshNotificationPermission()
            _ = await self.backgroundShell.handle(action: action)
        }
    }

    func updateMapLocationContext(
        fallbackLocation: MapCurrentLocation?,
        hasLocationPermission: Bool
    ) {
        locationProvider.fallbackLocation = fallbackLocation
        locationProvider.hasLocationPermission = hasLocationPermission
    }

    func configureNotifications() {
        notificationCoordinator.configure()
    }

    func refreshLocationPermission() -> Bool {
        let isGranted = Self.isAuthorizedLocationStatus(locationProvider.authorizationStatus)
        locationProvider.hasLocationPermission = isGranted
        return isGranted
    }

    func refreshNotificationPermission() async -> Bool {
        let isGranted = await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: isAuthorizedNotificationStatus(settings.authorizationStatus))
            }
        }
        notificationPermissionState.isGranted = isGranted
        return isGranted
    }

    private static func isAuthorizedLocationStatus(_ status: CLAuthorizationStatus) -> Bool {
        status == .authorizedAlways || status == .authorizedWhenInUse
    }
}

private func isAuthorizedNotificationStatus(_ status: UNAuthorizationStatus) -> Bool {
    authorizedNotificationStatuses.contains(status)
}

enum RecordingRuntime {
    @MainActor
    static let shared = SharedRecordingRuntime()

    @MainActor
    static var session: RecordingSessionStore {
        shared.session
    }
}

@MainActor
private final class RecordingNotificationPermissionState {
    var isGranted = false
}
