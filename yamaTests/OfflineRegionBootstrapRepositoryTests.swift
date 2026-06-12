import Foundation
import Testing
@testable import yama

@MainActor
struct OfflineRegionBootstrapRepositoryTests {
    @Test func bootstrapParsesExistingPacksSplitsHiddenAndResumesValidOnes() async throws {
        let manager = StubNativeOfflinePackManager(
            packs: [
                NativeOfflinePackRecord(
                    nativePackID: "native-visible",
                    metadataJSON: """
                    {"region_id":"visible-1","source_region_id":"source-1","source_region_name":"Source One","user_label":"Visible One","url":"https://example.com/visible.json","style_id":"terrain","selected_source_ids":["roads"],"is_default_region":false,"is_hidden":false,"bounds":{"latN":5.0,"lonE":6.0,"latS":4.0,"lonW":3.0}}
                    """,
                    styleURI: nil
                ),
                NativeOfflinePackRecord(
                    nativePackID: "native-hidden",
                    metadataJSON: """
                    {"region_id":"region-default-source-1","source_region_id":"source-1","source_region_name":"Source One","user_label":"region-default-source-1","url":"https://example.com/default.json","style_id":"terrain","selected_source_ids":[],"is_default_region":true,"is_hidden":true,"bounds":{"latN":8.0,"lonE":9.0,"latS":1.0,"lonW":0.0}}
                    """,
                    styleURI: nil
                ),
                NativeOfflinePackRecord(
                    nativePackID: "broken",
                    metadataJSON: "{bad json",
                    styleURI: "https://example.com/bad.json"
                )
            ],
            statuses: [
                "native-visible": NativeOfflinePackStatus(completedResourceCount: 25, requiredResourceCount: 100),
                "native-hidden": NativeOfflinePackStatus(completedResourceCount: 10, requiredResourceCount: 10)
            ]
        )
        let repository = OfflineRegionBootstrapRepository(manager: manager)

        let result = await repository.initializeIfNeeded()

        #expect(result.split.all.count == 2)
        #expect(result.split.visible.map(\.id) == ["visible-1"])
        #expect(result.split.hidden.map(\.id) == ["region-default-source-1"])
        #expect(result.split.all.first(where: { $0.id == "visible-1" })?.downloadPercent == 25)
        #expect(result.split.all.first(where: { $0.id == "region-default-source-1" })?.downloadPercent == nil)
        #expect(result.activatedNativePackIDs == ["native-visible", "native-hidden"])
        #expect(result.skippedNativePackIDs == ["broken"])
        #expect(result.nativePackIDsByRegionID == [
            "visible-1": "native-visible",
            "region-default-source-1": "native-hidden"
        ])
        #expect(await manager.activatedNativePackIDs == ["native-visible", "native-hidden"])
    }

    @Test func initializeIfNeededRunsOnce() async {
        let manager = StubNativeOfflinePackManager(
            packs: [NativeOfflinePackRecord(nativePackID: "native-visible", metadataJSON: #"{"region_id":"visible-1","user_label":"Visible","bounds":{"latN":1.0,"lonE":2.0,"latS":0.0,"lonW":-1.0}}"#)],
            statuses: [:]
        )
        let repository = OfflineRegionBootstrapRepository(manager: manager)

        _ = await repository.initializeIfNeeded()
        _ = await repository.initializeIfNeeded()

        #expect(await manager.listCallCount == 1)
        #expect(await manager.statusRequests == ["native-visible"])
    }

    @Test func bootstrapUsesNativePackIDAndZeroBoundsFallbacksWhenMetadataOmitsThem() {
        let item = bootstrapOfflineRegionItem(
            from: NativeOfflinePackRecord(
                nativePackID: "native-1",
                metadataJSON: #"{"user_label":"Unnamed-ish"}"#,
                styleURI: "https://example.com/offline.json"
            ),
            status: NativeOfflinePackStatus(completedResourceCount: 0, requiredResourceCount: 0)
        )

        #expect(item?.id == "native-1")
        #expect(item?.userLabel == "Unnamed-ish")
        #expect(item?.bounds == RegionBounds(north: 0, east: 0, south: 0, west: 0))
        #expect(item?.styleURI == "https://example.com/offline.json")
        #expect(item?.downloadPercent == 0)
    }
}

@preconcurrency actor StubNativeOfflinePackManager: NativeOfflinePackManaging {
    let packs: [NativeOfflinePackRecord]
    let statuses: [String: NativeOfflinePackStatus]
    private(set) var activatedNativePackIDs: [String] = []
    private(set) var listCallCount = 0
    private(set) var statusRequests: [String] = []

    init(packs: [NativeOfflinePackRecord], statuses: [String: NativeOfflinePackStatus]) {
        self.packs = packs
        self.statuses = statuses
    }

    func listPacks() async throws -> [NativeOfflinePackRecord] {
        listCallCount += 1
        return packs
    }

    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus? {
        statusRequests.append(nativePackID)
        return statuses[nativePackID]
    }

    nonisolated func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus> {
        AsyncStream { $0.finish() }
    }

    func activatePack(nativePackID: String) async {
        activatedNativePackIDs.append(nativePackID)
    }

    func createPack(_ request: NativeOfflinePackCreateRequest) async throws -> NativeOfflinePackRecord {
        NativeOfflinePackRecord(
            nativePackID: request.nativePackID,
            metadataJSON: request.metadataJSON,
            styleURI: request.styleURI
        )
    }

    func updateMetadata(nativePackID: String, metadataJSON: String) async throws {}

    func deletePack(nativePackID: String) async throws {}
}
