import CoreLocation
import Foundation
import Testing
@testable import yama

struct RecordingLocationProviderTests {
    @Test func recordingMapCurrentLocationPreservesProviderMetadataForFreshnessChecks() {
        let location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: -36.85, longitude: 174.76),
            altitude: 15,
            horizontalAccuracy: 8,
            verticalAccuracy: 10,
            course: 0,
            speed: 0,
            timestamp: Date()
        )

        let currentLocation = recordingMapCurrentLocation(location)

        #expect(currentLocation.sourceDescription == "CoreLocation")
        #expect(currentLocation.horizontalAccuracyMeters == 8)
        #expect(currentLocation.capturedAtUptimeSeconds != nil)
    }
}
