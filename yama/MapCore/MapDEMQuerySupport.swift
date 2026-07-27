import Foundation
#if canImport(CoreLocation)
import CoreLocation
#endif
#if canImport(MapLibre)
import MapLibre
#endif

struct MapDEMQueryRequest: Equatable, Sendable {
    let sourceID: String
    let latitude: Double
    let longitude: Double
}

protocol MapDEMQuerying {
    func elevationMeters(for request: MapDEMQueryRequest) -> Double?
}

struct PlaceholderMapDEMQueryService: MapDEMQuerying {
    func elevationMeters(for request: MapDEMQueryRequest) -> Double? {
        nil
    }
}

func normalizeMapDEMStyleURLString(_ value: String?) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
        return nil
    }
    return trimmed
}

func resolvePreferredRasterDEMSourceID(
    tileSources: [String: TileSource],
    layerGroups: [String: LayerGroup],
    preferredSourceIDs: [String] = []
) -> String? {
    resolvePreferredRasterDEMSource(
        tileSources: tileSources,
        layerGroups: layerGroups,
        preferredSourceIDs: preferredSourceIDs
    )?.id
}

func resolvePreferredRasterDEMSource(
    tileSources: [String: TileSource],
    layerGroups: [String: LayerGroup],
    preferredSourceIDs: [String] = []
) -> TileSource? {
    let normalizedPreferredSourceIDs = Set(
        preferredSourceIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    )
    let visibleLayerIDs = Set(
        layerGroups.values
            .filter(\.visible)
            .flatMap { $0.layers.map(\.id) }
    )

    let candidates = tileSources.values
        .filter { $0.type == "raster-dem" }
        .map { source in
            RasterDEMCandidate(
                source: source,
                isPreferred: normalizedPreferredSourceIDs.contains(source.id),
                visibleLayerCount: source.layers.reduce(into: 0) { partial, layer in
                    if visibleLayerIDs.contains(layer.id) {
                        partial += 1
                    }
                }
            )
        }
        .sorted(by: sortRasterDEMCandidates)

    return candidates.first?.source
}

private struct RasterDEMCandidate {
    let source: TileSource
    let isPreferred: Bool
    let visibleLayerCount: Int

    var hasVisibleLayer: Bool {
        visibleLayerCount > 0
    }
}

private func sortRasterDEMCandidates(_ lhs: RasterDEMCandidate, _ rhs: RasterDEMCandidate) -> Bool {
    if lhs.isPreferred != rhs.isPreferred {
        return lhs.isPreferred && !rhs.isPreferred
    }
    if lhs.hasVisibleLayer != rhs.hasVisibleLayer {
        return lhs.hasVisibleLayer && !rhs.hasVisibleLayer
    }
    if lhs.visibleLayerCount != rhs.visibleLayerCount {
        return lhs.visibleLayerCount > rhs.visibleLayerCount
    }

    let labelComparison = lhs.source.label.localizedCaseInsensitiveCompare(rhs.source.label)
    if labelComparison != .orderedSame {
        return labelComparison == .orderedAscending
    }

    return lhs.source.id.localizedCaseInsensitiveCompare(rhs.source.id) == .orderedAscending
}

#if canImport(CoreLocation) && canImport(MapLibre)
@MainActor
final class MapLibreMapViewDEMQueryService: MapDEMQuerying {
    weak var mapView: MLNMapView?

    init(mapView: MLNMapView? = nil) {
        self.mapView = mapView
    }

    func elevationMeters(for request: MapDEMQueryRequest) -> Double? {
        elevationMeters(
            sourceID: request.sourceID,
            latitude: request.latitude,
            longitude: request.longitude
        )
    }

    func elevationMeters(sourceID: String, latitude: Double, longitude: Double) -> Double? {
        guard let mapView else {
            return nil
        }

        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            return nil
        }

        return mapView
            .elevation(at: coordinate, fromRasterDEMSourceWithIdentifier: sourceID)?
            .doubleValue
    }
}
#endif
