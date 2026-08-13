import Testing
@testable import yama

@MainActor
struct MapOpenKeyTests {
    @Test func onlineTargetProducesOnlineMapOpenKey() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let mapOpenKey = try #require(MapOpenKey(target: .online(target)))

        #expect(mapOpenKey.rawValue == "online:region-1")
        #expect(mapOpenKey.kind == .online)
        #expect(mapOpenKey.concreteMapIdentifier == "region-1")
    }

    @Test func offlineTargetUsesConcreteOfflinePackIdentityForMapOpenKey() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-42",
                sourceRegionID: "region-1"
            )
        )
        let mapOpenKey = try #require(MapOpenKey(target: .offline(target)))

        #expect(mapOpenKey.rawValue == "offline:pack-42")
        #expect(mapOpenKey.kind == .offline)
        #expect(mapOpenKey.concreteMapIdentifier == "pack-42")
    }

    @Test func differentConcreteMapKeysDiscardWorkInProgress() throws {
        let previousTarget = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-a",
                sourceRegionID: "region-1"
            )
        )
        let nextTarget = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-b",
                sourceRegionID: "region-1"
            )
        )

        #expect(
            shouldDiscardWorkInProgressForRegionOpen(
                previousMapOpenKey: MapOpenKey(target: .offline(previousTarget)),
                nextMapOpenKey: MapOpenKey(target: .offline(nextTarget))
            )
        )
    }

    @Test func layerOverrideKeyScopesToConcreteMapAndStyle() throws {
        let mapOpenKey = try #require(MapOpenKey(offlineRegionID: "pack-42"))

        #expect(
            resolveLayerOverrideKey(
                mapOpenKey: mapOpenKey,
                styleID: "terrain",
                styleURI: nil
            ) == "offline:pack-42|terrain"
        )
        #expect(
            resolveLayerOverrideKey(
                mapOpenKey: mapOpenKey,
                styleID: nil,
                styleURI: "asset://defaultstyle.json"
            ) == "offline:pack-42|asset://defaultstyle.json"
        )
    }
}
