import Foundation

struct MapPassiveLocationFeedConfiguration: Equatable, Sendable {
    let updateIntervalSeconds: TimeInterval
    let minimumDistanceMeters: Double

    init(
        updateIntervalSeconds: TimeInterval = 0.75,
        minimumDistanceMeters: Double = 2
    ) {
        self.updateIntervalSeconds = updateIntervalSeconds
        self.minimumDistanceMeters = minimumDistanceMeters
    }
}

protocol MapPassiveLocationSubscription: AnyObject {
    func stop()
}

protocol MapPassiveLocationProviding: AnyObject {
    func lastKnownLocation() async throws -> MapCurrentLocation?

    func startPassiveUpdates(
        configuration: MapPassiveLocationFeedConfiguration,
        onUpdate: @escaping @Sendable (MapCurrentLocation) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) throws -> any MapPassiveLocationSubscription
}

@MainActor
final class MapPassiveLocationFeedService {
    private let provider: any MapPassiveLocationProviding
    private let configuration: MapPassiveLocationFeedConfiguration

    private(set) var activeRestartToken: Int?
    private(set) var isRunning = false

    private var subscription: (any MapPassiveLocationSubscription)?

    init(
        provider: any MapPassiveLocationProviding,
        configuration: MapPassiveLocationFeedConfiguration? = nil
    ) {
        self.provider = provider
        self.configuration = configuration ?? MapPassiveLocationFeedConfiguration()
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

        if isRunning, activeRestartToken == passiveLocation.restartToken {
            return
        }

        stop()

        if let location = try? await provider.lastKnownLocation() {
            onLocation(location)
        }

        do {
            let healthyState = passiveLocation.markingHealthy()
            subscription = try provider.startPassiveUpdates(
                configuration: configuration,
                onUpdate: { location in
                    Task { @MainActor in
                        onPassiveLocationState(healthyState)
                        onLocation(location)
                    }
                },
                onFailure: { _ in
                    Task { @MainActor in
                        onPassiveLocationState(unhealthyState)
                        onFailure()
                    }
                }
            )
            activeRestartToken = passiveLocation.restartToken
            isRunning = true
            onPassiveLocationState(healthyState)
        } catch {
            onPassiveLocationState(unhealthyState)
            onFailure()
        }
    }

    func stop() {
        subscription?.stop()
        subscription = nil
        activeRestartToken = nil
        isRunning = false
    }
}
