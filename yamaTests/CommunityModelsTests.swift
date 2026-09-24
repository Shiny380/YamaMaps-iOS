import Foundation
import Testing
@testable import yama

struct CommunityModelsTests {
    @Test func resolveCommunityRegionFilterPrefersOnlineThenOffline() throws {
        let online = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let offline = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Offline One",
            bounds: RegionBounds(north: 5, east: 6, south: 4, west: 3),
            sourceRegionID: "region-2"
        )

        let resolvedOnline = try #require(resolveCommunityRegionFilter(onlineRegion: online, offlineRegion: offline))
        #expect(resolvedOnline.regionID == "region-1")
        #expect(resolvedOnline.label == "Region One")
        #expect(resolvedOnline.bbox == GeoJSONBoundingBox(minLongitude: 0, minLatitude: 1, maxLongitude: 3, maxLatitude: 2))

        let resolvedOffline = try #require(resolveCommunityRegionFilter(onlineRegion: nil, offlineRegion: offline))
        #expect(resolvedOffline.regionID == "region-2")
        #expect(resolvedOffline.label == "Offline One")
    }

    @Test func publishedListItemMapsAuthorProfile() throws {
        let item = toCommunityListItem(
            GeoJSONPublishedDocumentListItem(
                slug: "ridge",
                title: "Ridge",
                description: "Description",
                sizeBytes: 256,
                bbox: nil,
                centroid: nil,
                createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-02T00:00:00Z",
                author: GeoJSONPublishedAuthor(
                    userID: "user-1",
                    username: "dan",
                    displayName: "Daniel",
                    avatarPath: "user-1/avatar.webp"
                )
            )
        )

        #expect(item.author?.userID == "user-1")
        #expect(publishedAuthorDisplayName(item.author) == "Daniel")
        #expect(publishedAuthorUsername(item.author) == "@dan")
        #expect(publishedAuthorFallbackText(item.author) == "Daniel")
        #expect(publishedAuthorDisplayName(nil) == "Yama user")
        #expect(publishedAuthorUsername(nil) == nil)
        #expect(publishedAuthorFallbackText(nil) == "Yama user")
    }

    @Test func parsePublishedCanvasPayloadUsesPublishedTitleAndDescription() throws {
        let payload = try parsePublishedCanvasPayload(detail: GeoJSONPublishedDocumentDetail(
            slug: "slug-1",
            title: "Published title",
            description: "Published notes",
            sizeBytes: 512,
            bbox: nil,
            centroid: nil,
            visibility: .public,
            moderationStatus: nil,
            reportCount: nil,
            createdAt: nil,
            updatedAt: nil,
            geoJSON: samplePublishedGeoJSON()
        ))

        #expect(payload.regionID == "region-42")
        #expect(payload.canvasName == "Published title")
        #expect(payload.canvasNotes == "Published notes")
        #expect(payload.drawings.count == 1)
    }

    @Test func findOwnedPublishedSlugsBlocksSavingOwnPublishedDocuments() {
        let owned = findOwnedPublishedSlugs(canvases: [
            SavedCanvas(
                id: "canvas-1",
                userID: "user-1",
                regionID: "region-1",
                info: CanvasInfo(title: "One", notes: ""),
                createdAtEpochMilliseconds: 1,
                updatedAtEpochMilliseconds: 2,
                drawings: [],
                publish: SavedCanvasPublishState(publishedDocumentID: "published-1", publishedSlug: "slug-1")
            )
        ])

        #expect(owned == ["slug-1"])
        #expect(canSavePublishedDocumentToLocal(slug: "slug-1", ownedPublishedSlugs: owned) == false)
        #expect(canSavePublishedDocumentToLocal(slug: "slug-2", ownedPublishedSlugs: owned))
    }
}

private func samplePublishedGeoJSON() -> String {
    """
    {
      "type": "FeatureCollection",
      "metadata": { "regionId": "region-42", "canvasName": "Imported name", "notes": "Imported notes" },
      "features": [
        {
          "type": "Feature",
          "id": "poi-1",
          "geometry": { "type": "Point", "coordinates": [145.0, -37.0] },
          "properties": { "mode": "POI", "colorHex": "#FF3B30" }
        }
      ]
    }
    """
}
