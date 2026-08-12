import CoreLocation
import Foundation

@MainActor
final class MapLocationAuthorizationController: NSObject, CLLocationManagerDelegate {
    var onStatusChange: ((CLAuthorizationStatus) -> Void)?

    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
    }

    var authorizationStatus: CLAuthorizationStatus {
        locationManager.authorizationStatus
    }

    func requestWhenInUseAuthorization() {
        locationManager.requestWhenInUseAuthorization()
    }

    func requestAlwaysAuthorization() {
        locationManager.requestAlwaysAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onStatusChange?(manager.authorizationStatus)
    }
}
