import CoreLocation
import Foundation

@MainActor
final class MapCompassController: NSObject, CLLocationManagerDelegate {
    var onHeadingChange: ((Double) -> Void)?
    var onAvailabilityChange: ((Bool) -> Void)?

    private let locationManager = CLLocationManager()
    private(set) var isUpdating = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.headingFilter = kCLHeadingFilterNone
    }

    func startUpdatingHeading() {
        let isAvailable = CLLocationManager.headingAvailable()
        onAvailabilityChange?(isAvailable)
        guard isAvailable, !isUpdating else {
            return
        }
        locationManager.startUpdatingHeading()
        isUpdating = true
    }

    func stopUpdatingHeading() {
        guard isUpdating else {
            return
        }
        locationManager.stopUpdatingHeading()
        isUpdating = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        onAvailabilityChange?(true)
        guard let heading = MapCompassHeadingResolver.preferredHeadingDegrees(
            trueHeading: newHeading.trueHeading,
            magneticHeading: newHeading.magneticHeading,
            accuracy: newHeading.headingAccuracy
        ) else {
            return
        }
        onHeadingChange?(heading)
    }
}

enum MapCompassHeadingResolver {
    static func preferredHeadingDegrees(
        trueHeading: Double,
        magneticHeading: Double,
        accuracy: Double
    ) -> Double? {
        guard accuracy >= 0 else {
            return nil
        }
        if trueHeading.isFinite, trueHeading >= 0 {
            return MapBearingBoxState.normalizedHeading(trueHeading)
        }
        if magneticHeading.isFinite, magneticHeading >= 0 {
            return MapBearingBoxState.normalizedHeading(magneticHeading)
        }
        return nil
    }
}
