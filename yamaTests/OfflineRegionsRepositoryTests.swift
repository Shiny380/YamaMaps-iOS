import Foundation
import Testing
@testable import yama

@MainActor
struct OfflineRegionsRepositoryTests {
    @Test func initializeLoadsVisibleRegionsAndRetainsHiddenPacksInternally() async {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "visible-pack",
                    metadataJSON: #"{"region_id":"pack-1","source_region_id":"source-1","user_label":"Visible","is_hidden":false,"bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                ),
                NativeOfflinePackRecord(
                    nativePackID: "hidden-pack",
                    metadataJSON: #"{"region_id":"pack-hidden","source_region_id":"source-1","user_label":"Hidden","is_default_region":true,"is_hidden":true,"bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                )
            ],
            statuses: [:]
        )
        let repository = OfflineRegionsRepository(manager: manager)

        await repository.initializeIfNeeded()

        #expect(repository.initialized)
        #expect(repository.allRegions.map(\.id) == ["pack-1", "pack-hidden"])
        #expect(repository.offlineRegions.map(\.id) == ["pack-1"])
        #expect(repository.hiddenRegions.map(\.id) == ["pack-hidden"])
        #expect(repository.visibilitySplit.visible.map(\.id) == ["pack-1"])
    }

    @Test func initializeIfNeededRunsOnce() async {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "visible-pack",
                    metadataJSON: #"{"region_id":"pack-1","user_label":"Visible","bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                )
            ],
            statuses: [:]
        )
        let repository = OfflineRegionsRepository(manager: manager)

        await repository.initializeIfNeeded()
        await repository.initializeIfNeeded()

        #expect(await manager.listCallCount == 1)
    }

    @Test func ensureHiddenDefaultRegionExistsCreatesCanonicalHiddenPackOnce() async throws {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(packs: [], statuses: [:])
        let repository = OfflineRegionsRepository(manager: manager)

        let created = try await repository.ensureHiddenDefaultRegionExists(
            request: HiddenDefaultOfflineRegionRequest(
                sourceRegionID: "source-1",
                sourceRegionName: "Source One",
                styleURI: "https://example.com/v1/tiles/styles/terrain/style.json",
                styleID: "terrain",
                bounds: RegionBounds(north: 5, east: 6, south: 4, west: 3),
                minimumZoom: -2
            )
        )
        let reused = try await repository.ensureHiddenDefaultRegionExists(
            request: HiddenDefaultOfflineRegionRequest(
                sourceRegionID: "source-1",
                sourceRegionName: "Source One",
                styleURI: "https://example.com/v1/tiles/styles/terrain/style.json",
                styleID: "terrain",
                bounds: RegionBounds(north: 5, east: 6, south: 4, west: 3),
                minimumZoom: 8
            )
        )

        #expect(created.id == "region-default-source-1")
        #expect(created.userLabel == "region-default-source-1")
        #expect(created.isDefaultRegion)
        #expect(created.isHidden)
        #expect(repository.offlineRegions.isEmpty)
        #expect(repository.hiddenRegions.map(\.id) == ["region-default-source-1"])
        #expect(reused == created)
        #expect(await manager.createRequests.count == 1)
        #expect(await manager.createRequests.first?.minZoom == 0)
        #expect(await manager.createRequests.first?.maxZoom == 0)
        #expect(await manager.activatedNativePackIDs == ["region-default-source-1"])
    }

    @Test func createVisibleRegionCreatesFilteredPackAndHiddenDefaultSibling() async throws {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(packs: [], statuses: [:])
        let repository = OfflineRegionsRepository(
            manager: manager,
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            ),
            uuidGenerator: { UUID(uuidString: "123E4567-E89B-12D3-A456-426614174000")! },
            nowProvider: { Date(timeIntervalSince1970: 0) }
        )

        let created = try await repository.createVisibleRegion(
            request: VisibleOfflineRegionCreateRequest(
                selection: OfflineRegionSelection(
                    vertices: [
                        OfflineSelectionVertex(latitude: 1, longitude: 2),
                        OfflineSelectionVertex(latitude: 3, longitude: 4)
                    ],
                    userLabel: "   ",
                    minZoom: 5,
                    maxZoom: 9
                ),
                sourceRegionID: "source-1",
                sourceRegionName: "Source One",
                styleID: "terrain",
                onlineStyleURI: "https://example.com/v1/tiles/styles/terrain/style.json",
                sourceRegionBounds: RegionBounds(north: 10, east: 11, south: 8, west: 7),
                defaultRegionMinimumZoom: -4,
                selectedSourceIDs: ["roads", "contours"]
            )
        )

        #expect(created.id == "123e4567-e89b-12d3-a456-426614174000")
        #expect(created.userLabel.hasPrefix("source-1_"))
        #expect(!created.isHidden)
        #expect(!created.isDefaultRegion)
        #expect(created.sourceRegionID == "source-1")
        #expect(created.styleURI == "https://example.com/v1/be/filteredstyle/terrain?source=roads&source=contours")
        #expect(repository.hiddenRegions.map(\.id) == ["region-default-source-1"])
        #expect(repository.offlineRegions.map(\.id) == ["123e4567-e89b-12d3-a456-426614174000"])
        let createRequests = await manager.createRequests
        #expect(createRequests.map(\.nativePackID) == ["region-default-source-1", "123e4567-e89b-12d3-a456-426614174000"])
        #expect(createRequests[0].styleURI == "https://example.com/v1/tiles/styles/terrain/style.json")
        #expect(createRequests[0].minZoom == 0)
        #expect(createRequests[0].maxZoom == 0)
        #expect(createRequests[1].styleURI == "https://example.com/v1/be/filteredstyle/terrain?source=roads&source=contours")
        #expect(createRequests[1].minZoom == 5)
        #expect(createRequests[1].maxZoom == 9)
        let visibleMetadata = try #require(decodeOfflineRegionMetadata(createRequests[1].metadataJSON))
        #expect(visibleMetadata.regionID == "123e4567-e89b-12d3-a456-426614174000")
        #expect(visibleMetadata.sourceRegionID == "source-1")
        #expect(visibleMetadata.sourceRegionName == "Source One")
        #expect(visibleMetadata.userLabel == created.userLabel)
        #expect(visibleMetadata.url == "https://example.com/v1/be/filteredstyle/terrain?source=roads&source=contours")
        #expect(visibleMetadata.styleID == "terrain")
        #expect(visibleMetadata.selectedSourceIDs == ["roads", "contours"])
        #expect(!visibleMetadata.isDefaultRegion)
        #expect(!visibleMetadata.isHidden)
        #expect(await manager.activatedNativePackIDs == ["region-default-source-1", "123e4567-e89b-12d3-a456-426614174000"])
    }

    @Test func progressObserverUpdatesPercentAndClearsCompleteRows() async {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "native-visible",
                    metadataJSON: #"{"region_id":"visible-1","user_label":"Visible","bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                )
            ],
            statuses: [
                "native-visible": NativeOfflinePackStatus(completedResourceCount: 5, requiredResourceCount: 20)
            ]
        )
        let repository = OfflineRegionsRepository(manager: manager)

        await repository.initializeIfNeeded()
        #expect(repository.offlineRegions.first?.downloadPercent == 25)
        await manager.waitForProgressSubscription(nativePackID: "native-visible")

        await manager.sendProgress(
            nativePackID: "native-visible",
            status: NativeOfflinePackStatus(completedResourceCount: 10, requiredResourceCount: 20)
        )
        await waitUntil { repository.offlineRegions.first?.downloadPercent == 50 }
        #expect(repository.offlineRegions.first?.downloadPercent == 50)

        await manager.sendProgress(
            nativePackID: "native-visible",
            status: NativeOfflinePackStatus(completedResourceCount: 20, requiredResourceCount: 20)
        )
        await waitUntil { repository.offlineRegions.first?.downloadPercent == nil }
        #expect(repository.offlineRegions.first?.downloadPercent == nil)
    }

    private func waitUntil(
        attempts: Int = 20,
        condition: @escaping @MainActor () -> Bool
    ) async {
        for _ in 0..<attempts where !condition() {
            await Task.yield()
        }
    }

    @Test func renameRegionRewritesOnlyUserLabelAndUpdatesInMemoryRow() async throws {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "native-visible",
                    metadataJSON: #"{"region_id":"visible-1","source_region_id":"source-1","source_region_name":"Source One","user_label":"Old Name","style_id":"terrain","is_hidden":false,"bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                )
            ],
            statuses: [:]
        )
        let repository = OfflineRegionsRepository(manager: manager)

        await repository.initializeIfNeeded()
        let region = try #require(repository.offlineRegions.first)

        try await repository.renameRegion(region, requestedName: "  New Name  ")

        #expect(repository.offlineRegions.first?.userLabel == "New Name")
        let updateRequests = await manager.metadataUpdateRequests
        #expect(updateRequests.count == 1)
        #expect(updateRequests.first?.nativePackID == "native-visible")
        let updatedMetadata = try #require(decodeOfflineRegionMetadata(updateRequests.first?.metadataJSON))
        #expect(updatedMetadata.userLabel == "New Name")
        #expect(updatedMetadata.regionID == "visible-1")
        #expect(updatedMetadata.sourceRegionID == "source-1")
        #expect(updatedMetadata.sourceRegionName == "Source One")
        #expect(updatedMetadata.styleID == "terrain")
    }

    @Test func deleteRegionCancelsProgressObservationBeforeDeletingPack() async throws {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "native-visible",
                    metadataJSON: #"{"region_id":"visible-1","source_region_id":"source-1","user_label":"Visible","is_hidden":false,"bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                )
            ],
            statuses: [:]
        )
        let repository = OfflineRegionsRepository(manager: manager)

        await repository.initializeIfNeeded()
        await manager.waitForProgressSubscription(nativePackID: "native-visible")
        let region = try #require(repository.offlineRegions.first)

        try await repository.deleteRegion(region)

        #expect(await manager.deleteObservedTerminatedProgress(nativePackID: "native-visible") == true)
    }

    @Test func deleteRegionCascadesHiddenDefaultWhenLastVisibleSiblingIsRemoved() async throws {
        let manager = OfflineRegionsRepositoryStubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "native-visible",
                    metadataJSON: #"{"region_id":"visible-1","source_region_id":"source-1","user_label":"Visible","is_hidden":false,"bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                ),
                NativeOfflinePackRecord(
                    nativePackID: "native-default",
                    metadataJSON: #"{"region_id":"region-default-source-1","source_region_id":"source-1","user_label":"region-default-source-1","is_default_region":true,"is_hidden":true,"bounds":{"latN":2.0,"lonE":3.0,"latS":1.0,"lonW":0.0}}"#
                )
            ],
            statuses: [:]
        )
        let repository = OfflineRegionsRepository(manager: manager)

        await repository.initializeIfNeeded()
        let region = try #require(repository.offlineRegions.first)

        try await repository.deleteRegion(region)

        #expect(repository.allRegions.isEmpty)
        #expect(repository.offlineRegions.isEmpty)
        #expect(repository.hiddenRegions.isEmpty)
        #expect(await manager.deletedNativePackIDs == ["native-visible", "native-default"])
    }
}

