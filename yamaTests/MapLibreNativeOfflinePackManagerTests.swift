import Testing
@testable import yama

struct MapLibreNativeOfflinePackManagerTests {
    @Test func resolvedNativePackIDPrefersMetadataRegionID() {
        let metadataJSON = #"{"region_id":"visible-pack-1"}"#

        let resolved = resolvedNativePackID(
            metadataJSON: metadataJSON,
            fallbackNativePackID: "fallback-pack"
        )

        #expect(resolved == "visible-pack-1")
    }

    @Test func resolvedNativePackIDFallsBackWhenMetadataMissingRegionID() {
        let metadataJSON = #"{"user_label":"Saved"}"#

        let resolved = resolvedNativePackID(
            metadataJSON: metadataJSON,
            fallbackNativePackID: "fallback-pack"
        )

        #expect(resolved == "fallback-pack")
    }

    @Test func nativeOfflinePackStatusTreatsCompleteStateAsComplete() {
        let status = nativeOfflinePackStatus(
            completedResourceCount: 0,
            requiredResourceCount: 10,
            stateIsComplete: true
        )

        #expect(status.completedResourceCount == 0)
        #expect(status.requiredResourceCount == 10)
        #expect(status.isComplete)
    }

    @Test func nativeOfflinePackStatusTreatsCompletedCountsAsComplete() {
        let status = nativeOfflinePackStatus(
            completedResourceCount: 10,
            requiredResourceCount: 10,
            stateIsComplete: false
        )

        #expect(status.isComplete)
    }

    @Test func cachedPackSnapshotRequiresFreshPriming() {
        #expect(shouldUseCachedPackSnapshot(hasLoadedFreshPackSnapshot: false, cachedPacks: [1, 2]) == false)
        #expect(shouldUseCachedPackSnapshot(hasLoadedFreshPackSnapshot: true, cachedPacks: nil) == false)
        #expect(shouldUseCachedPackSnapshot(hasLoadedFreshPackSnapshot: true, cachedPacks: [1, 2]))
    }

    @Test func reloadedPackSnapshotWaitsForSettingChange() {
        #expect(shouldFinishReloadedPackSnapshot(changeKind: .setting, packs: [1]) == true)
        #expect(shouldFinishReloadedPackSnapshot(changeKind: .insertion, packs: [1]) == false)
        #expect(shouldFinishReloadedPackSnapshot(changeKind: .setting, packs: nil) == false)
    }
}
