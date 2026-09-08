import Foundation

struct CloudOnlyActivityRow: Equatable, Sendable, Identifiable {
    let activity: ActivityCloudSummary
    let inferredRegionID: String?
    let regionDisplayLabel: String?

    var id: String { activity.activityID }
}

enum LibraryActivityRow: Equatable, Identifiable {
    case local(LibraryRecordingRow)
    case cloud(CloudOnlyActivityRow)

    var id: String {
        switch self {
        case .local(let row): "local:\(row.recording.id)"
        case .cloud(let row): "cloud:\(row.id)"
        }
    }
}

struct LibraryActivityGroup: Equatable, Identifiable {
    let id: String
    let title: String
    let items: [LibraryActivityRow]
}

func resolveActivitySummaryRegionID(
    activity: ActivityCloudSummary,
    candidates: [MapRegionBoundsCandidate]
) -> String? {
    let point = activity.centroid.flatMap(activityPoint)
        ?? activity.bbox.flatMap(activityBoundingBoxCenter)
    guard let point else {
        return nil
    }
    return resolveRegionID(points: [point], candidates: candidates)
}

func activitySummaryGeometryKey(_ activity: ActivityCloudSummary) -> String {
    let values = [
        activity.activityID,
        activity.bbox.map { "\($0.minLongitude),\($0.minLatitude),\($0.maxLongitude),\($0.maxLatitude)" } ?? "",
        activity.centroid.map { "\($0.longitude),\($0.latitude)" } ?? ""
    ]
    return ActivitySyncStore().contentHash(Data(values.joined(separator: "|").utf8))
}

func activityRegionInferenceCandidates(regions: [NavRegion]) -> [MapRegionBoundsCandidate] {
    regions.compactMap { region in
        guard !region.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let bounds = region.bounds else {
            return nil
        }
        return MapRegionBoundsCandidate(regionID: region.id, bounds: bounds)
    }
}

func activityInferenceContextKey(candidates: [MapRegionBoundsCandidate]) -> String {
    let values = candidates.sorted { $0.regionID < $1.regionID }.map { candidate in
        "\(candidate.regionID)|\(candidate.bounds.north),\(candidate.bounds.east),\(candidate.bounds.south),\(candidate.bounds.west)"
    }
    return ActivitySyncStore().contentHash(Data(( ["activity-cloud-region-resolver-v2"] + values ).joined(separator: "\n").utf8))
}

func updatedActivityRemoteCache(
    existing: ActivityRemoteCache,
    activities: [ActivityCloudSummary],
    candidates: [MapRegionBoundsCandidate]?
) -> ActivityRemoteCache {
    let existingByID = existing.entries.reduce(into: [String: ActivityRemoteCacheEntry]()) { entries, entry in
        entries[entry.summary.activityID] = entry
    }
    guard let candidates else {
        return ActivityRemoteCache(
            inferenceContextKey: existing.inferenceContextKey,
            entries: activities.map { activity in
                let geometryKey = activitySummaryGeometryKey(activity)
                let inferredRegionID = existingByID[activity.activityID]?.geometryKey == geometryKey
                    ? existingByID[activity.activityID]?.inferredRegionID
                    : nil
                return ActivityRemoteCacheEntry(summary: activity, geometryKey: geometryKey, inferredRegionID: inferredRegionID)
            }
        )
    }

    let contextKey = activityInferenceContextKey(candidates: candidates)
    let entries = activities.map { activity in
        let geometryKey = activitySummaryGeometryKey(activity)
        let inferredRegionID = existing.inferenceContextKey == contextKey && existingByID[activity.activityID]?.geometryKey == geometryKey
            ? existingByID[activity.activityID]?.inferredRegionID
            : resolveActivitySummaryRegionID(activity: activity, candidates: candidates)
        return ActivityRemoteCacheEntry(summary: activity, geometryKey: geometryKey, inferredRegionID: inferredRegionID)
    }
    return ActivityRemoteCache(inferenceContextKey: contextKey, entries: entries)
}

