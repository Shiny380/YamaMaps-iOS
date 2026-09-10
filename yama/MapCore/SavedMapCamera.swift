import Foundation

struct SavedMapCamera: Equatable, Sendable, Codable {
    let latitude: Double
    let longitude: Double
    let zoom: Double
    let bearing: Double
    let pitch: Double
}

extension SavedMapCamera {
    var coordinateCopyText: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }

    var bearingBoxMapText: String {
        "\(coordinateCopyText) (\(String(format: "%.2f", zoom)))"
    }

    func recentered(on location: MapCurrentLocation, bearing: Double? = nil) -> SavedMapCamera {
        SavedMapCamera(
            latitude: location.latitude,
            longitude: location.longitude,
            zoom: zoom,
            bearing: bearing ?? self.bearing,
            pitch: pitch
        )
    }
}
