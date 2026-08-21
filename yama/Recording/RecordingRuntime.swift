import CoreLocation
import Foundation
import UserNotifications

private let authorizedNotificationStatuses: Set<UNAuthorizationStatus> = [.authorized, .provisional, .ephemeral]

@MainActor
final class SharedRecordingRuntime {
    let session: RecordingSessionStore
    let locationProvider: MapScreenRecordingLocationProvider
    let barometricAltitudeProvider: CoreMotionRecordingBarometricAltitudeProvider
    let entryService: RecordingEntryService
    let captureController: RecordingCaptureController
    let notificationCoordinator: RecordingNotificationCoordinator
    let liveActivityCoordinator: RecordingLiveActivityCoordinator
    let backgroundShell: RecordingBackgroundShell

    private let notificationPermissionState = RecordingNotificationPermissionState()

    init() {
        let session = RecordingSessionStore.shared
        let locationProvider = MapScreenRecordingLocationProvider()
        let barometricAltitudeProvider = CoreMotionRecordingBarometricAltitudeProvider()
        self.session = session
        self.locationProvider = locationProvider
        self.barometricAltitudeProvider = barometricAltitudeProvider
        let notificationCoordinator = RecordingNotificationCoordinator()
        self.entryService = RecordingEntryService()
        self.captureController = RecordingCaptureController(
            session: session,
            locationProvider: locationProvider,
            barometricAltitudeProvider: barometricAltitudeProvider,
            hasLocationPermission: { [locationProvider] in
                locationProvider.authorizationStatus == .authorizedAlways
            }
        )
        self.notificationCoordinator = notificationCoordinator
        notificationCoordinator.clear()
        let liveActivityCoordinator = RecordingLiveActivityCoordinator(
            fallbackActivator: { [notificationCoordinator] in
                notificationCoordinator.activate()
            },
            fallbackPublisher: { [notificationCoordinator] in
                notificationCoordinator.publish($0)
            },
            fallbackDeactivator: { [notificationCoordinator] in
                notificationCoordinator.deactivate()
            },
            fallbackIsAvailable: { [notificationPermissionState] in
                notificationPermissionState.isGranted
            }
        )
        self.liveActivityCoordinator = liveActivityCoordinator
        self.backgroundShell = RecordingBackgroundShell(
            session: session,
            captureController: captureController,
            hasLocationPermission: { [locationProvider] in
                locationProvider.authorizationStatus == .authorizedAlways
            },
            presentationPublisher: liveActivityCoordinator
        )
        captureController.onRecordingStateChange = { [weak self] in
            Task {
                await self?.backgroundShell.refreshPresentationIfNeeded()
            }
        }
        RouteRecordingLiveActivityActionHandler.handler = { [weak self] action in
            guard let action = RecordingServiceAction(rawValue: action.rawValue) else {
                return
            }
            await self?.handleRecordingAction(action)
        }
    }

    func handleRecordingAction(_ action: RecordingServiceAction) async {
        _ = await refreshNotificationPermission()
        _ = await backgroundShell.handle(action: action)
    }

    func reconcileRecordingPresentation() async {
        await liveActivityCoordinator.reconcile(snapshot: session.currentSnapshot())
    }

    func refreshRecordingPresentation() async {
        await backgroundShell.refreshPresentationIfNeeded()
    }

    func updateMapLocationContext(
        fallbackLocation: MapCurrentLocation?,
        hasLocationPermission: Bool
    ) {
        locationProvider.fallbackLocation = fallbackLocation
        locationProvider.hasLocationPermission = hasLocationPermission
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
