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
        var failureCount = 0

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: false, restartToken: 0),
            onLocation: { receivedLocations.append($0) },
            onPassiveLocationState: { passiveStates.append($0) },
            onFailure: { failureCount += 1 }
        )
        provider.emitUpdate(update)
        await Task.yield()

        #expect(provider.lastKnownLocationRequestCount == 1)
        #expect(provider.startRequestCount == 1)
        #expect(provider.lastStartedConfiguration == MapPassiveLocationFeedConfiguration())
        #expect(receivedLocations == [seed, update])
        #expect(passiveStates.last == MapPassiveLocationState(isHealthy: true, restartToken: 0))
        #expect(failureCount == 0)
        #expect(service.isRunning)
        #expect(service.activeRestartToken == 0)
    }

    @Test func refreshDoesNotStartWithoutPermission() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        let service = MapPassiveLocationFeedService(provider: provider)
        var passiveStates: [MapPassiveLocationState] = []

        await service.refresh(
            permission: .denied,
            passiveLocation: MapPassiveLocationState(isHealthy: true, restartToken: 2),
            onLocation: { _ in },
            onPassiveLocationState: { passiveStates.append($0) },
            onFailure: {}
        )

        #expect(provider.lastKnownLocationRequestCount == 0)
        #expect(provider.startRequestCount == 0)
        #expect(passiveStates == [MapPassiveLocationState(isHealthy: false, restartToken: 2)])
        #expect(service.isRunning == false)
        #expect(service.activeRestartToken == nil)
    }

    @Test func refreshSkipsRestartWhenTokenIsUnchanged() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        let service = MapPassiveLocationFeedService(provider: provider)

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: false, restartToken: 3),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )
        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: true, restartToken: 3),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )

        #expect(provider.startRequestCount == 1)
        #expect(provider.stopCount == 0)
    }

    @Test func refreshRestartsWhenRestartTokenChanges() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        let service = MapPassiveLocationFeedService(provider: provider)

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: false, restartToken: 1),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )
        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: false, restartToken: 2),
            onLocation: { _ in },
            onPassiveLocationState: { _ in },
            onFailure: {}
        )

        #expect(provider.startRequestCount == 2)
        #expect(provider.stopCount == 1)
        #expect(service.activeRestartToken == 2)
    }

    @Test func refreshMarksFeedUnhealthyWhenStartFails() async {
        let provider = FakePassiveLocationProvider(lastKnownLocation: nil)
        provider.startError = TestError.failed
        let service = MapPassiveLocationFeedService(provider: provider)
        var passiveStates: [MapPassiveLocationState] = []
        var failureCount = 0

        await service.refresh(
            permission: .authorizedWhenInUse,
            passiveLocation: MapPassiveLocationState(isHealthy: false, restartToken: 4),
            onLocation: { _ in },
            onPassiveLocationState: { passiveStates.append($0) },
            onFailure: { failureCount += 1 }
        )

        #expect(passiveStates == [MapPassiveLocationState(isHealthy: false, restartToken: 4)])
        #expect(failureCount == 1)
        #expect(service.isRunning == false)
    }
}

private enum TestError: Error {
    case failed
}

@MainActor
private final class FakePassiveLocationProvider: MapPassiveLocationProviding {
    var lastKnownLocationValue: MapCurrentLocation?
    var startError: Error?
    var lastKnownLocationRequestCount = 0
    var startRequestCount = 0
    var stopCount = 0
    var lastStartedConfiguration: MapPassiveLocationFeedConfiguration?

    private var onUpdate: ((MapCurrentLocation) -> Void)?
    private var onFailure: ((Error) -> Void)?

    init(lastKnownLocation: MapCurrentLocation?) {
        self.lastKnownLocationValue = lastKnownLocation
    }

    func lastKnownLocation() async throws -> MapCurrentLocation? {
        lastKnownLocationRequestCount += 1
        return lastKnownLocationValue
    }

    func startPassiveUpdates(
        configuration: MapPassiveLocationFeedConfiguration,
        onUpdate: @escaping @Sendable (MapCurrentLocation) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) throws -> any MapPassiveLocationSubscription {
        if let startError {
            throw startError
        }
        startRequestCount += 1
        lastStartedConfiguration = configuration
        self.onUpdate = onUpdate
        self.onFailure = onFailure
        return FakePassiveLocationSubscription { [weak self] in
            self?.stopCount += 1
        }
    }

    func emitUpdate(_ location: MapCurrentLocation) {
        onUpdate?(location)
    }

    func emitFailure(_ error: Error) {
        onFailure?(error)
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
