import Foundation

func geoJSONSummaryGeometryKey(_ summary: GeoJSONPrivateDocumentListItem) -> String {
    let values = [
        summary.documentID,
        summary.bbox.map { "\($0.minLongitude),\($0.minLatitude),\($0.maxLongitude),\($0.maxLatitude)" } ?? "",
        summary.centroid.map { "\($0.longitude),\($0.latitude)" } ?? ""
    ]
    return ActivitySyncStore().contentHash(Data(values.joined(separator: "|").utf8))
}

func geoJSONInferenceContextKey(candidates: [MapRegionBoundsCandidate]) -> String {
    let values = candidates.sorted { $0.regionID < $1.regionID }.map { candidate in
        "\(candidate.regionID)|\(candidate.bounds.north),\(candidate.bounds.east),\(candidate.bounds.south),\(candidate.bounds.west)"
    }
    return ActivitySyncStore().contentHash(Data(values.joined(separator: "\n").utf8))
}

func resolveGeoJSONSummaryRegionID(
    summary: GeoJSONPrivateDocumentListItem,
    candidates: [MapRegionBoundsCandidate]
) -> String? {
    let coordinate = summary.centroid ?? summary.bbox.map {
        GeoJSONCoordinate(
            longitude: ($0.minLongitude + $0.maxLongitude) / 2,
            latitude: ($0.minLatitude + $0.maxLatitude) / 2
        )
    }
    guard let coordinate, isValidGeoJSONSummaryCoordinate(coordinate) else {
        return nil
    }
    return resolveRegionID(
        points: [GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)],
        candidates: candidates
    )
}

func geoJSONRegionBoundsCandidates(root: NavRegion?) -> [MapRegionBoundsCandidate] {
    guard let root else { return [] }
    var candidates: [MapRegionBoundsCandidate] = []
    func visit(_ region: NavRegion) {
        if let bounds = region.bounds {
            candidates.append(MapRegionBoundsCandidate(regionID: region.id, bounds: bounds))
        }
        region.subRegions.forEach(visit)
    }
    visit(root)
    return candidates
}

func updatedGeoJSONRemoteCache(
    existing: GeoJSONRemoteCache,
    summaries: [GeoJSONPrivateDocumentListItem],
    candidates: [MapRegionBoundsCandidate]
) -> GeoJSONRemoteCache {
    let existingByID = Dictionary(uniqueKeysWithValues: existing.entries.map { ($0.summary.documentID, $0) })
    let candidatesByID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.regionID, $0) })
    guard !candidates.isEmpty else {
        return GeoJSONRemoteCache(
            inferenceContextKey: existing.inferenceContextKey,
            entries: summaries.map { summary in
                let geometryKey = geoJSONSummaryGeometryKey(summary)
                guard let cached = existingByID[summary.documentID], cached.geometryKey == geometryKey else {
                    return GeoJSONRemoteCacheEntry(
                        summary: summary,
                        geometryKey: geometryKey,
                        inferredRegionID: nil,
                        isRegionUnmatched: true
                    )
                }
                return GeoJSONRemoteCacheEntry(
                    summary: summary,
                    geometryKey: geometryKey,
                    inferredRegionID: cached.inferredRegionID,
                    isRegionUnmatched: cached.isRegionUnmatched,
                    regionCatalogFingerprint: cached.regionCatalogFingerprint,
                    inferredRegionBoundsFingerprint: cached.inferredRegionBoundsFingerprint
                )
            }
        )
    }

    let catalogFingerprint = geoJSONInferenceContextKey(candidates: candidates)
    let entries = summaries.map { summary in
        let geometryKey = geoJSONSummaryGeometryKey(summary)
        let cached = existingByID[summary.documentID]
        if let cached, cached.geometryKey == geometryKey {
            if cached.isRegionUnmatched, cached.regionCatalogFingerprint == catalogFingerprint {
                return GeoJSONRemoteCacheEntry(
                    summary: summary,
                    geometryKey: geometryKey,
                    inferredRegionID: nil,
                    isRegionUnmatched: true,
                    regionCatalogFingerprint: catalogFingerprint
                )
            }
            if let regionID = cached.inferredRegionID,
               let candidate = candidatesByID[regionID],
               cached.inferredRegionBoundsFingerprint == geoJSONRegionBoundsFingerprint(candidate) {
                return GeoJSONRemoteCacheEntry(
                    summary: summary,
                    geometryKey: geometryKey,
                    inferredRegionID: regionID,
                    isRegionUnmatched: false,
                    regionCatalogFingerprint: catalogFingerprint,
                    inferredRegionBoundsFingerprint: geoJSONRegionBoundsFingerprint(candidate)
                )
            }
        }

        let inferredRegionID = resolveGeoJSONSummaryRegionID(summary: summary, candidates: candidates)
        let inferredBoundsFingerprint = inferredRegionID.flatMap { candidatesByID[$0] }.map(geoJSONRegionBoundsFingerprint)
        return GeoJSONRemoteCacheEntry(
            summary: summary,
            geometryKey: geometryKey,
            inferredRegionID: inferredRegionID,
            isRegionUnmatched: inferredRegionID == nil,
            regionCatalogFingerprint: catalogFingerprint,
            inferredRegionBoundsFingerprint: inferredBoundsFingerprint
        )
    }
    return GeoJSONRemoteCache(inferenceContextKey: catalogFingerprint, entries: entries)
}

private func geoJSONRegionBoundsFingerprint(_ candidate: MapRegionBoundsCandidate) -> String {
    ActivitySyncStore().contentHash(Data(
        "\(candidate.regionID)|\(candidate.bounds.north),\(candidate.bounds.east),\(candidate.bounds.south),\(candidate.bounds.west)".utf8
    ))
}

private func isValidGeoJSONSummaryCoordinate(_ coordinate: GeoJSONCoordinate) -> Bool {
    coordinate.latitude.isFinite && coordinate.longitude.isFinite &&
        (-90 ... 90).contains(coordinate.latitude) &&
        (-180 ... 180).contains(coordinate.longitude)
}
