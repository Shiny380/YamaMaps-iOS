import Foundation

struct MapSceneGeometryCameraTarget: Equatable, Sendable {
    let focusPoint: GeoPoint
    let bounds: RegionBounds?

    var shouldFitBounds: Bool {
        guard let bounds else {
            return false
        }
        return bounds.north != bounds.south || bounds.east != bounds.west
    }
}

struct MapSceneGeometryCameraRequest: Equatable, Sendable {
    let requestToken: Int
    let target: MapSceneGeometryCameraTarget
}

func resolveGeometryCameraTarget(points: [GeoPoint]) -> MapSceneGeometryCameraTarget? {
    guard let focusPoint = points.first else {
        return nil
    }

    let bounds = points.count < 2 ? nil : RegionBounds(
        north: points.map(\.latitude).max() ?? focusPoint.latitude,
        east: points.map(\.longitude).max() ?? focusPoint.longitude,
        south: points.map(\.latitude).min() ?? focusPoint.latitude,
        west: points.map(\.longitude).min() ?? focusPoint.longitude
    )

    return MapSceneGeometryCameraTarget(
        focusPoint: focusPoint,
        bounds: bounds
    )
}

func resolveRecordedRouteGeometryCameraTarget(
    routePoints: [RecordedTrackPoint]
) -> MapSceneGeometryCameraTarget? {
    resolveGeometryCameraTarget(
        points: routePoints.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude) }
    )
}

func resolveDrawingsGeometryCameraTarget(
    drawings: [MapDrawing]
) -> MapSceneGeometryCameraTarget? {
    resolveGeometryCameraTarget(
        points: drawings.flatMap(\.points)
    )
}
