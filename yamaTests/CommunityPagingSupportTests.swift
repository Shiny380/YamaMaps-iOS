import Testing
@testable import yama

struct CommunityPagingSupportTests {
    @Test func buildCommunityListQueryTrimsTitleAndConditionallyUsesRegionFilter() throws {
        let filter = CommunityRegionFilter(
            regionID: "region-1",
            label: "Region One",
            bbox: GeoJSONBoundingBox(minLongitude: 1, minLatitude: 2, maxLongitude: 3, maxLatitude: 4)
        )

        let withFilter = try buildCommunityListQuery(
            titleQuery: "  trail  ",
            useRegionFilter: true,
            currentRegionFilter: filter,
            limit: 15,
            offset: 30
        )
        #expect(withFilter.title == "trail")
        #expect(withFilter.bbox == filter.bbox)
        #expect(withFilter.limit == 15)
        #expect(withFilter.offset == 30)

        let withoutFilter = try buildCommunityListQuery(
            titleQuery: "   ",
            useRegionFilter: false,
            currentRegionFilter: filter
        )
        #expect(withoutFilter.title == nil)
        #expect(withoutFilter.bbox == nil)
    }

    @Test func buildCommunityListPageStopsAtTerminalPage() {
        let firstPage = buildCommunityListPage(
            response: GeoJSONPublishedDocumentListResponse(
                documents: [sampleItem(slug: "a"), sampleItem(slug: "b")],
                limit: 2,
                offset: 0
            ),
            requestedLimit: 2,
            requestedOffset: 0
        )
        #expect(firstPage.items.count == 2)
        #expect(firstPage.nextOffset == 2)

        let terminalPage = buildCommunityListPage(
            response: GeoJSONPublishedDocumentListResponse(
                documents: [sampleItem(slug: "c")],
                limit: 2,
                offset: 2
            ),
            requestedLimit: 2,
            requestedOffset: 2
        )
        #expect(terminalPage.nextOffset == nil)
    }
}

private func sampleItem(slug: String) -> GeoJSONPublishedDocumentListItem {
    GeoJSONPublishedDocumentListItem(
        slug: slug,
        title: "Title \(slug)",
        description: "Description",
        sizeBytes: 256,
        bbox: nil,
        centroid: nil,
        createdAt: "2026-01-01T00:00:00Z",
        updatedAt: "2026-01-02T00:00:00Z"
    )
}
