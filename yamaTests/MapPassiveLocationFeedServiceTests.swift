import Foundation
import Testing
@testable import yama

@MainActor
struct MapPassiveLocationFeedServiceTests {
    @Test func refreshSeedsLastKnownLocationAndStartsPassiveUpdates() async {
        let seed = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        )
        let update = MapCurrentLocation(
            latitude: -36.4,
            longitude: 148.2,
            timestamp: Date(timeIntervalSince1970: 101),
            capturedAtUptimeSeconds: 11,
            horizontalAccuracyMeters: 4,
            sourceDescription: "Core Location"
        )
        let provider = FakePassiveLocationProvider(lastKnownLocation: seed)
        let service = MapPassiveLocationFeedService(provider: provider)
        var receivedLocations: [MapCurrentLocation] = []
        var passiveStates: [MapPassiveLocationState] = []

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(),
            onLocation: { receivedLocations.append($0) },
            onPassiveLocationState: { passiveStates.append($0) },
            onFailure: {}
        )
        provider.emitUpdate(update)
        await Task.yield()

        #expect(provider.lastKnownLocationRequestCount == 1)
        #expect(provider.startRequestCount == 1)
        #expect(receivedLocations == [seed, update])
        #expect(passiveStates.last == MapPassiveLocationState(isHealthy: true))
    }

    @Test func refreshDoesNotStartWithoutPermission() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        let service = MapPassiveLocationFeedService(provider: provider)
        var passiveStates: [MapPassiveLocationState] = []

        await service.refresh(
            permission: .denied,
            passiveLocation: MapPassiveLocationState(isHealthy: true),
            onLocation: { _ in },
            onPassiveLocationState: { passiveStates.append($0) },
            onFailure: {}
        )

        #expect(provider.lastKnownLocationRequestCount == 0)
        #expect(provider.startRequestCount == 0)
        #expect(passiveStates == [MapPassiveLocationState()])
    }

    @Test func refreshSkipsStartWhileFeedIsActive() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        let service = MapPassiveLocationFeedService(provider: provider)

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )
        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: true),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )

        #expect(provider.startRequestCount == 1)
        #expect(provider.stopCount == 0)
    }

    @Test func failureStopsFeedSoRefreshCanRestartIt() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        let service = MapPassiveLocationFeedService(provider: provider)
        var passiveStates: [MapPassiveLocationState] = []
        var failureCount = 0

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(),
            onLocation: { _ in },
            onPassiveLocationState: { passiveStates.append($0) },
            onFailure: { failureCount += 1 }
        )
        provider.emitFailure()
        await Task.yield()

        #expect(provider.stopCount == 1)
        #expect(passiveStates.last == MapPassiveLocationState())
        #expect(failureCount == 1)

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )

        #expect(provider.startRequestCount == 2)
    }
}

@MainActor
private final class FakePassiveLocationProvider: MapPassiveLocationProviding {
    var lastKnownLocationValue: MapCurrentLocation?
    var lastKnownLocationRequestCount = 0
    var startRequestCount = 0
    var stopCount = 0

    private var onUpdate: ((MapCurrentLocation) -> Void)?
    private var onFailure: (() -> Void)?

    init(lastKnownLocation: MapCurrentLocation?) {
        self.lastKnownLocationValue = lastKnownLocation
    }

    func lastKnownLocation() async -> MapCurrentLocation? {
        lastKnownLocationRequestCount += 1
        return lastKnownLocationValue
    }

    func startPassiveUpdates(
        onUpdate: @escaping @Sendable (MapCurrentLocation) -> Void,
        onFailure: @escaping @Sendable () -> Void
    ) -> any MapPassiveLocationSubscription {
        startRequestCount += 1
        self.onUpdate = onUpdate
        self.onFailure = onFailure
        return FakePassiveLocationSubscription { [weak self] in
            self?.stopCount += 1
        }
    }

    func emitUpdate(_ location: MapCurrentLocation) {
        onUpdate?(location)
    }

    func emitFailure() {
        onFailure?()
    }
}

private final class FakePassiveLocationSubscription: MapPassiveLocationSubscription {
    private let onStop: () -> Void

    init(onStop: @escaping () -> Void) {
        self.onStop = onStop
    }

    func stop() {
        onStop()
    }
}
