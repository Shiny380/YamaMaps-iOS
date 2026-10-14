import Foundation
import Testing
@testable import yama

@MainActor
struct CommunityShellRoutingTests {
    @Test func communityScreenModelPersistsAcrossMapRoundTrip() async throws {
        let region = NavRegion(
            id: "region-42",
            name: "Region Forty Two",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = makeCommunityShellController(
            authenticatedHTTPClient: makeCommunityAuthenticatedHTTPClient(),
            regionProviders: [
                MapRegionProvider(
                    id: "provider-1",
                    name: "Provider",
                    navRegions: [region]
                )
            ]
        )
        await controller.loadServerDataIfNeeded()

        let model = try #require(controller.communityScreenModel)
        await Task.yield()
        await Task.yield()
        #expect(model.sessionState == .signedIn(userID: "user-1"))

        controller.selectMainMenuTab(.community)
        try? await Task.sleep(for: .milliseconds(20))

        let message = controller.requestCommunityMapOpen(
            PendingCommunityMapOpenRequest(
                requestToken: 1,
                regionID: "region-42",
                title: "Published",
                notes: "Notes",
                drawings: []
            )
        )
        #expect(message == nil)
        #expect(controller.activeShellRoute == .map)

        controller.returnToMainMenuFromMap()

        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedMainMenuTab == .community)
        #expect(controller.communityScreenModel === model)
        #expect(model.sessionState == .signedIn(userID: "user-1"))
    }

    @Test func communityScreenModelTracksSelectedRegionFromControllerContext() async throws {
        let regionOne = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let regionTwo = NavRegion(
            id: "region-2",
            name: "Region Two",
            bounds: RegionBounds(north: 4, east: 4, south: 3, west: 3),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = makeCommunityShellController(
            authenticatedHTTPClient: makeCommunityAuthenticatedHTTPClient(),
            regionProviders: [
                MapRegionProvider(
                    id: "provider-1",
                    name: "Provider",
                    navRegions: [regionOne, regionTwo]
                )
            ]
        )
        await controller.loadServerDataIfNeeded()

        let model = try #require(controller.communityScreenModel)
        controller.selectMainMenuTab(.community)
        controller.selectTarget(.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))
        try? await Task.sleep(for: .milliseconds(20))

        #expect(model.currentRegionFilter?.regionID == "region-1")
        #expect(model.currentRegionFilter?.label == "Region One")

        controller.showMapScreen()
        #expect(controller.selectedMainMenuTab == .map)
        #expect(controller.mapReturnTab == .community)

        controller.selectTarget(.online(try #require(SelectedOnlineMapTarget(regionID: "region-2"))))
        try? await Task.sleep(for: .milliseconds(20))

        #expect(model.currentRegionFilter?.regionID == "region-2")
        #expect(model.currentRegionFilter?.label == "Region Two")
    }

    @Test func requestCommunityMapOpenQueuesAndResolvesWhenRegionExists() async {
        let controller = makeCommunityShellController(
            regionProviders: [
                MapRegionProvider(
                    id: "provider-1",
                    name: "Provider",
                    navRegions: [
                        NavRegion(
                            id: "region-42",
                            name: "Region Forty Two",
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

        let message = controller.requestCommunityMapOpen(
            PendingCommunityMapOpenRequest(
                requestToken: 1,
                regionID: "region-42",
                title: "Published",
                notes: "Notes",
                drawings: []
            )
        )

        #expect(message == nil)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.mapReturnTab == .community)
        #expect(controller.sceneInput.resolvedOpenAction == .openCommunityCanvas(
            CommunityCanvasOpenPayload(
                requestToken: 1,
                regionID: "region-42",
                title: "Published",
                notes: "Notes",
                drawings: []
            )
        ))

        controller.consumeResolvedOpenAction()
        #expect(controller.sceneInput.resolvedOpenAction == nil)
    }

    @Test func requestCommunityMapOpenReturnsUnavailableMessageWhenRegionMissing() async {
        let controller = makeCommunityShellController()
        await controller.loadServerDataIfNeeded()

        let message = controller.requestCommunityMapOpen(
            PendingCommunityMapOpenRequest(
                requestToken: 1,
                regionID: "missing",
                title: "Published",
                notes: "Notes",
                drawings: []
            )
        )

        #expect(message == "Region for library item not available in app.")
        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.sceneInput.resolvedOpenAction == nil)
    }
}

@MainActor
private func makeCommunityShellController(
    canvasRepository: CanvasRepository? = nil,
    authenticatedHTTPClient: SharedAuthenticatedHTTPClient? = nil,
    regionProviders: [MapRegionProvider] = [],
    offlineRegions: [OfflineRegionListItem] = []
) -> MapShellController {
    MapShellController(
        user: User(id: "user-1", displayName: nil, email: nil),
        mapSessionStore: LocalCommunityStubMapSessionStore(snapshot: nil),
        canvasRepository: canvasRepository ?? CanvasRepository(),
        loadCachedRegions: { nil },
        refreshRegions: { RefreshAvailableRegionsResult(providers: regionProviders, changed: false) },
        loadCachedStyles: { [] },
        refreshStyles: { [] },
        authenticatedHTTPClient: authenticatedHTTPClient,
        loadOfflineRegions: {
            OfflineRegionBootstrapResult(
                split: OfflineRegionVisibilitySplit(regions: offlineRegions),
                activatedNativePackIDs: [],
                skippedNativePackIDs: [],
                nativePackIDsByRegionID: [:]
            )
        },
        currentOfflineRegions: { offlineRegions }
    )
}

@MainActor
private func makeCommunityAuthenticatedHTTPClient() -> SharedAuthenticatedHTTPClient {
    SharedAuthenticatedHTTPClient(
        transport: CommunityPublishedListTransport(),
        authRepository: StubSupabaseSessionAuthRepository(currentAccessTokenValue: "token"),
        connectionMonitor: nil
    )
}

private struct LocalCommunityStubMapSessionStore: MapSessionStoring {
    let snapshot: MapSessionSnapshot?

    func loadSnapshot() throws -> MapSessionSnapshot? { snapshot }
    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws {}
}

private final class CommunityPublishedListTransport: HTTPTransporting {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("{\"documents\":[],\"limit\":15,\"offset\":0}".utf8)
        )
    }
}
