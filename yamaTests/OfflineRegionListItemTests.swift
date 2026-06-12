import Foundation
import Testing
@testable import yama

struct OfflineRegionListItemTests {
    @Test func visibilitySplitKeepsHiddenRegionsOutOfVisibleList() {
        let visible = OfflineRegionListItem(
            id: "visible-1",
            userLabel: "Visible",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1)
        )
        let hidden = OfflineRegionListItem(
            id: "hidden-1",
            userLabel: "Hidden",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            sourceRegionID: "source-1",
            isDefaultRegion: true,
            isHidden: true
        )

        let split = OfflineRegionVisibilitySplit(regions: [visible, hidden])

        #expect(split.all == [visible, hidden])
        #expect(split.visible == [visible])
        #expect(split.hidden == [hidden])
    }

    @Test func selectedTargetPreservesConcreteAndCanonicalIDs() {
        let item = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Pack",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            sourceRegionID: "source-1",
            metadataJSON: "{\"region_id\":\"pack-1\"}",
            styleURI: "https://example.com/style.json"
        )

        let target = item.selectedTarget

        #expect(target?.offlineRegionID == "pack-1")
        #expect(target?.sourceRegionID == "source-1")
        #expect(target?.metadataJSON == "{\"region_id\":\"pack-1\"}")
        #expect(target?.styleURI == "https://example.com/style.json")
    }
}
