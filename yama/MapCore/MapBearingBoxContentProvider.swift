import Foundation

struct MapBearingBoxLine: Equatable, Sendable {
    let text: String
    let copyText: String?
}

struct MapBearingBoxContent: Equatable, Sendable {
    let headingLine: String
    let mapLine: MapBearingBoxLine
    let mapElevationLine: String
    let locationLine: MapBearingBoxLine
    let locationElevationLine: String
}

struct MapBearingBoxDEMQueryRequest: Equatable, Sendable {
    let sourceID: String
    let latitude: Double
    let longitude: Double
}

protocol MapBearingBoxDEMQuerying: Sendable {
    func elevationMeters(for request: MapBearingBoxDEMQueryRequest) async -> Double?
}

struct PlaceholderMapBearingBoxDEMQueryService: MapBearingBoxDEMQuerying {
    func elevationMeters(for request: MapBearingBoxDEMQueryRequest) async -> Double? {
        nil
    }
}

enum MapBearingBoxContentProvider {
    static func content(
        bearingBoxState: MapBearingBoxState,
        locationState: MapLocationState
    ) -> MapBearingBoxContent {
        MapBearingBoxContent(
            headingLine: formatHeadingLine(bearingBoxState.compassHeadingDegrees),
            mapLine: formatMapLine(bearingBoxState.camera),
            mapElevationLine: formatElevationLine(bearingBoxState.mapElevationMeters),
            locationLine: formatLocationLine(locationState.currentLocation),
            locationElevationLine: formatLocationElevationLine(locationState.currentLocation)
        )
    }

    static func pendingDEMQueryRequest(
        bearingBoxState: MapBearingBoxState,
        rasterDEMSourceID: String?
    ) -> MapBearingBoxDEMQueryRequest? {
        guard bearingBoxState.isExpanded,
              let camera = bearingBoxState.camera else {
            return nil
        }
        let sourceID = rasterDEMSourceID?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sourceID, !sourceID.isEmpty else {
            return nil
        }
        return MapBearingBoxDEMQueryRequest(
            sourceID: sourceID,
            latitude: camera.latitude,
            longitude: camera.longitude
        )
    }

    static func formatHeadingLine(_ headingDegrees: Double) -> String {
        let normalized = MapBearingBoxState.normalizedHeading(headingDegrees)
        let degreesText = String(format: "%.1f°", normalized)
        return "\(cardinalDirection(for: normalized)) \(degreesText)"
    }

    static func formatMapLine(_ camera: SavedMapCamera?) -> MapBearingBoxLine {
        guard let camera else {
            return MapBearingBoxLine(text: "--", copyText: nil)
        }
        return MapBearingBoxLine(text: camera.bearingBoxMapText, copyText: camera.coordinateCopyText)
    }

    static func formatLocationLine(_ currentLocation: MapCurrentLocation?) -> MapBearingBoxLine {
        guard let currentLocation, currentLocation.hasResolvedProvider else {
            return MapBearingBoxLine(text: "--", copyText: nil)
        }
        return MapBearingBoxLine(text: currentLocation.coordinateCopyText, copyText: currentLocation.coordinateCopyText)
    }

    static func formatLocationElevationLine(_ currentLocation: MapCurrentLocation?) -> String {
        guard let currentLocation, currentLocation.hasResolvedProvider else {
            return "--"
        }
        return formatElevationLine(currentLocation.altitudeMeters)
    }

    static func formatElevationLine(_ elevationMeters: Double?) -> String {
        guard let elevationMeters else {
            return "--"
        }
        return String(format: "%.1f m", elevationMeters)
    }

    static func cardinalDirection(for headingDegrees: Double) -> String {
        let directions = [
            "N", "NNE", "NE", "ENE",
            "E", "ESE", "SE", "SSE",
            "S", "SSW", "SW", "WSW",
            "W", "WNW", "NW", "NNW"
        ]
        let normalized = MapBearingBoxState.normalizedHeading(headingDegrees)
        let index = Int((normalized + 11.25) / 22.5) % directions.count
        return directions[index]
    }
}
