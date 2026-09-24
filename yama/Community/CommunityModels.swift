import Foundation

struct CommunityRegionFilter: Equatable, Sendable {
    let regionID: String
    let label: String
    let bbox: GeoJSONBoundingBox
}

struct CommunityAuthor: Equatable, Sendable {
    let userID: String
    let username: String?
    let displayName: String?
    let avatarPath: String?
}

struct CommunityListItem: Equatable, Sendable, Identifiable {
    let slug: String
    let title: String
    let description: String
    let updatedAt: String
    let bbox: GeoJSONBoundingBox?
    var author: CommunityAuthor? = nil

    var id: String { slug }
    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled plan" : title
    }
}

func resolveCommunityRegionFilter(
    onlineRegion: NavRegion?,
    offlineRegion: OfflineRegionListItem?
) -> CommunityRegionFilter? {
    if let onlineRegion,
       let bounds = onlineRegion.bounds {
        return CommunityRegionFilter(
            regionID: onlineRegion.id,
            label: onlineRegion.name,
            bbox: bounds.geoJSONBoundingBox
        )
    }

    if let offlineRegion {
        return CommunityRegionFilter(
            regionID: offlineRegion.sourceRegionID?.trimmedNonEmpty ?? offlineRegion.id,
            label: offlineRegion.userLabel,
            bbox: offlineRegion.bounds.geoJSONBoundingBox
        )
    }

    return nil
}

func toCommunityListItem(_ item: GeoJSONPublishedDocumentListItem) -> CommunityListItem {
    CommunityListItem(
        slug: item.slug,
        title: item.title,
        description: item.description,
        updatedAt: item.updatedAt,
        bbox: item.bbox,
        author: item.author.map(toCommunityAuthor)
    )
}

private func toCommunityAuthor(_ author: GeoJSONPublishedAuthor) -> CommunityAuthor {
    CommunityAuthor(
        userID: author.userID,
        username: author.username,
        displayName: author.displayName,
        avatarPath: author.avatarPath
    )
}

func communityAuthorLabel(_ author: CommunityAuthor?) -> String {
    guard let username = author?.username?.trimmedNonEmpty else {
        return "Yama user"
    }
    return "@\(username)"
}

func communityAuthorFallbackText(_ author: CommunityAuthor?) -> String {
    author?.displayName?.trimmedNonEmpty ??
        author?.username?.trimmedNonEmpty ??
        "Yama user"
}

func parsePublishedCanvasPayload(
    detail: GeoJSONPublishedDocumentDetail
) throws -> ImportedCanvasPayload {
    let payload = try DrawingGeoJSONBridge.importPublishedGeoJSON(
        detail.geoJSON,
        fallbackRegionID: nil
    )
    return ImportedCanvasPayload(
        drawings: payload.drawings,
        canvasName: detail.title.trimmedNonEmpty ?? payload.canvasName,
        canvasNotes: detail.description.trimmedNonEmpty ?? payload.canvasNotes,
        regionID: payload.regionID,
        skippedFeatureCount: payload.skippedFeatureCount
    )
}

func findOwnedPublishedSlugs(canvases: [SavedCanvas]) -> Set<String> {
    Set(canvases.compactMap { $0.publish.publishedSlug?.trimmedNonEmpty })
}

func canSavePublishedDocumentToLocal(
    slug: String,
    ownedPublishedSlugs: Set<String>
) -> Bool {
    !ownedPublishedSlugs.contains(slug.trimmingCharacters(in: .whitespacesAndNewlines))
}

func buildCommunityEmptyMessage(hasSearchQuery: Bool, hasRegionFilter: Bool) -> String {
    switch (hasSearchQuery, hasRegionFilter) {
    case (true, true):
        "No community plans matched current search and filters."
    case (false, true):
        "No community plans matched current filters."
    default:
        "No community plans matched current search."
    }
}

extension GeoJSONPublishedReportReason: CaseIterable {
    static var allCases: [GeoJSONPublishedReportReason] {
        [.spam, .offensive, .dangerous, .privacy, .copyright, .other]
    }
}

func communityReportReasonLabel(_ reason: GeoJSONPublishedReportReason) -> String {
    switch reason {
    case .spam:
        "Spam"
    case .offensive:
        "Offensive"
    case .dangerous:
        "Dangerous"
    case .privacy:
        "Privacy"
    case .copyright:
        "Copyright"
    case .other:
        "Other"
    }
}

private extension RegionBounds {
    var geoJSONBoundingBox: GeoJSONBoundingBox {
        GeoJSONBoundingBox(
            minLongitude: west,
            minLatitude: south,
            maxLongitude: east,
            maxLatitude: north
        )
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
