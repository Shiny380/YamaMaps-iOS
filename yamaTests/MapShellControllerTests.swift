import Foundation
import Testing
@testable import yama

@MainActor
private final class CachedMapBootstrapProbe {
    weak var controller: MapShellController?
    var hadStyleBeforeRemoteRefresh = false
    var hadStyleBeforeOfflinePackBootstrap = false
}

@MainActor
struct MapShellControllerTests {
    @Test func restoredOfflineMapIsReadyBeforeNetworkRequests() async throws {
        let styleURI = "https://example.com/offline-style.json"
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-42",
                sourceRegionID: "region-1",
                styleURI: styleURI
            )
        )
        let probe = CachedMapBootstrapProbe()
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(
                snapshot: MapSessionSnapshot(selectedTarget: .offline(target))
            ),
            loadCachedRegions: { nil },
            refreshRegions: { throw URLError(.notConnectedToInternet) },
            loadCachedStyles: { [] },
            refreshStyles: {
                probe.hadStyleBeforeRemoteRefresh =
                    probe.controller?.offlineRegionOpenEffect?.styleSelection.styleURI == styleURI
                return []
            },
            entitlementsStore: EntitlementsStore(
                repository: makeEntitlementsRepository(
                    transport: StubEntitlementsHTTPTransport(
                        entitlements: EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
                    )
                )
            )
        )
        probe.controller = controller

        // Offline style selection is ready at construction, without native-pack
        // enumeration, cached region metadata or a successful server response.
        #expect(controller.offlineRegionOpenEffect?.styleSelection.styleURI == styleURI)
        await controller.loadServerDataIfNeeded()
        #expect(probe.hadStyleBeforeRemoteRefresh)
        #expect(controller.selectedTarget == .offline(target))
        #expect(controller.offlineRegionOpenEffect?.styleSelection.styleURI == styleURI)
    }

    @Test func cachedOnlineMapIsReadyBeforeOfflinePackBootstrap() async throws {
        let leaf = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: ["terrain"],
            defaultStyleID: "terrain",
            info: nil
        )
        let provider = MapRegionProvider(id: "provider", name: "Provider", navRegions: [leaf])
        let target = try #require(SelectedOnlineMapTarget(regionID: leaf.id))
        let probe = CachedMapBootstrapProbe()
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(
                snapshot: MapSessionSnapshot(selectedTarget: .online(target))
            ),
            loadCachedRegions: { [provider] },
            refreshRegions: { throw URLError(.notConnectedToInternet) },
            loadCachedStyles: { [MapStyle(id: "terrain", label: "Terrain")] },
            refreshStyles: { [] },
            entitlementsStore: EntitlementsStore(
                repository: makeEntitlementsRepository(
                    transport: StubEntitlementsHTTPTransport(
                        entitlements: EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
                    )
                )
            ),
            loadOfflineRegions: {
                probe.hadStyleBeforeOfflinePackBootstrap =
                    probe.controller?.onlineRegionOpenEffect?.styleSelection?.styleID == "terrain"
                return .empty
            }
        )
        probe.controller = controller

        await controller.loadServerDataIfNeeded()
        #expect(probe.hadStyleBeforeOfflinePackBootstrap)
        #expect(controller.selectedTarget == .online(target))
    }

    @Test func shellRouteDefaultsToMainMenuEvenWhenTargetRestores() throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(selectedTarget: .online(selectedTarget))
        )

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedTarget == .online(selectedTarget))
    }

    @Test func clearingOpenRegionPersistsEmptySelection() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(selectedTarget: .online(target))
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.selectedTarget == .online(target))
        controller.selectTarget(nil)

        #expect(controller.selectedTarget == nil)
        #expect((try #require(store.savedSnapshots.last ?? nil)).selectedTarget == nil)
    }

    @Test func mapUsesPersistedCloudOnlyPlansBeforeLibraryLoads() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cacheStore = GeoJSONRemoteCacheStore(filesDirectoryURL: directory)
        let summary = GeoJSONPrivateDocumentListItem(
            documentID: "cloud-plan",
            name: "Cached plan",
            version: 1,
            sizeBytes: 1,
            publishedSlug: nil
        )
        try cacheStore.save(
            GeoJSONRemoteCache(
                inferenceContextKey: "",
                entries: [
                    GeoJSONRemoteCacheEntry(
                        summary: summary,
                        geometryKey: geoJSONSummaryGeometryKey(summary),
                        inferredRegionID: "region-1",
                        isRegionUnmatched: false
                    )
                ]
            ),
            userID: "user-1"
        )

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            canvasRepository: CanvasRepository(rootDirectoryURL: directory),
            geoJSONRemoteCacheStore: cacheStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.cloudOnlyPlans().map(\.summary.documentID) == ["cloud-plan"])
    }

    @Test func pinnedParentNavigatesAndPinnedLeafOpensMap() async throws {
        let leaf = NavRegion(
            id: "hakuba", name: "Hakuba", bounds: nil, available: true,
            subRegions: [], availableStyleIDs: [], defaultStyleID: nil, info: nil
        )
        let parent = NavRegion(
            id: "", name: "Nagano", bounds: nil, available: true,
            subRegions: [leaf], availableStyleIDs: [], defaultStyleID: nil, info: nil
        )
        let provider = MapRegionProvider(id: "japan", name: "Japan", navRegions: [parent])
        let suiteName = "yama-test-pins-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = MapUIPreferencesStore(storage: defaults)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            mapUIPreferencesStore: preferences,
            loadCachedRegions: { [provider] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [provider], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        await controller.loadServerDataIfNeeded()

        controller.togglePinnedOnlineRegion(parent)
        controller.togglePinnedOnlineRegion(leaf)
        #expect(controller.pinnedOnlineRegions.count == 2)
        let parentPin = try #require(controller.pinnedOnlineRegions.first)
        let leafPin = try #require(controller.pinnedOnlineRegions.last)

        // Unpinning a non-first card must leave earlier pins intact.
        controller.unpinOnlineRegion(leafPin)
        #expect(controller.pinnedOnlineRegions == [parentPin])
        controller.togglePinnedOnlineRegion(leaf)
        #expect(controller.pinnedOnlineRegions == [parentPin, leafPin])

        controller.reorderPinnedOnlineRegions(fromOffsets: IndexSet(integer: 0), toOffset: 2)
        #expect(controller.pinnedOnlineRegions == [leafPin, parentPin])
        #expect(preferences.storedPinnedOnlineRegions() == [leafPin, parentPin])
        controller.reorderPinnedOnlineRegions(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(controller.pinnedOnlineRegions == [parentPin, leafPin])

        controller.handlePinnedOnlineRegionTap(parentPin)
        #expect(controller.regionHistoryNames == ["Regions", "Japan", "Nagano"])
        #expect(controller.activeShellRoute == .mainMenu)

        controller.showRootRegions()
        controller.handlePinnedOnlineRegionTap(leafPin)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedOnlineRegion?.id == "hakuba")
        #expect(preferences.storedPinnedOnlineRegions().count == 2)

        controller.removePinnedOnlineRegions(atOffsets: IndexSet(integer: 0))
        #expect(controller.pinnedOnlineRegions == [leafPin])
        #expect(preferences.storedPinnedOnlineRegions() == [leafPin])
    }

    @Test func shellRouteCanToggleIndependentlyFromSelectedTarget() throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectTarget(.online(selectedTarget))
        controller.showMapScreen()
        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedTarget == .online(selectedTarget))

        controller.showMainMenu()
        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedTarget == .online(selectedTarget))
    }

    @Test func returningFromMapRestoresSavedMainMenuTab() throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.profile)
        controller.selectTarget(.online(selectedTarget))
        controller.showMapScreen()

        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedMainMenuTab == .map)
        #expect(controller.mapReturnTab == .profile)

        controller.returnToMainMenuFromMap()

        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedMainMenuTab == .profile)
        #expect(controller.selectedTarget == .online(selectedTarget))
    }

    @Test func repeatedlySelectingEmptyMapReturnsToPreviousTab() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.library)
        for _ in 0..<2 {
            controller.selectMainMenuTab(.map)
            #expect(controller.activeShellRoute == .map)
            #expect(controller.mapReturnTab == .library)
            #expect(controller.selectedTarget == nil)

            controller.returnToMainMenuFromMap()
            #expect(controller.activeShellRoute == .mainMenu)
            #expect(controller.selectedMainMenuTab == .library)
            #expect(controller.selectedTarget == nil)
        }
    }

    @Test func openingRegionFromNonRegionsTabCapturesReturnTabAndBackRestoresIt() throws {
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.library)
        controller.openOnlineRegionFromRegions(region)

        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedMainMenuTab == .map)
        #expect(controller.mapReturnTab == .library)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-1")!))

        controller.returnToMainMenuFromMap()

        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedMainMenuTab == .library)
    }

    @Test func selectingMapTabPreservesTargetAndCameraSessionIdentity() throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let camera = SavedMapCamera(
            latitude: -36.45,
            longitude: 148.26,
            zoom: 11,
            bearing: 23,
            pitch: 35
        )

        let mapOpenKey = try #require(MapOpenKey(target: .online(selectedTarget)))
        controller.selectTarget(.online(selectedTarget))
        controller.updateCamera(camera, for: mapOpenKey)
        let nonceBeforeTabSwitch = controller.regionNavigationNonce

        controller.selectMainMenuTab(.library)
        controller.selectMainMenuTab(.map)

        #expect(controller.selectedTarget == .online(selectedTarget))
        #expect(controller.regionNavigationNonce == nonceBeforeTabSwitch)
        #expect(controller.getSavedCamera(for: mapOpenKey) == camera)
        #expect(controller.mapReturnTab == .library)
    }

    @Test func changingRegionWhileAlreadyOnMapKeepsPreviousReturnTab() {
        let firstRegion = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let secondRegion = NavRegion(
            id: "region-2",
            name: "Region Two",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.library)
        controller.openOnlineRegionFromRegions(firstRegion)
        controller.openOnlineRegionFromRegions(secondRegion)

        #expect(controller.selectedMainMenuTab == .map)
        #expect(controller.mapReturnTab == .library)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-2")!))
    }

    @Test func mapCannotBecomeItsOwnReturnTab() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.setMapReturnTab(.profile)
        controller.setMapReturnTab(.map)

        #expect(controller.mapReturnTab == .profile)
    }

    @Test func openingOnlineRegionKeepsOnlineTargetWhenServerIsUnavailable() async {
        let onlineRegion = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let offlineRegion = OfflineRegionListItem(
            id: "offline-1",
            userLabel: "Downloaded Region",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            sourceRegionID: onlineRegion.id,
            metadataJSON: "{}",
            styleURI: "https://example.com/styles/style-1/style.json"
        )
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            connectionMonitor: monitor,
            loadCachedRegions: { [MapRegionProvider(id: "provider", name: "Provider", navRegions: [onlineRegion])] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            loadOfflineRegions: {
                OfflineRegionBootstrapResult(
                    split: OfflineRegionVisibilitySplit(regions: [offlineRegion]),
                    activatedNativePackIDs: [],
                    skippedNativePackIDs: [],
                    nativePackIDsByRegionID: [:]
                )
            }
        )

        await controller.loadServerDataIfNeeded()
        monitor.reportConnectionFailure()
        controller.openOnlineRegionFromRegions(onlineRegion)

        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: onlineRegion.id)!))
    }

    @Test func loadServerDataIfNeededRefreshesEntitlementsBeforeServerData() async {
        var events: [String] = []
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(
                isPro: true,
                expiresAt: .distantFuture,
                productID: "pro"
            ),
            onFetch: { events.append("entitlements") }
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: {
                events.append("regions")
                return RefreshAvailableRegionsResult(providers: [], changed: false)
            },
            loadCachedStyles: { [] },
            refreshStyles: {
                events.append("styles")
                return []
            },
            entitlementsStore: EntitlementsStore(
                repository: makeEntitlementsRepository(transport: client),
                refreshInterval: 0
            )
        )

        await controller.loadServerDataIfNeeded()

        #expect(events.first == "entitlements")
    }

    @Test func proRegionTapWaitsForEntitlementVerificationThenOpens() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(
                isPro: true,
                expiresAt: .distantFuture,
                productID: "pro"
            )
        )
        client.responseDelayNanoseconds = 100_000_000
        let entitlementsStore = EntitlementsStore(
            repository: makeEntitlementsRepository(transport: client)
        )
        let region = NavRegion(
            id: "region-pro",
            name: "Pro Region",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil,
            access: .pro
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            entitlementsStore: entitlementsStore
        )

        let refresh = Task { await entitlementsStore.refresh() }
        for _ in 0..<20 where client.fetchCallCount == 0 {
            await Task.yield()
        }
        #expect(controller.isEntitlementsLoading)

        controller.handleRegionsOnlineRegionTap(region)
        #expect(controller.selectedTarget == nil)
        #expect(controller.proFeaturePrompt == nil)

        _ = await refresh.value
        #expect(controller.isEntitlementsLoading == false)
        #expect(controller.canAccessRegion(region))

        controller.handleRegionsOnlineRegionTap(region)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-pro")!))
        #expect(controller.activeShellRoute == .map)
    }

    @Test func openingLockedProRegionDoesNotEnterMapForFreeUser() async {
        let entitlementsStore = EntitlementsStore(
            repository: makeEntitlementsRepository(
                transport: StubEntitlementsHTTPTransport(
                    entitlements: EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
                )
            )
        )
        await entitlementsStore.refresh()
        let region = NavRegion(
            id: "region-pro",
            name: "Pro Region",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil,
            access: .pro
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            entitlementsStore: entitlementsStore,
            subscriptionsEnabled: false
        )

        controller.openOnlineRegionFromRegions(region)

        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedTarget == nil)
        #expect(controller.canAccessRegion(region) == false)
        #expect(controller.isRegionLocked(region))
        #expect(controller.handleOnlineRegionTap(region) == .ignored)
        #expect(controller.proFeaturePrompt == .region(name: "Pro Region"))

        controller.dismissProFeaturePrompt()

        #expect(controller.proFeaturePrompt == nil)
    }

    @Test func lockedLayerPromptClosesLayersSheet() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let layer = LayerGroup(id: "satellite", label: "Satellite", access: .pro, layers: [])
        controller.presentSheet(.layers)

        controller.presentProFeaturePrompt(for: layer)

        #expect(controller.sceneUIState.activeSheet == nil)
        #expect(controller.proFeaturePrompt == ProFeaturePrompt.layer(name: "Satellite"))
    }

    @Test func refreshEntitlementsIfNeededClearsSelectedRegionAfterDowngrade() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(
                isPro: true,
                expiresAt: .distantFuture,
                productID: "pro"
            )
        )
        let store = EntitlementsStore(
            repository: makeEntitlementsRepository(transport: client),
            refreshInterval: 0
        )
        let region = NavRegion(
            id: "region-pro",
            name: "Pro Region",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil,
            access: .pro
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: {
                [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [region])]
            },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [region])],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            entitlementsStore: store
        )
        await controller.loadServerDataIfNeeded()
        controller.selectMainMenuTab(.library)
        controller.openOnlineRegionFromRegions(region)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-pro")!))

        client.entitlements = EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
        await controller.refreshEntitlementsIfNeeded()

        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.selectedMainMenuTab == .library)
        #expect(controller.selectedTarget == nil)
    }

    @Test func openRegionByIDReturnsUnresolvedForLockedProRegion() async {
        let entitlementsStore = EntitlementsStore(
            repository: makeEntitlementsRepository(
                transport: StubEntitlementsHTTPTransport(
                    entitlements: EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
                )
            )
        )
        await entitlementsStore.refresh()
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: {
                [MapRegionProvider(
                    id: "provider-1",
                    name: "Provider One",
                    navRegions: [
                        NavRegion(
                            id: "region-pro",
                            name: "Pro Region",
                            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
                            available: true,
                            subRegions: [],
                            availableStyleIDs: [],
                            defaultStyleID: nil,
                            info: nil,
                            access: .pro
                        )
                    ]
                )]
            },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            entitlementsStore: entitlementsStore
        )
        await controller.loadServerDataIfNeeded()

        let result = controller.openRegionByID("region-pro")

        #expect(result == .unresolved)
        #expect(controller.selectedTarget == nil)
    }

    @Test func startsOnRegionsWhenSnapshotHasPersistedMainMenuTab() throws {
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(
                selectedMainMenuTab: .library,
                mapReturnTab: .profile,
                selectedRegionsTab: .offline
            )
        )

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.selectedMainMenuTab == .regions)
        #expect(controller.mapReturnTab == .profile)
        #expect(controller.selectedRegionsTab == .offline)
    }

    @Test func restoresDefaultMainMenuTabStateWhenSnapshotOmitsSelections() throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: MapSessionSnapshot()),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.selectedMainMenuTab == .regions)
        #expect(controller.mapReturnTab == .regions)
        #expect(controller.selectedRegionsTab == .online)
    }

    @Test func updatingMainMenuTabStatePersistsNonDefaultSelections() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.library)
        controller.setMapReturnTab(.profile)
        controller.selectRegionsTab(.offline)

        #expect(controller.selectedMainMenuTab == .library)
        #expect(controller.mapReturnTab == .profile)
        #expect(controller.selectedRegionsTab == .offline)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.selectedMainMenuTab == nil)
        #expect(persistedSnapshot.mapReturnTab == .profile)
        #expect(persistedSnapshot.selectedRegionsTab == .offline)
    }

    @Test func revertingMainMenuTabStateToDefaultsOmitsPersistedSelections() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.library)
        controller.setMapReturnTab(.profile)
        controller.selectRegionsTab(.offline)
        controller.selectMainMenuTab(.regions)
        controller.setMapReturnTab(.regions)
        controller.selectRegionsTab(.online)

        #expect(controller.selectedMainMenuTab == .regions)
        #expect(controller.mapReturnTab == .regions)
        #expect(controller.selectedRegionsTab == .online)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.selectedMainMenuTab == nil)
        #expect(persistedSnapshot.mapReturnTab == nil)
        #expect(persistedSnapshot.selectedRegionsTab == nil)
    }

    @Test func loadingServerDataBuildsRootAndDefaultRegionHistory() async throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
                        MapRegionProvider(
                            id: "provider-1",
                            name: "Provider One",
                            navRegions: [
                                NavRegion(
                                    id: "region-1",
                                    name: "Region One",
                                    bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
                                    available: true,
                                    subRegions: [],
                                    availableStyleIDs: [],
                                    defaultStyleID: nil,
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()

        #expect(controller.rootNavRegion?.name == "Regions")
        #expect(controller.regionHistoryNames == ["Regions"])
        #expect(controller.currentRegion == nil)
    }

    @Test func loadingServerDataBootstrapsOfflineRegionsOnStartup() async {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            loadOfflineRegions: {
                OfflineRegionBootstrapResult(
                    split: OfflineRegionVisibilitySplit(regions: [
                        OfflineRegionListItem(
                            id: "pack-1",
                            userLabel: "Visible Pack",
                            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0)
                        ),
                        OfflineRegionListItem(
                            id: "pack-hidden",
                            userLabel: "Hidden Pack",
                            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
                            isHidden: true
                        )
                    ]),
                    activatedNativePackIDs: [],
                    skippedNativePackIDs: [],
                    nativePackIDsByRegionID: [:]
                )
            }
        )

        await controller.loadServerDataIfNeeded()

        #expect(controller.offlineRegions.map { $0.id } == ["pack-1"])
    }

    @Test func regionBrowserNavigatesProviderAndSubregionHierarchy() async throws {
        let alpineLeaf = NavRegion(
            id: "alpine-leaf",
            name: "Alpine Leaf",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let alpine = NavRegion(
            id: "alpine-parent",
            name: "Alpine",
            bounds: nil,
            available: true,
            subRegions: [alpineLeaf],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [alpine])] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [alpine])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.showProviderRegions("provider-1")
        #expect(controller.regionHistoryNames.isEmpty)

        await controller.loadServerDataIfNeeded()

        controller.showProviderRegions("provider-1")
        #expect(controller.regionHistoryNames == ["Regions"])

        let providerTap = controller.handleRootProviderRegionTap(providerID: "provider-1", region: alpine)
        #expect(providerTap == .navigated)
        #expect(controller.regionHistoryNames == ["Regions", "Provider One", "Alpine"])
        #expect(controller.currentRegion?.name == "Alpine")

        let leafTap = controller.handleOnlineRegionTap(alpineLeaf)
        #expect(leafTap == .openLeafRegion)
        #expect(controller.regionHistoryNames == ["Regions", "Provider One", "Alpine"])

        controller.navigateBackFromCurrentRegion()
        #expect(controller.regionHistoryNames == ["Regions"])
        #expect(controller.currentRegion == nil)
    }

    @Test func regionsOnlineRegionTapNavigatesIntoBranchesAndOpensLeaves() async throws {
        let leaf = NavRegion(
            id: "leaf-1",
            name: "Leaf",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let branch = NavRegion(
            id: "branch-1",
            name: "Branch",
            bounds: nil,
            available: true,
            subRegions: [leaf],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [branch])] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [branch])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()

        controller.handleRegionsRootProviderRegionTap(providerID: "provider-1", region: branch)
        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.currentRegion?.name == "Branch")
        #expect(controller.selectedTarget == nil)

        controller.handleRegionsOnlineRegionTap(leaf)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "leaf-1")!))
        #expect(controller.regionNavigationNonce == 1)
    }

    @Test func regionsRootProviderTapOpensLeafAndPreservesRepeatedOpenNonceParity() async throws {
        let leaf = NavRegion(
            id: "leaf-1",
            name: "Leaf",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [leaf])] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [leaf])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()

        controller.handleRegionsRootProviderRegionTap(providerID: "provider-1", region: leaf)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "leaf-1")!))
        #expect(controller.mapReturnTab == .regions)
        #expect(controller.regionNavigationNonce == 1)

        controller.showMainMenu()
        controller.handleRegionsRootProviderRegionTap(providerID: "provider-1", region: leaf)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.regionNavigationNonce == 1)
    }

    @Test func regionBrowserCanResetToRootAndCollapsesProviderOnlyHistory() async throws {
        let child = NavRegion(
            id: "child-1",
            name: "Child",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let branch = NavRegion(
            id: "branch-1",
            name: "Branch",
            bounds: nil,
            available: true,
            subRegions: [child],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [branch])] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [branch])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()

        _ = controller.handleRootProviderRegionTap(providerID: "provider-1", region: branch)
        #expect(controller.regionHistoryNames == ["Regions", "Provider One", "Branch"])

        controller.showProviderRegions("provider-1")
        #expect(controller.regionHistoryNames == ["Regions"])
        #expect(controller.currentRegion == nil)

        controller.showRootRegions()
        #expect(controller.regionHistoryNames == ["Regions"])
    }

    @Test func unavailableAndBlankLeafRegionTapsAreIgnored() async throws {
        let unavailableLeaf = NavRegion(
            id: "leaf-unavailable",
            name: "Unavailable",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: false,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let blankLeaf = NavRegion(
            id: "   ",
            name: "Blank Leaf",
            bounds: RegionBounds(north: 3, east: 3, south: 2, west: 2),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let branch = NavRegion(
            id: "branch-1",
            name: "Branch",
            bounds: nil,
            available: true,
            subRegions: [unavailableLeaf, blankLeaf],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [branch])] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider One", navRegions: [branch])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()
        _ = controller.handleRootProviderRegionTap(providerID: "provider-1", region: branch)

        #expect(controller.handleOnlineRegionTap(unavailableLeaf) == .ignored)
        #expect(controller.handleOnlineRegionTap(blankLeaf) == .ignored)
        #expect(controller.selectedTarget == nil)
        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.regionHistoryNames == ["Regions", "Provider One", "Branch"])
    }

    @Test func openingOnlineRegionFromRegionsIgnoresLeafWithoutRegionID() throws {
        let invalidLeaf = NavRegion(
            id: "   ",
            name: "Blank Leaf",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.openOnlineRegionFromRegions(invalidLeaf)

        #expect(controller.selectedTarget == nil)
        #expect(controller.activeShellRoute == .mainMenu)
        #expect(controller.regionNavigationNonce == 0)
    }

    @Test func restoresSelectedTargetFromPersistedSessionSnapshot() throws {
        let selectedTarget = try #require(
            SelectedOnlineMapTarget(regionID: "region-1")
        )
        let lastViewedCamera = SavedMapCamera(
            latitude: -35,
            longitude: 149,
            zoom: 7,
            bearing: 5,
            pitch: 10
        )
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(
                selectedTarget: .online(selectedTarget),
                lastViewedCamera: lastViewedCamera
            )
        )

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.selectedTarget == .online(selectedTarget))
        #expect(controller.sceneInput.selectedTarget == .online(selectedTarget))
        #expect(controller.sceneInput.initialCamera == lastViewedCamera)
    }

    @Test func updatingCameraPersistsItByMapKeyAndRestoresItInSceneInput() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let mapOpenKey = try #require(MapOpenKey(target: .online(target)))
        let camera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9.5,
            bearing: 25,
            pitch: 15
        )

        controller.selectTarget(.online(target))
        controller.updateCamera(camera, for: mapOpenKey)

        let snapshot = try #require(store.savedSnapshots.last ?? nil)
        #expect(snapshot.lastMapOpenKey == mapOpenKey.rawValue)
        #expect(snapshot.lastViewedCamera == camera)
        #expect(snapshot.savedCamerasByMapKey[mapOpenKey.rawValue] == camera)
        #expect(controller.sceneInput.initialCamera == camera)
    }

    @Test func resettingSavedCamerasClearsAllPersistedCameraState() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let mapOpenKey = try #require(MapOpenKey(target: .online(target)))
        let camera = SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)

        controller.selectTarget(.online(target))
        controller.updateCamera(camera, for: mapOpenKey)
        controller.resetSavedCameras()

        let snapshot = try #require(store.savedSnapshots.last ?? nil)
        #expect(snapshot.selectedTarget == .online(target))
        #expect(snapshot.lastMapOpenKey == mapOpenKey.rawValue)
        #expect(snapshot.lastViewedCamera == nil)
        #expect(snapshot.savedCamerasByMapKey.isEmpty)
        #expect(controller.getSavedCamera(for: mapOpenKey) == nil)
    }

    @Test func selectingNewTargetPersistsItAndBumpsNavigationNonce() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let selectedTarget = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-42",
            sourceRegionID: "region-1"
        ))

        controller.selectTarget(.offline(selectedTarget))

        #expect(controller.selectedTarget == .offline(selectedTarget))
        #expect(controller.regionNavigationNonce == 1)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.selectedTarget == .offline(selectedTarget))
    }

    @Test func openingOnlineRegionFromRegionsSelectsTargetSetsReturnTabAndShowsMap() throws {
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectMainMenuTab(.regions)
        controller.openOnlineRegionFromRegions(region)

        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-1")!))
        #expect(controller.mapReturnTab == .regions)
        #expect(controller.activeShellRoute == .map)
        #expect(controller.regionNavigationNonce == 1)
    }

    @Test func reopeningSameOnlineRegionFromRegionsShowsMapWithoutBumpingNonceAgain() throws {
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.openOnlineRegionFromRegions(region)
        controller.showMainMenu()
        controller.openOnlineRegionFromRegions(region)

        #expect(controller.selectedTarget == .online(SelectedOnlineMapTarget(regionID: "region-1")!))
        #expect(controller.activeShellRoute == .map)
        #expect(controller.regionNavigationNonce == 1)
    }

    @Test func selectingSameTargetDoesNotBumpNavigationNonceAgain() throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectTarget(.online(selectedTarget))
        controller.selectTarget(.online(selectedTarget))

        #expect(controller.regionNavigationNonce == 1)
    }

    @Test func loadingServerDataUpdatesSceneInputAndResolvesSelectedOnlineRegion() async throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-2"))
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(selectedTarget: .online(selectedTarget))
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: {
                [
                    MapRegionProvider(
                        id: "provider-1",
                        name: "Provider",
                        navRegions: [
                            NavRegion(
                                id: "region-1",
                                name: "Region One",
                                bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
                                available: true,
                                subRegions: [],
                                availableStyleIDs: [],
                                defaultStyleID: nil,
                                info: nil
                            )
                        ]
                    )
                ]
            },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                                    availableStyleIDs: ["terrain"],
                                    defaultStyleID: "terrain",
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: true
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [MapStyle(id: "terrain", label: "Terrain")] }
        )

        await controller.loadServerDataIfNeeded()

        #expect(controller.sceneInput.baseMapStyles == [MapStyle(id: "terrain", label: "Terrain")])
        #expect(controller.selectedOnlineRegion?.id == "region-2")
        #expect(controller.sceneInput.selectedTarget == .online(selectedTarget))
        #expect(controller.onlineRegionOpenEffect?.mapOpenKey.rawValue == "online:region-2")
        #expect(controller.onlineRegionOpenEffect?.styleSelection?.styleID == "terrain")
        #expect(controller.onlineRegionOpenEffect?.cameraAction == .fitBounds(
            RegionBounds(north: 2, east: 2, south: 1, west: 1)
        ))
    }

    @Test func loadingSameMapFromPersistedLastOpenKeyRestoresSavedCamera() async throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-2"))
        let savedCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 12,
            pitch: 25
        )
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(
                selectedTarget: .online(selectedTarget),
                lastMapOpenKey: "online:region-2",
                savedCamerasByMapKey: ["online:region-2": savedCamera]
            )
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()

        #expect(controller.onlineRegionOpenEffect?.cameraAction == .restore(savedCamera))
        #expect(controller.sceneInput.initialCamera == savedCamera)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.lastMapOpenKey == "online:region-2")
    }

    @Test func selectingOfflineTargetBuildsOfflineOpenEffectAndPersistsLastOpenKey() throws {
        let offlineTarget = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-42",
                sourceRegionID: "region-1",
                metadataJSON: "{\"region_id\":\"region-1\",\"source_region_name\":\"Alpine\",\"style_id\":\"terrain\",\"bounds\":{\"latN\":2.0,\"lonE\":3.0,\"latS\":1.0,\"lonW\":0.0}}",
                styleURI: "https://example.com/tiles/styles/terrain/style.json"
            )
        )
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectTarget(.offline(offlineTarget))

        #expect(controller.offlineRegionOpenEffect?.mapOpenKey.rawValue == "offline:pack-42")
        #expect(controller.offlineRegionOpenEffect?.activeRegionID == "region-1")
        #expect(controller.offlineRegionOpenEffect?.activeRegionName == "Alpine")
        #expect(controller.offlineRegionOpenEffect?.styleSelection.styleID == "terrain")
        #expect(controller.offlineRegionOpenEffect?.definition == MapSceneOfflineRegionDefinition(
            styleURI: "https://example.com/tiles/styles/terrain/style.json",
            bounds: RegionBounds(north: 2.0, east: 3.0, south: 1.0, west: 0.0),
            selectedSourceIDs: [],
            maximumZoom: 25.5
        ))
        #expect(controller.offlineRegionOpenEffect?.cameraAction == .fitBounds(RegionBounds(north: 2.0, east: 3.0, south: 1.0, west: 0.0)))
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.lastMapOpenKey == "offline:pack-42")
    }

    @Test func selectingMapWithoutSavedCameraFallsBackToLastViewedCamera() throws {
        let lastViewedCamera = SavedMapCamera(
            latitude: -35,
            longitude: 149,
            zoom: 7,
            bearing: 5,
            pitch: 10
        )
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(lastViewedCamera: lastViewedCamera)
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-9"))

        controller.selectTarget(.online(selectedTarget))

        #expect(controller.sceneInput.initialCamera == lastViewedCamera)
    }

    @Test func pendingOnlineRouteShowsAfterMatchingRegionSelection() async throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let payload = RouteDisplayPayload(
            recordingID: "rec-1",
            regionID: "region-1",
            name: "Morning Route",
            pointCount: 12
        )

        controller.queuePendingRouteDisplay(
            .awaitRecordingRegion(payload: payload, targetRegionID: "region-1")
        )
        await controller.loadServerDataIfNeeded()
        controller.selectTarget(.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))

        #expect(controller.sceneInput.routeDisplay.displayedRoute == payload)
        #expect(controller.sceneInput.routeDisplay.pendingRequest == nil)
    }

    @Test func pendingOfflineRouteShowsAfterMatchingOfflineSelection() throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let payload = RouteDisplayPayload(
            recordingID: "rec-2",
            regionID: "region-1",
            name: "Offline Route",
            pointCount: 20
        )
        let offlineTarget = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-2",
            sourceRegionID: "region-1"
        ))

        controller.queuePendingRouteDisplay(
            .awaitOfflineRegion(
                payload: payload,
                originOfflineRegionID: "pack-1",
                targetOfflineRegionID: "pack-2"
            )
        )
        controller.selectTarget(.offline(offlineTarget))

        #expect(controller.sceneInput.routeDisplay.displayedRoute == payload)
        #expect(controller.sceneInput.routeDisplay.pendingRequest == nil)
    }

    @Test func libraryCanvasOpenResolvesWhenMatchingRegionSelected() async throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let payload = LibraryCanvasOpenPayload(
            requestToken: 1,
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Canvas One"
        )

        controller.queueLibraryMapOpenRequest(.canvas(payload))
        await controller.loadServerDataIfNeeded()
        controller.selectTarget(.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))

        #expect(controller.sceneInput.resolvedOpenAction == .openCanvas(payload))
        controller.consumeResolvedOpenAction()
        #expect(controller.sceneInput.pendingLibraryOpenRequest == nil)
        #expect(controller.sceneInput.resolvedOpenAction == nil)
    }

    @Test func externalGpxOpenResolvesWhenMatchingOfflineRegionSelected() throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let payload = RouteDisplayPayload(
            recordingID: "rec-3",
            regionID: "region-1",
            name: "Imported GPX",
            pointCount: 9
        )
        let target = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-1",
            sourceRegionID: "region-1"
        ))

        controller.queueExternalMapOpenRequest(.gpx(payload))
        controller.selectTarget(.offline(target))

        #expect(controller.sceneInput.resolvedOpenAction == .openImportedGPX(payload))
    }

    @Test func importedGeoJSONResolvedActionConsumesPendingExternalRequest() async throws {
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider", navRegions: [region])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let payload = ImportedGeoJSONOpenPayload(
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Imported Canvas"
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))

        await controller.loadServerDataIfNeeded()
        controller.queueExternalMapOpenRequest(.geoJSON(payload))
        controller.selectTarget(.online(target))

        #expect(controller.sceneInput.resolvedOpenAction == .openImportedGeoJSON(payload))
        controller.consumeResolvedOpenAction()
        #expect(controller.sceneInput.pendingExternalOpenRequest == nil)
        #expect(controller.sceneInput.resolvedOpenAction == nil)
    }

    @Test func externalFileOpenDedupesWithinOneSecondAndAppendsUniqueRequestSuffix() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] },
            nowElapsedRealtimeMilliseconds: { 5_000 }
        )
        let url = URL(string: "file:///picked/track.gpx")!

        controller.handleIncomingExternalFileOpen(url: url, nowMilliseconds: 5_000)
        let firstRequest = controller.activeExternalFileOpenRequest
        controller.handleIncomingExternalFileOpen(url: url, nowMilliseconds: 5_500)

        #expect(firstRequest?.requestToken == "view|GPX||file:///picked/track.gpx#0")
        #expect(controller.activeExternalFileOpenRequest?.requestToken == firstRequest?.requestToken)

        controller.handleIncomingExternalFileOpen(url: url, nowMilliseconds: 6_100)
        #expect(controller.activeExternalFileOpenRequest?.requestToken == "view|GPX||file:///picked/track.gpx#1")
    }

    @Test func externalFileOpenWaitsForRootReadinessThenShowsConfirm() async {
        let leaf = NavRegion(
            id: "region-1",
            name: "Region 1",
            bounds: nil,
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [MapRegionProvider(id: "provider-1", name: "Provider", navRegions: [leaf])], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let url = URL(string: "file:///picked/canvas.geojson")!

        controller.handleIncomingExternalFileOpen(url: url, nowMilliseconds: 1_000)
        #expect(controller.activeExternalFileOpenRequest?.requestToken == "view|GEOJSON||file:///picked/canvas.geojson#0")
        #expect(controller.showsExternalFileOpenConfirmDialog == false)

        await controller.loadServerDataIfNeeded()

        #expect(controller.showsExternalFileOpenConfirmDialog)
        #expect(controller.activeExternalFileOpenRequest?.displayName == "canvas.geojson")
    }

    @Test func acceptingExternalFileOpenMovesConfirmedRequestIntoConfirmedSlot() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let url = URL(string: "file:///picked/track.gpx")!

        controller.handleIncomingExternalFileOpen(url: url, nowMilliseconds: 1_000)
        controller.advancePendingExternalFileOpenGateIfPossible(hasReadyRootRegion: true)
        controller.acceptPendingExternalFileOpenRequest()

        #expect(controller.activeShellRoute == .map)
        #expect(controller.activeExternalFileOpenRequest == nil)
        #expect(controller.confirmedExternalFileOpenRequest?.requestToken == "view|GPX||file:///picked/track.gpx#0")

        controller.consumeConfirmedExternalFileOpenRequestIfMatching(requestToken: "view|GPX||file:///picked/track.gpx#0")
        #expect(controller.confirmedExternalFileOpenRequest == nil)
    }

    @Test func unsupportedExternalFileOpenShowsNotice() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.handleIncomingExternalFileOpen(url: URL(string: "file:///picked/readme.txt")!, nowMilliseconds: 1_000)

        #expect(controller.externalFileOpenNotice == "Unsupported file type.")
        #expect(controller.activeExternalFileOpenRequest == nil)
    }

    @Test func sceneUIControlsUpdateRuntimeChildrenSeam() throws {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))

        controller.selectTarget(.online(target))
        controller.changeActivityState(to: .draw)
        controller.presentSheet(.layers)
        controller.setDisplayedRouteVisible(false)

        #expect(controller.sceneInput.uiState.activityState == .draw)
        #expect(controller.sceneInput.uiState.activeSheet == .layers)
        #expect(controller.sceneInput.uiState.isDisplayedRouteVisible == false)
        #expect(resolveMapSceneRuntimeChildren(input: controller.sceneInput).map(\.kind) == [
            .drawingOverlay,
            .drawingGestureOverlay,
            .layerSheet
        ])
    }

    @Test func restoringSnapshotUsesPersistedActionDockSide() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: MapSessionSnapshot(actionDockSide: .bottomLeft)),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.sceneInput.uiState.actionDockSide == .bottomLeft)
    }

    @Test func storedActionDockSideOverridesLegacySnapshotPreference() {
        let preferencesStorage = MapUIPreferencesStoreStub()
        let preferencesStore = MapUIPreferencesStore(storage: preferencesStorage)
        preferencesStore.saveActionDockSide(.bottomLeft)

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: MapSessionSnapshot(actionDockSide: .bottomRight)),
            mapUIPreferencesStore: preferencesStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.sceneInput.uiState.actionDockSide == .bottomLeft)
        #expect(controller.settingsState.actionDockSide == .bottomLeft)
    }

    @Test func settingActionDockSidePersistsPreferenceStoreValue() {
        let preferencesStorage = MapUIPreferencesStoreStub()
        let preferencesStore = MapUIPreferencesStore(storage: preferencesStorage)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            mapUIPreferencesStore: preferencesStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.setActionDockSide(.bottomLeft)

        #expect(preferencesStore.storedActionDockSide() == .bottomLeft)
    }

    @Test func resettingActionDockSideToDefaultClearsStoredPreference() {
        let preferencesStorage = MapUIPreferencesStoreStub()
        let preferencesStore = MapUIPreferencesStore(storage: preferencesStorage)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            mapUIPreferencesStore: preferencesStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.setActionDockSide(.bottomLeft)
        controller.setActionDockSide(.bottomRight)

        #expect(preferencesStore.storedActionDockSide() == nil)
    }

    @Test func actionDockSidePropagatesIntoSceneInput() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.setActionDockSide(.bottomLeft)

        #expect(controller.sceneInput.uiState.actionDockSide == .bottomLeft)
        #expect(controller.settingsState.actionDockSide == .bottomLeft)
        let placement = MapSceneChromePlacementState(
            input: controller.sceneInput,
            containerState: MapSceneContainerState(input: controller.sceneInput, selectedOnlineRegionName: nil)
        )
        #expect(placement.actionDockSide == .bottomLeft)
    }

    @Test func initializesSettingsStateFromUserAndRuntimeServerEnvironment() throws {
        let runtimeServerEnvironment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com/"),
            allowsRuntimeOverride: true
        )
        let preferencesStorage = MapUIPreferencesStoreStub()
        let controller = MapShellController(
            user: User(id: "user-1", displayName: "Test", email: "user@example.com"),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            runtimeServerEnvironment: runtimeServerEnvironment,
            mapUIPreferencesStore: MapUIPreferencesStore(storage: preferencesStorage),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.settingsState.userID == "user-1")
        #expect(controller.settingsState.userEmail == "user@example.com")
        #expect(controller.settingsState.activeColorPreset == .teal)
        #expect(controller.settingsState.currentServerBaseURL == "https://example.com")
        #expect(controller.settingsState.showsDebugServerOverride)
    }

    @Test func storedActiveColorPresetRestoresIntoSettingsState() {
        let preferencesStorage = MapUIPreferencesStoreStub()
        let preferencesStore = MapUIPreferencesStore(storage: preferencesStorage)
        preferencesStore.saveActiveColorPreset(.red)

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            mapUIPreferencesStore: preferencesStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.settingsState.activeColorPreset == .red)
    }

    @Test func releaseLikeRuntimeEnvironmentHidesDebugServerOverride() {
        let runtimeServerEnvironment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com/"),
            allowsRuntimeOverride: false
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            runtimeServerEnvironment: runtimeServerEnvironment,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.settingsState.showsDebugServerOverride == false)
    }

    @Test func settingActiveColorPresetUpdatesSettingsState() {
        let preferencesStorage = MapUIPreferencesStoreStub()
        let preferencesStore = MapUIPreferencesStore(storage: preferencesStorage)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            mapUIPreferencesStore: preferencesStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.setActiveColorPreset(.red)

        #expect(controller.settingsState.activeColorPreset == .red)
        #expect(preferencesStore.storedActiveColorPreset() == .red)
    }

    @Test func mapTutorialStartsOnlyAfterUserOpensMap() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            tutorialProgressStore: TutorialProgressStore(storage: TutorialProgressStoreTestStorage()),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.tutorialCoordinator.activeTutorial?.id == nil)

        // Opening the map tab without a selected region must not start the tutorial.
        controller.showMapScreen()
        #expect(controller.tutorialCoordinator.activeTutorial?.id == nil)

        controller.selectTarget(.online(target))
        controller.showMapScreen()

        #expect(controller.tutorialCoordinator.activeTutorial?.id == .mapBasics)
        #expect(controller.tutorialCoordinator.currentStepIndex == 0)
    }

    @Test func completingMapTutorialPersistsCompletion() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let storage = TutorialProgressStoreTestStorage()
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            tutorialProgressStore: TutorialProgressStore(storage: storage),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectTarget(.online(target))
        controller.showMapScreen()
        #expect(controller.tutorialCoordinator.activeTutorial?.id == .mapBasics)
        controller.tutorialCoordinator.next()
        controller.tutorialCoordinator.next()
        controller.tutorialCoordinator.next()
        controller.tutorialCoordinator.next()
        controller.tutorialCoordinator.next()

        #expect(storage.values["tutorial_completed_mapBasics_user-1"] as? Bool == true)
        #expect(controller.tutorialCoordinator.activeTutorial?.id == nil)
    }

    @Test func resettingTutorialsAllowsThemToStartAgain() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let storage = TutorialProgressStoreTestStorage()
        let progressStore = TutorialProgressStore(storage: storage)
        for tutorialID in TutorialID.allCases {
            progressStore.markCompleted(tutorialID, userID: "user-1")
        }
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            tutorialProgressStore: progressStore,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.selectTarget(.online(target))
        controller.showMapScreen()
        #expect(controller.tutorialCoordinator.activeTutorial?.id == nil)

        controller.resetTutorials()
        for tutorialID in TutorialID.allCases {
            #expect(progressStore.hasCompleted(tutorialID, userID: "user-1") == false)
        }
        controller.showMapScreen()

        #expect(controller.tutorialCoordinator.activeTutorial?.id == .mapBasics)
    }


    @Test func applyingAndResettingDebugServerOverrideUpdatesSettingsStateAndConnectionMonitor() throws {
        let runtimeServerEnvironment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )
        let connectionMonitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            connectionMonitor: connectionMonitor,
            runtimeServerEnvironment: runtimeServerEnvironment,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        connectionMonitor.reportConnectionFailure()
        #expect(controller.hasServerConnectionIssue)
        connectionMonitor.reportConnectionSuccess()
        #expect(!controller.hasServerConnectionIssue)

        #expect(controller.isValidDebugServerBaseURL("http://10.0.2.2:9000/"))
        #expect(controller.isValidDebugServerBaseURL("https://example.com/path"))
        #expect(controller.isValidDebugServerBaseURL("https://example.com?query=1") == false)

        try controller.applyDebugServerBaseURLOverride(" http://10.0.2.2:9000/ ")

        #expect(controller.settingsState.currentServerBaseURL == "http://10.0.2.2:9000")
        #expect(connectionMonitor.tracks(url: try #require(URL(string: "http://10.0.2.2:9000/v1/available_regions"))))

        controller.resetDebugServerBaseURLOverride()

        #expect(controller.settingsState.currentServerBaseURL == "https://example.com")
        #expect(connectionMonitor.tracks(url: try #require(URL(string: "https://example.com/v1/available_regions"))))
    }

    @Test func activeStyleLoadedPopulatesSceneInputTileSourcesAndLayerGroups() async throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: MapSessionSnapshot(selectedTarget: .online(selectedTarget))),
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                                    availableStyleIDs: ["terrain"],
                                    defaultStyleID: "terrain",
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [MapStyle(id: "terrain", label: "Terrain")] }
        )

        await controller.loadServerDataIfNeeded()
        controller.handleActiveStyleLoaded(
            styleURI: controller.onlineRegionOpenEffect?.styleSelection?.styleURI,
            styleJSON: ##"{"version":8,"sources":{"imagery":{"type":"raster","tiles":["https://example.com/{z}/{x}/{y}.png"],"metadata":{"label":"Imagery","provider":"mapbox"},"legend":{"type":"color-scale","title":"Snow","items":[{"label":"L","color":"#FFFFFF"}]}}},"layer-groups":{"imagery":{"label":"Imagery","layers":["imagery-layer"]}},"layers":[{"id":"imagery-layer","type":"raster","source":"imagery"}]}"##
        )

        #expect(controller.sceneInput.tileSources.keys.sorted() == ["imagery"])
        #expect(controller.sceneInput.layerGroups.keys.sorted() == ["imagery"])
        #expect(resolveMapSceneRuntimeChildren(input: controller.sceneInput).map(\.kind).contains(.visibleLegends))
        #expect(resolveMapSceneRuntimeChildren(input: controller.sceneInput).map(\.kind).contains(.mapboxLogo))
    }

    @Test func activeLayerOpacityUpdatesSceneInputAndPersistsOverride() async throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let store = StubMapSessionStore(snapshot: MapSessionSnapshot(selectedTarget: .online(selectedTarget)))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                                    availableStyleIDs: ["terrain"],
                                    defaultStyleID: "terrain",
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [MapStyle(id: "terrain", label: "Terrain")] }
        )

        await controller.loadServerDataIfNeeded()
        controller.handleActiveStyleLoaded(
            styleURI: controller.onlineRegionOpenEffect?.styleSelection?.styleURI,
            styleJSON: ##"{"version":8,"sources":{"imagery":{"type":"raster","tiles":["https://example.com/{z}/{x}/{y}.png"],"metadata":{"label":"Imagery"}}},"layer-groups":{"imagery":{"label":"Imagery","layers":["imagery-layer"]}},"layers":[{"id":"imagery-layer","type":"raster","source":"imagery","paint":{"raster-opacity":0.6}}]}"##
        )

        controller.updateActiveLayerOpacity(groupID: "imagery", opacity: 0.25)

        #expect(controller.sceneInput.layerGroups["imagery"]?.opacity == 0.25)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        let onlineRegionOpenEffect = try #require(controller.onlineRegionOpenEffect)
        let overrideKey = try #require(
            resolveLayerOverrideKey(
                mapOpenKey: onlineRegionOpenEffect.mapOpenKey,
                styleID: onlineRegionOpenEffect.styleSelection?.styleID,
                styleURI: onlineRegionOpenEffect.styleSelection?.styleURI
            )
        )
        #expect(persistedSnapshot.savedLayerOverridesByKey[overrideKey]?["imagery"] == LayerGroupOverride(visible: true, opacity: 0.25))
    }

    @Test func disablingAllowLayeringNormalizesExclusiveGroupsAndPersistsOverrides() async throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let store = StubMapSessionStore(snapshot: MapSessionSnapshot(selectedTarget: .online(selectedTarget)))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                                    availableStyleIDs: ["terrain"],
                                    defaultStyleID: "terrain",
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [MapStyle(id: "terrain", label: "Terrain")] }
        )

        await controller.loadServerDataIfNeeded()
        controller.handleActiveStyleLoaded(
            styleURI: controller.onlineRegionOpenEffect?.styleSelection?.styleURI,
            styleJSON: ##"{"version":8,"sources":{"first":{"type":"raster","tiles":["https://example.com/first/{z}/{x}/{y}.png"],"metadata":{"label":"First"}},"second":{"type":"raster","tiles":["https://example.com/second/{z}/{x}/{y}.png"],"metadata":{"label":"Second"}}},"layer-groups":{"first":{"label":"First","layers":["first-layer"],"avoid_overlap":true},"second":{"label":"Second","layers":["second-layer"],"avoid_overlap":true}},"layers":[{"id":"first-layer","type":"raster","source":"first"},{"id":"second-layer","type":"raster","source":"second"}]}"##
        )
        controller.updateActiveAllowLayering(true)
        controller.updateActiveLayerVisibility(groupID: "second", isVisible: true)

        controller.updateActiveAllowLayering(false)

        #expect(controller.currentAllowLayering == false)
        #expect(controller.sceneInput.layerGroups["first"]?.visible == true)
        #expect(controller.sceneInput.layerGroups["second"]?.visible == false)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        let onlineRegionOpenEffect = try #require(controller.onlineRegionOpenEffect)
        let overrideKey = try #require(
            resolveLayerOverrideKey(
                mapOpenKey: onlineRegionOpenEffect.mapOpenKey,
                styleID: onlineRegionOpenEffect.styleSelection?.styleID,
                styleURI: onlineRegionOpenEffect.styleSelection?.styleURI
            )
        )
        #expect(persistedSnapshot.savedAllowLayeringByKey[overrideKey] == false)
        #expect(persistedSnapshot.savedLayerOverridesByKey[overrideKey]?["second"]?.visible == false)
    }

    @Test func preferredOnlineStyleIDPersistsByRegion() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.setPreferredOnlineStyleID("terrain", forRegion: "region-1")
        controller.setPreferredOnlineStyleID("satellite", forRegion: "region-2")

        #expect(controller.preferredOnlineStyleID(forRegion: "region-1") == "terrain")
        #expect(controller.preferredOnlineStyleID(forRegion: "region-2") == "satellite")
        #expect(controller.preferredOnlineStyleID(forRegion: "nonexistent") == nil)
        #expect(controller.preferredOnlineStyleID(forRegion: nil) == nil)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.preferredOnlineStyleIDsByRegion == [
            "region-1": "terrain",
            "region-2": "satellite"
        ])
    }

    @Test func controllerRestoresPreferredOnlineStyleIDsFromSnapshot() throws {
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(
                preferredOnlineStyleIDsByRegion: [
                    "region-1": "outdoors"
                ]
            )
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        #expect(controller.preferredOnlineStyleID(forRegion: "region-1") == "outdoors")
    }

    @Test func onlineRegionOpenEffectUsesPreferredStyleWhenPresent() async throws {
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(
                preferredOnlineStyleIDsByRegion: [
                    "region-1": "terrain"
                ]
            )
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                                    availableStyleIDs: ["terrain", "satellite"],
                                    defaultStyleID: "satellite",
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: {
                [MapStyle(id: "terrain", label: "Terrain"), MapStyle(id: "satellite", label: "Satellite")]
            }
        )

        await controller.loadServerDataIfNeeded()
        controller.selectTarget(.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))

        // Preferred style "terrain" should win over region default "satellite"
        #expect(controller.onlineRegionOpenEffect?.styleSelection?.styleID == "terrain")
    }

    @Test func regionsRefreshClearsPreferredOnlineStyleIDsWhenChanged() async throws {
        let store = StubMapSessionStore(
            snapshot: MapSessionSnapshot(
                preferredOnlineStyleIDsByRegion: ["region-1": "terrain"]
            )
        )
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                    ],
                    changed: true
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        await controller.loadServerDataIfNeeded()

        #expect(controller.preferredOnlineStyleID(forRegion: "region-1") == nil)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.preferredOnlineStyleIDsByRegion.isEmpty)
    }

    @Test func selectingOnlineBaseMapUpdatesPreferredStyleAndOpenEffect() async throws {
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let store = StubMapSessionStore(snapshot: MapSessionSnapshot(selectedTarget: .online(selectedTarget)))
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: {
                RefreshAvailableRegionsResult(
                    providers: [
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
                                    availableStyleIDs: ["terrain", "satellite"],
                                    defaultStyleID: "terrain",
                                    info: nil
                                )
                            ]
                        )
                    ],
                    changed: false
                )
            },
            loadCachedStyles: { [] },
            refreshStyles: {
                [
                    MapStyle(id: "terrain", label: "Terrain"),
                    MapStyle(id: "satellite", label: "Satellite")
                ]
            }
        )

        await controller.loadServerDataIfNeeded()
        controller.selectBaseMapStyle(MapStyle(id: "satellite", label: "Satellite"))

        #expect(controller.preferredOnlineStyleID(forRegion: "region-1") == "satellite")
        #expect(controller.onlineRegionOpenEffect?.styleSelection?.styleID == "satellite")
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.preferredOnlineStyleIDsByRegion == ["region-1": "satellite"])
    }

    @Test func layerOverrideUpdatesPersistByConcreteOverrideKey() throws {
        let store = StubMapSessionStore(snapshot: nil)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: store,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.updateLayerGroupOverride(
            layerOverrideKey: "online:region-1|terrain",
            groupID: "roads",
            visible: false,
            opacity: 0.25
        )
        controller.updateAllowLayering(
            layerOverrideKey: "online:region-1|terrain",
            allowLayering: true
        )

        #expect(controller.layerOverrides(for: "online:region-1|terrain") == [
            "roads": LayerGroupOverride(visible: false, opacity: 0.25)
        ])
        #expect(controller.allowLayering(for: "online:region-1|terrain") == true)
        let savedSnapshot = try #require(store.savedSnapshots.last)
        let persistedSnapshot = try #require(savedSnapshot)
        #expect(persistedSnapshot.savedLayerOverridesByKey == [
            "online:region-1|terrain": [
                "roads": LayerGroupOverride(visible: false, opacity: 0.25)
            ]
        ])
        #expect(persistedSnapshot.savedAllowLayeringByKey == [
            "online:region-1|terrain": true
        ])
    }
    @Test func creatingOfflineRegionFromMapBuildsVisibleCreateRequestAndRefreshesVisibleRows() async throws {
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 2, east: 3, south: 1, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: ["terrain"],
            defaultStyleID: "terrain",
            info: nil
        )
        let provider = MapRegionProvider(id: "provider-1", name: "Provider", navRegions: [region])
        let createdRow = OfflineRegionListItem(
            id: "offline-1",
            userLabel: "Saved region",
            bounds: RegionBounds(north: 1.5, east: 2.5, south: 1.1, west: 0.2),
            sourceRegionID: "region-1",
            metadataJSON: #"{"region_id":"offline-1"}"#,
            styleURI: "https://example.com/filtered.json"
        )
        let capturedRequest = LockedBox<VisibleOfflineRegionCreateRequest?>(nil)

        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            runtimeServerEnvironment: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com")
            ),
            loadCachedRegions: { [provider] },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [provider], changed: false) },
            loadCachedStyles: { [MapStyle(id: "terrain", label: "Terrain")] },
            refreshStyles: { [MapStyle(id: "terrain", label: "Terrain")] },
            createOfflineRegion: { request in
                capturedRequest.set(request)
                return [createdRow]
            }
        )

        await controller.loadServerDataIfNeeded()
        controller.openOnlineRegionFromRegions(region)
        await controller.createOfflineRegionFromMap(
            selection: OfflineRegionSelection(
                vertices: [
                    OfflineSelectionVertex(latitude: 1.1, longitude: 0.2),
                    OfflineSelectionVertex(latitude: 1.1, longitude: 2.5),
                    OfflineSelectionVertex(latitude: 1.5, longitude: 2.5),
                    OfflineSelectionVertex(latitude: 1.5, longitude: 0.2)
                ],
                userLabel: " Saved region ",
                minZoom: 9,
                maxZoom: 16
            ),
            defaultRegionMinimumZoom: 7,
            selectedSourceIDs: ["roads", "buildings"]
        )

        let request = try #require(capturedRequest.value)
        #expect(request.sourceRegionID == "region-1")
        #expect(request.sourceRegionName == "Region One")
        #expect(request.styleID == "terrain")
        #expect(request.onlineStyleURI == "https://example.com/v1/be/styles/terrain/style.json")
        #expect(request.sourceRegionBounds == RegionBounds(north: 2, east: 3, south: 1, west: 0))
        #expect(request.defaultRegionMinimumZoom == 7)
        #expect(request.selectedSourceIDs == ["roads", "buildings"])
        #expect(controller.offlineRegions == [createdRow])
        #expect(controller.errorMessage == nil)
    }

    @Test func subscriptionOptionsPresentReusablePaywall() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: StubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.presentSubscriptionOptions()

        #expect(controller.proFeaturePrompt == .subscription)
    }

    @Test func freeActivitySyncActionsPresentProPrompt() async throws {
        let controller = makeActivitySyncGateController()
        let recording = makeActivitySyncGateRecording()

        #expect(try await controller.performActivitySyncAction(.enable, recording: recording) == false)
        #expect(controller.proFeaturePrompt == .activitySync)

        controller.dismissProFeaturePrompt()

        #expect(try await controller.performActivitySyncAction(.retry, recording: recording) == false)
        #expect(controller.proFeaturePrompt == .activitySync)

        controller.dismissProFeaturePrompt()

        #expect(try await controller.performActivitySyncAction(.disable, recording: recording))
        #expect(controller.proFeaturePrompt == nil)
    }

    @Test func freeCloudActivityOpenPresentsProPromptBeforeNetworkRequest() async throws {
        let controller = makeActivitySyncGateController()

        try await controller.openCloudActivityInMemory(makeCloudOnlyActivityRow())

        #expect(controller.proFeaturePrompt == .activitySync)
    }

    @Test func expiredProCloudActivityOpenPresentsProPromptBeforeNetworkRequest() async throws {
        let entitlementsStore = EntitlementsStore()
        entitlementsStore.applyVerifiedEntitlements(
            UserEntitlements(isPro: true, expiresAt: Date(), productID: "pro")
        )
        let controller = makeActivitySyncGateController(entitlementsStore: entitlementsStore)

        try await controller.openCloudActivityInMemory(makeCloudOnlyActivityRow())

        #expect(controller.proFeaturePrompt == .activitySync)
    }

    @Test func freeActivityRestorePresentsProPromptBeforeNetworkRequest() async throws {
        let controller = makeActivitySyncGateController()

        #expect(try await controller.restoreRemoteActivity(makeCloudOnlyActivityRow()) == nil)
        #expect(controller.proFeaturePrompt == .activitySync)
    }

    @Test func activitySyncPromptDescribesCloudSyncBenefit() {
        #expect(ProFeaturePrompt.activitySync.id == "activity-sync")
        #expect(ProFeaturePrompt.activitySync.featureName == "Activity cloud sync")
        #expect(ProFeaturePrompt.activitySync.description == "Cloud sync for activities is part of Pro.")
        #expect(ProFeaturePrompt.activitySync.benefit == "Back up and restore your activities across devices.")
    }

    @Test func proActivitySyncActionsAndAutomaticSyncRemainAvailable() async throws {
        let entitlementsStore = EntitlementsStore()
        entitlementsStore.applyVerifiedEntitlements(
            UserEntitlements(isPro: true, expiresAt: .distantFuture, productID: "pro")
        )
        let controller = makeActivitySyncGateController(entitlementsStore: entitlementsStore)

        #expect(try await controller.performActivitySyncAction(.enable, recording: makeActivitySyncGateRecording()))
        #expect(controller.proFeaturePrompt == nil)

        controller.setAutomaticActivitySync(true)

        #expect(controller.settingsState.automaticActivitySync)
    }

    @Test func freeAutomaticActivitySyncShowsProPromptWithoutChangingSetting() {
        let controller = makeActivitySyncGateController()

        controller.setAutomaticActivitySync(true)

        #expect(!controller.settingsState.automaticActivitySync)
        #expect(controller.proFeaturePrompt == .activitySync)
    }

    @Test func localOnlyActivityDeletionInvalidatesMapPickerContent() async throws {
        let userID = "activity-delete-\(UUID().uuidString)"
        let repository = RecordingGPXRepository()
        defer { try? repository.deleteAllSavedRecordings(userID: userID) }
        _ = try repository.saveRoute(
            userID: userID,
            route: RecordedRoute(
                name: "Activity",
                exportedAtEpochMilliseconds: 1,
                recordedDurationMilliseconds: 60_000,
                points: [
                    RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1),
                    RecordedTrackPoint(latitude: -36.1, longitude: 148.1, timeEpochMilliseconds: 2)
                ],
                regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region", regionSlug: "region-1", source: "online")
            ),
            requestedFileName: "activity.gpx"
        )
        let recording = try #require(repository.listAllSavedRecordings(forUserID: userID).first)
        let controller = makeActivitySyncGateController(userID: userID)
        let initialRevision = controller.activityContentRevision

        try await controller.deleteSavedRecording(recording, deleteCloudCopy: false)

        #expect(controller.activityContentRevision == initialRevision + 1)
    }
}

