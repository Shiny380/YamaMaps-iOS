import CoreLocation
import Foundation

@MainActor
final class MapScreenPassiveLocationProvider: NSObject, MapPassiveLocationProviding, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private var subscription: CLLocationManagerPassiveSubscription?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
    }

    func lastKnownLocation() async -> MapCurrentLocation? {
        locationManager.location.map { MapCurrentLocation(location: $0, sourceDescription: "Core Location") }
    }

    func startPassiveUpdates(
        onUpdate: @escaping @Sendable (MapCurrentLocation) -> Void,
        onFailure: @escaping @Sendable () -> Void
    ) -> any MapPassiveLocationSubscription {
        let subscription = CLLocationManagerPassiveSubscription { [weak self] in
            self?.locationManager.stopUpdatingLocation()
            self?.subscription = nil
        }
        subscription.onUpdate = onUpdate
        subscription.onFailure = onFailure
        self.subscription = subscription
        locationManager.startUpdatingLocation()
        return subscription
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            return
        }
        subscription?.onUpdate?(MapCurrentLocation(location: location, sourceDescription: "Core Location"))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard (error as? CLError)?.code != .locationUnknown else {
            return
        }
        subscription?.onFailure?()
    }
}

private final class CLLocationManagerPassiveSubscription: MapPassiveLocationSubscription {
    let onStop: () -> Void
    var onUpdate: (@Sendable (MapCurrentLocation) -> Void)?
    var onFailure: (@Sendable () -> Void)?

    init(onStop: @escaping () -> Void) {
        self.onStop = onStop
    }

    func stop() {
        onStop()
    }
}