func buildCloudOnlyActivityRows(
    activities: [ActivityCloudSummary],
    inferredRegionIDs: [String: String],
    regionLabelsByID: [String: String]
) -> [CloudOnlyActivityRow] {
    activities.map { activity in
        let regionID = normalizedLibraryRegionID(inferredRegionIDs[activity.activityID])
        return CloudOnlyActivityRow(
            activity: activity,
            inferredRegionID: regionID,
            regionDisplayLabel: regionID.map { resolveLibraryRegionDisplayLabel(regionID: $0, regionLabelsByID: regionLabelsByID) }
        )
    }
}

func activityInferredRegionIDs(entries: [ActivityRemoteCacheEntry]) -> [String: String] {
    entries.reduce(into: [:]) { regionIDs, entry in
        if let inferredRegionID = entry.inferredRegionID {
            regionIDs[entry.summary.activityID] = inferredRegionID
        }
    }
}

func buildActivityLibraryGroups(
    localGroups: [LibraryRegionGroup<LibraryRecordingRow>],
    cloudOnlyActivities: [CloudOnlyActivityRow]
) -> [LibraryActivityGroup] {
    var groups = Dictionary(uniqueKeysWithValues: localGroups.map { group in
        (group.regionID, (group.regionDisplayLabel, group.items.map(LibraryActivityRow.local)))
    })
    for activity in cloudOnlyActivities {
        let regionID = normalizedLibraryRegionID(activity.inferredRegionID) ?? "cloud-only"
        var group = groups[regionID] ?? (activity.regionDisplayLabel ?? "Cloud only", [])
        group.1.append(.cloud(activity))
        groups[regionID] = group
    }
    return groups.map { regionID, group in
        LibraryActivityGroup(
            id: regionID,
            title: group.0,
            items: group.1.sorted(by: libraryActivityRowTimestampDescending)
        )
    }
    .sorted {
        if $0.id == "cloud-only" { return false }
        if $1.id == "cloud-only" { return true }
        let comparison = $0.title.localizedCaseInsensitiveCompare($1.title)
        return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
    }
}


func libraryActivityRowTimestampDescending(_ lhs: LibraryActivityRow, _ rhs: LibraryActivityRow) -> Bool {
    let leftTimestamp = libraryActivityRowTimestamp(lhs)
    let rightTimestamp = libraryActivityRowTimestamp(rhs)
    if leftTimestamp != rightTimestamp {
        return leftTimestamp > rightTimestamp
    }
    return lhs.id < rhs.id
}

private func libraryActivityRowTimestamp(_ row: LibraryActivityRow) -> Date {
    switch row {
    case let .local(row):
        Date(timeIntervalSince1970: TimeInterval(row.createdAtEpochMilliseconds) / 1_000)
    case let .cloud(row):
        libraryDate(from: row.activity.createdAt) ?? .distantFuture
    }
}

private func activityBoundingBoxCenter(_ bbox: GeoJSONBoundingBox) -> GeoPoint? {
    guard bbox.minLongitude.isFinite, bbox.maxLongitude.isFinite,
          bbox.minLatitude.isFinite, bbox.maxLatitude.isFinite,
          (-90 ... 90).contains(bbox.minLatitude), (-90 ... 90).contains(bbox.maxLatitude),
          (-180 ... 180).contains(bbox.minLongitude), (-180 ... 180).contains(bbox.maxLongitude),
          bbox.minLatitude <= bbox.maxLatitude else {
        return nil
    }
    return GeoPoint(
        latitude: (bbox.minLatitude + bbox.maxLatitude) / 2,
        longitude: (bbox.minLongitude + bbox.maxLongitude) / 2
    )
}

private func activityPoint(_ coordinate: GeoJSONCoordinate) -> GeoPoint? {
    guard coordinate.latitude.isFinite, coordinate.longitude.isFinite,
          (-90 ... 90).contains(coordinate.latitude),
          (-180 ... 180).contains(coordinate.longitude) else {
        return nil
    }
    return GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
}
