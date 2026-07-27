import Foundation

let communityPageSize = 15

struct CommunityPublishedQuery: Equatable, Sendable {
    let title: String?
    let bbox: GeoJSONBoundingBox?
}

struct CommunityListPage: Equatable, Sendable {
    let items: [CommunityListItem]
    let nextOffset: Int?
}

func buildCommunityListQuery(
    titleQuery: String,
    useRegionFilter: Bool,
    currentRegionFilter: CommunityRegionFilter?,
    limit: Int = communityPageSize,
    offset: Int = 0
) throws -> GeoJSONPublishedListQuery {
    try GeoJSONPublishedListQuery(
        title: titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
        bbox: useRegionFilter ? currentRegionFilter?.bbox : nil,
        limit: limit,
        offset: offset
    )
}

func buildCommunityListPage(
    response: GeoJSONPublishedDocumentListResponse,
    requestedLimit: Int,
    requestedOffset: Int
) -> CommunityListPage {
    let pageSize = response.limit > 0 ? response.limit : requestedLimit
    let items = response.documents.map(toCommunityListItem)
    let nextOffset: Int? = items.count < pageSize ? nil : requestedOffset + items.count
    return CommunityListPage(items: items, nextOffset: nextOffset)
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
