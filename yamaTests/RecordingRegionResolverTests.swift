import Testing
@testable import yama

struct RecordingRegionResolverTests {
    @Test func recordingRegionIDPrefersCanonicalOnlineRegionIDForOfflineRegion() throws {
        let selectedTarget = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "download-1",
            sourceRegionID: "kosciuszko"
        ))

        let resolved = resolveRecordingRegionID(
            onlineRegion: nil,
            offlineMetadata: OfflineRegionMetadata(
                regionID: "download-1",
                sourceRegionID: "kosciuszko"
            ),
            activeRegionID: "download-1",
            selectedTarget: .offline(selectedTarget)
        )

        #expect(resolved == "kosciuszko")
    }

    @Test func recordingRegionIDFallsBackToActiveRegionIDWhenCanonicalSourceMissing() throws {
        let selectedTarget = try #require(SelectedOfflineMapTarget(offlineRegionID: "download-1"))

        let resolved = resolveRecordingRegionID(
            onlineRegion: nil,
            offlineMetadata: OfflineRegionMetadata(regionID: "download-1"),
            activeRegionID: "download-1",
            selectedTarget: .offline(selectedTarget)
        )

        #expect(resolved == "download-1")
    }

    @Test func recordingRegionIDPrefersOnlineRegionWhenAvailable() throws {
        let onlineRegion = NavRegion(
            id: "kosciuszko",
            name: "Kosciuszko",
            bounds: RegionBounds(north: -35.5, east: 149.5, south: -36.5, west: 148.5),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let selectedTarget = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "download-1",
            sourceRegionID: "ignored-offline-source"
        ))

        let resolved = resolveRecordingRegionID(
            onlineRegion: onlineRegion,
            offlineMetadata: OfflineRegionMetadata(
                regionID: "download-1",
                sourceRegionID: "ignored-offline-source"
            ),
            activeRegionID: "download-1",
            selectedTarget: .offline(selectedTarget)
        )

        #expect(resolved == "kosciuszko")
    }

    @Test func currentRecordingRegionMetadataCapturesOnlineState() throws {
        let onlineRegion = NavRegion(
            id: "region-1",
            name: "Kosciuszko National Park",
            bounds: RegionBounds(north: -35.5, east: 149.5, south: -36.5, west: 148.5),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let selectedTarget = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let mapOpenKey = try #require(MapOpenKey(onlineRegionID: "region-1"))

        let metadata = resolveCurrentRecordingRegionMetadata(
            onlineRegion: onlineRegion,
            offlineMetadata: nil,
            activeRegionID: "region-1",
            activeRegionName: "Kosciuszko National Park",
            selectedTarget: .online(selectedTarget),
            currentMapOpenKey: mapOpenKey,
            activeRegionBounds: RegionBounds(north: 10, east: 20, south: -10, west: -20)
        )

        #expect(metadata?.regionID == "region-1")
        #expect(metadata?.regionName == "Kosciuszko National Park")
        #expect(metadata?.regionSlug == "kosciuszko_national_park")
        #expect(metadata?.source == "online")
        #expect(metadata?.mapOpenKey == "online:region-1")
        #expect(metadata?.bounds == RecordingRegionBounds(north: 10, east: 20, south: -10, west: -20))
    }

    @Test func currentRecordingRegionMetadataUsesOfflineCanonicalLabelAndID() throws {
        let selectedTarget = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-1",
            sourceRegionID: "region-1"
        ))
        let mapOpenKey = try #require(MapOpenKey(offlineRegionID: "pack-1"))

        let metadata = resolveCurrentRecordingRegionMetadata(
            onlineRegion: nil,
            offlineMetadata: OfflineRegionMetadata(
                regionID: "pack-1",
                sourceRegionID: "region-1",
                sourceRegionName: "Region One"
            ),
            activeRegionID: "pack-1",
            activeRegionName: nil,
            selectedTarget: .offline(selectedTarget),
            currentMapOpenKey: mapOpenKey,
            activeRegionBounds: RegionBounds(north: 3, east: 4, south: 1, west: 2)
        )

        #expect(metadata?.regionID == "region-1")
        #expect(metadata?.regionName == "Region One")
        #expect(metadata?.regionSlug == "region_one")
        #expect(metadata?.source == "offline")
        #expect(metadata?.mapOpenKey == "offline:pack-1")
    }
}
