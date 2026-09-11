import Foundation
import Testing
@testable import yama

@MainActor
struct LibraryDataLoaderTests {
    @Test func buildLibraryLocalLoadResultBuildsGroupedContent() {
        let result = buildLibraryLocalLoadResult(
            canvases: [
                savedCanvas(id: "canvas-2", regionID: "alpha", updatedAt: 20),
                savedCanvas(id: "canvas-1", regionID: "alpha", updatedAt: 10)
            ],
            recordings: [savedRecording(id: "recording-1", regionID: "beta", updatedAt: 30)],
            regionLabelsByID: [
                "alpha": "Alpha Range",
                "beta": "Beta Plateau"
            ]
        )

        #expect(result.content.canvasGroups.count == 1)
        #expect(result.content.canvasGroups.first?.items.map(\.canvas.id) == ["canvas-2", "canvas-1"])
        #expect(result.content.recordingGroups.first?.regionDisplayLabel == "Beta Plateau")
        #expect(result.regionLabelsByID["alpha"] == "Alpha Range")
    }

    @Test func reconcileLibraryContentRebuildsCanvasGroupsFromCoordinatorResult() async throws {
        let reconciler = FakeLibraryCanvasReconciler(
            result: GeoJSONSyncReconcileResult(
                canvases: [
                    savedCanvas(
                        id: "canvas-1",
                        regionID: "alpha",
                        updatedAt: 40,
                        cloud: SavedCanvasCloudState(syncEnabled: true, syncStatus: .clean)
                    )
                ]
            )
        )

        let update = try await reconcileLibraryContent(
            userID: "user-1",
            regionLabelsByID: ["alpha": "Alpha Range"],
            regionCandidates: [],
            reconciler: reconciler
        )

        #expect(reconciler.requestedUserID == "user-1")
        #expect(update.canvasGroups.count == 1)
        #expect(update.canvasGroups.first?.items.first?.sync.label == "Synced")
        #expect(update.reconcileResult.userMessage == nil)
    }
}

private func savedCanvas(
    id: String,
    regionID: String,
    updatedAt: Int64,
    cloud: SavedCanvasCloudState = SavedCanvasCloudState()
) -> SavedCanvas {
    SavedCanvas(
        id: id,
        userID: "user-1",
        regionID: regionID,
        info: CanvasInfo(title: id, notes: ""),
        createdAtEpochMilliseconds: updatedAt - 1,
        updatedAtEpochMilliseconds: updatedAt,
        drawings: [],
        cloud: cloud
    )
}

private func savedRecording(id: String, regionID: String, updatedAt: Int64) -> SavedRouteRecording {
    SavedRouteRecording(
        id: id,
        name: id,
        savedAtEpochMilliseconds: updatedAt - 1,
        updatedAtEpochMilliseconds: updatedAt,
        backingFileURL: URL(fileURLWithPath: "/tmp/\(id).gpx"),
        regionMetadata: RecordingRegionMetadata(
            regionID: regionID,
            regionName: regionID,
            regionSlug: regionID,
            source: "online"
        ),
        notes: ""
    )
}

private final class FakeLibraryCanvasReconciler: LibraryCanvasReconciling {
    let result: GeoJSONSyncReconcileResult
    private(set) var requestedUserID: String?

    init(result: GeoJSONSyncReconcileResult) {
        self.result = result
    }

    func reconcileLibraryCanvases(
        userID: String,
        regionCandidates: [MapRegionBoundsCandidate]
    ) async throws -> GeoJSONSyncReconcileResult {
        requestedUserID = userID
        return result
    }

    func cloudOnlyPlans(userID: String) throws -> [GeoJSONRemoteCacheEntry] {
        []
    }
}
