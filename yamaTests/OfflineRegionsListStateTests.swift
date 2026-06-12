import Testing
@testable import yama

struct OfflineRegionsListStateTests {
    @Test func beginRenamingSeedsCurrentLabel() {
        let region = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Alpine Bowl",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
        )
        let state = OfflineRegionsListState(regions: [region])

        let renamed = state.beginRenaming(region)

        #expect(renamed.pendingRenameRegionID == "pack-1")
        #expect(renamed.renameText == "Alpine Bowl")
        #expect(renamed.pendingRenameRegion == region)
    }

    @Test func trimmedBlankRenameCannotConfirm() {
        let region = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Alpine Bowl",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
        )
        let state = OfflineRegionsListState(regions: [region])
            .beginRenaming(region)
            .updateRenameText("   ")

        #expect(state.canConfirmRename == false)
    }

    @Test func dismissingRenameClearsPendingState() {
        let region = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Alpine Bowl",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
        )
        let state = OfflineRegionsListState(regions: [region])
            .beginRenaming(region)
            .dismissingRename()

        #expect(state.pendingRenameRegionID == nil)
        #expect(state.renameText == "")
    }
}
