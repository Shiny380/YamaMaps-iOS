import Foundation

protocol MapPassiveLocationSubscription: AnyObject {
    func stop()
}

protocol MapPassiveLocationProviding: AnyObject {
    func lastKnownLocation() async -> MapCurrentLocation?

    func startPassiveUpdates(
        onUpdate: @escaping @Sendable (MapCurrentLocation) -> Void,
        onFailure: @escaping @Sendable () -> Void
    ) -> any MapPassiveLocationSubscription
}

@MainActor
final class MapPassiveLocationFeedService {
    private let provider: any MapPassiveLocationProviding
    private var subscription: (any MapPassiveLocationSubscription)?

    init(provider: any MapPassiveLocationProviding) {
        self.provider = provider
    }

    func refresh(
        permission: MapLocationPermissionState,
        passiveLocation: MapPassiveLocationState,
        onLocation: @escaping @MainActor (MapCurrentLocation) -> Void,
        onPassiveLocationState: @escaping @MainActor (MapPassiveLocationState) -> Void,
        onFailure: @escaping @MainActor () -> Void
    ) async {
        let unhealthyState = passiveLocation.markingFailure()

        guard permission.isAuthorized else {
            stop()
            onPassiveLocationState(unhealthyState)
            return
        }

        guard subscription == nil else {
            return
        }

        if let location = await provider.lastKnownLocation() {
            onLocation(location)
        }

        let healthyState = passiveLocation.markingHealthy()
        subscription = provider.startPassiveUpdates(
            onUpdate: { location in
                Task { @MainActor in
                    onPassiveLocationState(healthyState)
                    onLocation(location)
                }
            },
            onFailure: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.stop()
                    onPassiveLocationState(unhealthyState)
                    onFailure()
                }
            }
        )
        onPassiveLocationState(healthyState)
    }

    func stop() {
        subscription?.stop()
        subscription = nil
    }
}