@preconcurrency actor OfflineRegionsRepositoryStubNativeOfflinePackManager: NativeOfflinePackManaging {
    let packs: [NativeOfflinePackRecord]
    let statuses: [String: NativeOfflinePackStatus]
    private(set) var listCallCount = 0
    private(set) var createRequests: [NativeOfflinePackCreateRequest] = []
    private(set) var activatedNativePackIDs: [String] = []
    private(set) var metadataUpdateRequests: [(nativePackID: String, metadataJSON: String)] = []
    private(set) var deletedNativePackIDs: [String] = []
    private(set) var deleteObservedTerminatedProgressByPackID: [String: Bool] = [:]
    private var progressContinuations: [String: AsyncStream<NativeOfflinePackStatus>.Continuation] = [:]
    private var terminatedProgressPackIDs: Set<String> = []

    init(packs: [NativeOfflinePackRecord], statuses: [String: NativeOfflinePackStatus]) {
        self.packs = packs
        self.statuses = statuses
    }

    func listPacks() async throws -> [NativeOfflinePackRecord] {
        listCallCount += 1
        return packs
    }

    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus? {
        statuses[nativePackID]
    }

    nonisolated func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus> {
        AsyncStream { continuation in
            continuation.onTermination = { @Sendable _ in
                Task {
                    await self.markProgressTerminated(for: nativePackID)
                }
            }
            Task {
                await self.storeProgressContinuation(continuation, for: nativePackID)
            }
        }
    }

    func storeProgressContinuation(
        _ continuation: AsyncStream<NativeOfflinePackStatus>.Continuation,
        for nativePackID: String
    ) {
        progressContinuations[nativePackID] = continuation
    }

    func waitForProgressSubscription(nativePackID: String) async {
        while progressContinuations[nativePackID] == nil {
            await Task.yield()
        }
    }

    func sendProgress(nativePackID: String, status: NativeOfflinePackStatus) {
        progressContinuations[nativePackID]?.yield(status)
    }

    func markProgressTerminated(for nativePackID: String) {
        terminatedProgressPackIDs.insert(nativePackID)
        progressContinuations.removeValue(forKey: nativePackID)
    }

    func activatePack(nativePackID: String) async {
        activatedNativePackIDs.append(nativePackID)
    }

    func createPack(_ request: NativeOfflinePackCreateRequest) async throws -> NativeOfflinePackRecord {
        createRequests.append(request)
        let nativePackID = request.nativePackID
        let metadataJSON = request.metadataJSON
        let styleURI = request.styleURI
        return NativeOfflinePackRecord(
            nativePackID: nativePackID,
            metadataJSON: metadataJSON,
            styleURI: styleURI
        )
    }

    func updateMetadata(nativePackID: String, metadataJSON: String) async throws {
        metadataUpdateRequests.append((nativePackID: nativePackID, metadataJSON: metadataJSON))
    }

    func deleteObservedTerminatedProgress(nativePackID: String) -> Bool {
        deleteObservedTerminatedProgressByPackID[nativePackID] ?? false
    }

    func deletePack(nativePackID: String) async throws {
        for _ in 0..<50 where !terminatedProgressPackIDs.contains(nativePackID) {
            await Task.yield()
        }
        deleteObservedTerminatedProgressByPackID[nativePackID] = terminatedProgressPackIDs.contains(nativePackID)
        deletedNativePackIDs.append(nativePackID)
    }
}
