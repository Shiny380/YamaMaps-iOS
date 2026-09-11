import Foundation
import Testing
@testable import yama

@MainActor
struct LibraryStoreTests {
    @Test func localContentLoadsOnceForUnchangedContext() async {
        let counter = LibraryStoreCallCounter()
        let store = LibraryStore(
            userID: "user-1",
            canvasRepository: CanvasRepository(),
            localContentLoader: { _, _, _ in
                counter.increment()
                return buildLibraryLocalLoadResult(
                    canvases: [libraryStoreCanvas(id: "canvas-1")],
                    recordings: [],
                    regionLabelsByID: ["region-1": "Region One"]
                )
            }
        )

        await store.ensureLocalContent(availableRegionsRoot: nil, offlineRegions: [])
        await store.ensureLocalContent(availableRegionsRoot: nil, offlineRegions: [])

        #expect(counter.value == 1)
        #expect(store.content.canvasGroups.first?.items.first?.canvas.id == "canvas-1")
    }

    @Test func refreshLoadedLocalContentReloadsOnlyAfterInitialLoad() async {
        let counter = LibraryStoreCallCounter()
        let store = LibraryStore(
            userID: "user-1",
            canvasRepository: CanvasRepository(),
            localContentLoader: { _, _, _ in
                counter.increment()
                return buildLibraryLocalLoadResult(canvases: [], recordings: [], regionLabelsByID: [:])
            }
        )

        await store.refreshLoadedLocalContent()
        await store.ensureLocalContent(availableRegionsRoot: nil, offlineRegions: [])
        await store.refreshLoadedLocalContent()

        #expect(counter.value == 2)
    }

    @Test func remoteReconciliationRunsForEveryRequest() async {
        let reconciler = LibraryStoreReconciler()
        let store = LibraryStore(
            userID: "user-1",
            canvasRepository: CanvasRepository(),
            reconciler: reconciler,
            localContentLoader: { _, _, _ in
                buildLibraryLocalLoadResult(
                    canvases: [],
                    recordings: [],
                    regionLabelsByID: [:]
                )
            }
        )

        await store.ensureLocalContent(availableRegionsRoot: nil, offlineRegions: [])
        await store.reconcileRemoteContent()
        await store.reconcileRemoteContent()
        await store.reconcileRemoteContent()

        #expect(reconciler.requestCount == 3)
    }
}

private final class LibraryStoreCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private final class LibraryStoreReconciler: LibraryCanvasReconciling {
    private(set) var requestCount = 0

    func reconcileLibraryCanvases(
        userID: String,
        regionCandidates: [MapRegionBoundsCandidate]
    ) async throws -> GeoJSONSyncReconcileResult {
        requestCount += 1
        return GeoJSONSyncReconcileResult(canvases: [])
    }

    func cloudOnlyPlans(userID: String) throws -> [GeoJSONRemoteCacheEntry] {
        []
    }
}

private func libraryStoreCanvas(id: String) -> SavedCanvas {
    SavedCanvas(
        id: id,
        userID: "user-1",
        regionID: "region-1",
        info: CanvasInfo(title: id, notes: ""),
        createdAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 2,
        drawings: []
    )
}
