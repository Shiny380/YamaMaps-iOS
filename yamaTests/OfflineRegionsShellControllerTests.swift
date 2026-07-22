import Foundation
import Testing
@testable import yama

@MainActor
struct OfflineRegionsShellControllerTests {
    @Test func refreshOfflineRegionsUsesSnapshotLoader() async {
        let regions = [
            OfflineRegionListItem(
                id: "pack-1",
                userLabel: "Visible Pack",
                bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
            )
        ]
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: OfflineRegionsShellStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            currentOfflineRegions: { regions }
        )

        await controller.refreshOfflineRegions()

        #expect(controller.offlineRegions == regions)
    }

    @Test func observesOfflineRegionUpdatesAfterInitialRefresh() async {
        let initialRegions = [
            OfflineRegionListItem(
                id: "pack-1",
                userLabel: "Visible Pack",
                bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
                downloadPercent: 25
            )
        ]
        let updatedRegions = [
            OfflineRegionListItem(
                id: "pack-1",
                userLabel: "Visible Pack",
                bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
                downloadPercent: nil
            )
        ]
        let updates = OfflineRegionsShellTestUpdatesStream()
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: OfflineRegionsShellStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            currentOfflineRegions: { initialRegions },
            observeOfflineRegions: { updates.makeStream() }
        )

        await controller.refreshOfflineRegions()
        #expect(controller.offlineRegions == initialRegions)

        await updates.waitForSubscription()
        updates.yield(updatedRegions)
        await waitUntil { controller.offlineRegions == updatedRegions }
        #expect(controller.offlineRegions == updatedRegions)
    }

    @Test func openingOfflineRegionFromRegionsSelectsTargetAndShowsMap() throws {
        let region = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Visible Pack",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
            sourceRegionID: "source-1",
            metadataJSON: #"{"region_id":"pack-1","source_region_id":"source-1"}"#,
            styleURI: "https://example.com/offline.json"
        )
        let target = try #require(region.selectedTarget)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: OfflineRegionsShellStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(MainMenuTab.library)
        controller.openOfflineRegionFromRegions(region)

        #expect(controller.activeShellRoute == AppShellRoute.map)
        #expect(controller.mapReturnTab == MainMenuTab.library)
        #expect(controller.selectedTarget == SelectedMapTarget.offline(target))
    }

    @Test func renameOfflineRegionFromRegionsReplacesVisibleRows() async {
        let original = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Old Name",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
        )
        let renamed = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "New Name",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: OfflineRegionsShellStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            currentOfflineRegions: { [original] },
            renameOfflineRegion: { region, requestedName in
                #expect(region == original)
                #expect(requestedName == " New Name ")
                return [renamed]
            }
        )

        await controller.refreshOfflineRegions()
        let didRename = await controller.renameOfflineRegionFromRegions(original, requestedName: " New Name ")

        #expect(didRename)
        #expect(controller.offlineRegions == [renamed])
    }

    @Test func renameOfflineRegionFromRegionsReturnsFalseOnFailure() async {
        let original = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Old Name",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: OfflineRegionsShellStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            currentOfflineRegions: { [original] },
            renameOfflineRegion: { _, _ in
                throw OfflineRegionsShellTestError.renameFailed
            }
        )

        await controller.refreshOfflineRegions()
        let didRename = await controller.renameOfflineRegionFromRegions(original, requestedName: " New Name ")

        #expect(!didRename)
        #expect(controller.offlineRegions == [original])
        #expect(controller.errorMessage == "Failed to rename offline region")
    }

    @Test func deletingSelectedOfflineRegionClearsSelection() async throws {
        let region = OfflineRegionListItem(
            id: "pack-1",
            userLabel: "Visible Pack",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
            sourceRegionID: "source-1",
            metadataJSON: #"{"region_id":"pack-1","source_region_id":"source-1"}"#,
            styleURI: "https://example.com/offline.json"
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: OfflineRegionsShellStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            currentOfflineRegions: { [region] },
            deleteOfflineRegion: { deletedRegion in
                #expect(deletedRegion == region)
                return []
            }
        )

        await controller.refreshOfflineRegions()
        controller.selectTarget(SelectedMapTarget.offline(try #require(region.selectedTarget)))

        await controller.deleteOfflineRegionFromRegions(region)

        #expect(controller.offlineRegions.isEmpty)
        #expect(controller.selectedTarget == nil)
    }

    private func waitUntil(
        attempts: Int = 20,
        condition: @escaping @MainActor () -> Bool
    ) async {
        for _ in 0..<attempts where !condition() {
            await Task.yield()
        }
    }
}

private enum OfflineRegionsShellTestError: Error {
    case renameFailed
}

private final class OfflineRegionsShellStubMapSessionStore: MapSessionStoring {
    private(set) var snapshot: MapSessionSnapshot?

    init(snapshot: MapSessionSnapshot?) {
        self.snapshot = snapshot
    }

    func loadSnapshot() throws -> MapSessionSnapshot? {
        snapshot
    }

    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws {
        self.snapshot = snapshot
    }
}

private final class OfflineRegionsShellTestUpdatesStream {
    private var continuation: AsyncStream<[OfflineRegionListItem]>.Continuation?

    func makeStream() -> AsyncStream<[OfflineRegionListItem]> {
        AsyncStream { continuation in
            self.continuation = continuation
        }
    }

    func waitForSubscription(attempts: Int = 20) async {
        for _ in 0..<attempts where continuation == nil {
            await Task.yield()
        }
    }

    func yield(_ regions: [OfflineRegionListItem]) {
        continuation?.yield(regions)
    }
}
