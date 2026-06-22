import Foundation
import Testing
@testable import yama

@MainActor
struct MapShellControllerLibraryCanvasTests {
    @Test func openRegionByIDPrefersOnlineThenFallsBackToOfflineAlias() async throws {
        let controller = makeController(
            regionProviders: [
                MapRegionProvider(
                    id: "provider-1",
                    name: "Provider",
                    navRegions: [
                        NavRegion(
                            id: "region-1",
                            name: "Region One",
                            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
                            available: true,
                            subRegions: [],
                            availableStyleIDs: [],
                            defaultStyleID: nil,
                            info: nil
                        )
                    ]
                )
            ],
            offlineRegions: [
                OfflineRegionListItem(
                    id: "pack-1",
                    userLabel: "Offline",
                    bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
                    sourceRegionID: "region-1"
                ),
                OfflineRegionListItem(
                    id: "pack-2",
                    userLabel: "Offline 2",
                    bounds: RegionBounds(north: 3, east: 3, south: 2, west: 2),
                    sourceRegionID: "region-2"
                )
            ]
        )
        await controller.loadServerDataIfNeeded()
        await controller.refreshOfflineRegions()

        #expect(controller.openRegionByID("region-1") == .online)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-1")!))

        #expect(controller.openRegionByID("region-2") == .offline)
        #expect(controller.selectedTarget == .offline(SelectedOfflineMapTarget(offlineRegionID: "pack-2", sourceRegionID: "region-2")!))

        #expect(controller.openRegionByID("missing") == .unresolved)
    }

    @Test func requestLibraryCanvasOpenQueuesPendingRequestWhenCurrentDraftIsClean() async throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let controller = makeController(
            canvasRepository: CanvasRepository(rootDirectoryURL: tempDirectory),
            regionProviders: [
                MapRegionProvider(
                    id: "provider-1",
                    name: "Provider",
                    navRegions: [
                        NavRegion(
                            id: "region-2",
                            name: "Region Two",
                            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
                            available: true,
                            subRegions: [],
                            availableStyleIDs: [],
                            defaultStyleID: nil,
                            info: nil
                        )
                    ]
                )
            ]
        )
        await controller.loadServerDataIfNeeded()
        controller.selectTarget(.online(SelectedOnlineMapTarget(regionID: "region-1")!))

        let savedCanvas = SavedCanvas(
            id: "canvas-2",
            userID: "user-1",
            regionID: "region-2",
            info: CanvasInfo(title: "Survey", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )

        controller.requestLibraryCanvasOpen(savedCanvas)

        #expect(controller.pendingLibraryOpenRequest == .canvas(LibraryCanvasOpenPayload(requestToken: 1, regionID: "region-2", canvasID: "canvas-2", canvasName: "Survey")))
        #expect(controller.activeShellRoute == .map)
        #expect(controller.mapReturnTab == .library)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-2")!))
    }

    @Test func requestLibraryCanvasOpenPromptsForDirtyCrossRegionDraft() async {
        let controller = makeController(
            regionProviders: [
                MapRegionProvider(
                    id: "provider-1",
                    name: "Provider",
                    navRegions: [
                        NavRegion(
                            id: "region-2",
                            name: "Region Two",
                            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
                            available: true,
                            subRegions: [],
                            availableStyleIDs: [],
                            defaultStyleID: nil,
                            info: nil
                        )
                    ]
                )
            ]
        )
        await controller.loadServerDataIfNeeded()
        controller.selectTarget(.online(SelectedOnlineMapTarget(regionID: "region-1")!))
        controller.drawingCanvasSession.loadedCanvasRegionID = "region-1"
        controller.drawingCanvasSession.currentCanvasName = "Unsaved"

        let savedCanvas = SavedCanvas(
            id: "canvas-2",
            userID: "user-1",
            regionID: "region-2",
            info: CanvasInfo(title: "Survey", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )

        controller.requestLibraryCanvasOpen(savedCanvas)

        #expect(controller.pendingLibraryOpenRequest == nil)
        #expect(controller.pendingLibraryCanvasNavigation?.request.canvasID == "canvas-2")
        #expect(controller.libraryCanvasSaveName == "Unsaved")
        #expect(controller.showsLibraryCanvasCloseDialog)
        #expect(!controller.showsLibraryCanvasSaveDialog)
    }
}

@MainActor
private func makeController(
    canvasRepository: CanvasRepository = CanvasRepository(),
    regionProviders: [MapRegionProvider] = [],
    offlineRegions: [OfflineRegionListItem] = []
) -> MapShellController {
    MapShellController(
        user: User(id: "user-1", displayName: nil, email: nil),
        mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
        canvasRepository: canvasRepository,
        loadCachedRegions: { nil },
        refreshRegions: { RefreshAvailableRegionsResult(providers: regionProviders, changed: false) },
        loadCachedStyles: { [] },
        refreshStyles: { [] },
        loadOfflineRegions: { OfflineRegionBootstrapResult(split: OfflineRegionVisibilitySplit(regions: offlineRegions)) },
        currentOfflineRegions: { offlineRegions }
    )
}

private struct LocalStubMapSessionStore: MapSessionStoring {
    let snapshot: MapSessionSnapshot?

    func loadSnapshot() throws -> MapSessionSnapshot? { snapshot }
    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws {}
}
