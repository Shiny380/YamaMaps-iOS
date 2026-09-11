import Foundation

struct MapRegionBoundsCandidate: Equatable, Sendable {
    let regionID: String
    let bounds: RegionBounds
}

struct PlanRegionResolver: Sendable {
    private let exactRegionIDs: [String: String]
    private let candidates: [MapRegionBoundsCandidate]

    init(exactRegionIDs: [String: String], candidates: [MapRegionBoundsCandidate]) {
        self.exactRegionIDs = exactRegionIDs
        self.candidates = candidates
    }

    func resolve(storedRegionID: String, drawings: [MapDrawing]) -> String? {
        resolvePlanRegionID(
            exactRegionID: exactRegionIDs[storedRegionID.trimmingCharacters(in: .whitespacesAndNewlines)],
            points: drawings.flatMap(\.points),
            candidates: candidates
        )
    }
}

func resolvePlanRegionID(
    exactRegionID: String?,
    points: [GeoPoint],
    candidates: [MapRegionBoundsCandidate]
) -> String? {
    if let exactRegionID {
        return exactRegionID
    }
    guard !points.isEmpty else {
        return nil
    }

    return resolveRegionID(points: points, candidates: candidates)
}

func resolveRegionID(
    points: [GeoPoint],
    candidates: [MapRegionBoundsCandidate]
) -> String? {
    guard !points.isEmpty else {
        return nil
    }

    let matches = candidates.filter { candidate in
        candidate.bounds.isValid && points.allSatisfy {
            candidate.bounds.contains(latitude: $0.latitude, longitude: $0.longitude)
        }
    }
    guard let smallestMatch = matches.min(by: { boundsArea($0.bounds) < boundsArea($1.bounds) }) else {
        return nil
    }

    let smallestArea = boundsArea(smallestMatch.bounds)
    guard matches.filter({ boundsArea($0.bounds) == smallestArea }).count == 1 else {
        return nil
    }

    return smallestMatch.regionID
}

private func boundsArea(_ bounds: RegionBounds) -> Double {
    let longitudeSpan = bounds.west <= bounds.east
        ? bounds.east - bounds.west
        : 360 - bounds.west + bounds.east
    return (bounds.north - bounds.south) * longitudeSpan
}