@MainActor
private func makeActivitySyncGateController(
    userID: String = "user-1",
    entitlementsStore: EntitlementsStore? = nil
) -> MapShellController {
    MapShellController(
        user: User(id: userID, displayName: nil, email: nil),
        mapSessionStore: StubMapSessionStore(snapshot: nil),
        mapUIPreferencesStore: MapUIPreferencesStore(storage: MapUIPreferencesStoreStub()),
        loadCachedRegions: { nil },
        refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
        loadCachedStyles: { [] },
        refreshStyles: { [] },
        entitlementsStore: entitlementsStore ?? EntitlementsStore()
    )
}

private func makeActivitySyncGateRecording() -> SavedRouteRecording {
    SavedRouteRecording(
        id: "recording-1",
        name: "Activity",
        savedAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 1,
        backingFileURL: URL(fileURLWithPath: "/tmp/recording-1.gpx"),
        regionMetadata: RecordingRegionMetadata(
            regionID: "region-1",
            regionName: "Region",
            regionSlug: "region-1",
            source: "online"
        ),
        notes: ""
    )
}

private func makeCloudOnlyActivityRow() -> CloudOnlyActivityRow {
    CloudOnlyActivityRow(
        activity: ActivityCloudSummary(
            activityID: "activity-1",
            name: "Cloud activity",
            version: 1,
            sizeBytes: 1,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-01-01T00:00:00Z"
        ),
        inferredRegionID: nil,
        regionDisplayLabel: nil
    )
}

private final class LockedBox<Value> {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        storage = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func set(_ value: Value) {
        lock.lock()
        storage = value
        lock.unlock()
    }
}

private final class StubMapSessionStore: MapSessionStoring {
    let snapshot: MapSessionSnapshot?
    private(set) var savedSnapshots: [MapSessionSnapshot?] = []

    init(snapshot: MapSessionSnapshot?) {
        self.snapshot = snapshot
    }

    func loadSnapshot() throws -> MapSessionSnapshot? {
        snapshot
    }

    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws {
        savedSnapshots.append(snapshot)
    }
}

private final class MapUIPreferencesStoreStub: MapUIPreferencesKeyValueStoring {
    private var values: [String: String] = [:]

    func string(forKey defaultName: String) -> String? {
        values[defaultName]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value as? String
    }

    func removeObject(forKey defaultName: String) {
        values.removeValue(forKey: defaultName)
    }
}

private final class TutorialProgressStoreTestStorage: TutorialKeyValueStoring {
    var values: [String: Any] = [:]

    func object(forKey defaultName: String) -> Any? {
        values[defaultName]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }

    func removeObject(forKey defaultName: String) {
        values.removeValue(forKey: defaultName)
    }
}
