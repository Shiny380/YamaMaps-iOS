import Foundation
import Testing
@testable import yama

@MainActor
struct LibraryCanvasSupportTests {
    @Test func buildLibraryOfflineRegionSourcesUsesMetadataRegionIDWithoutOfflinePackIDFallback() {
        let sources = buildLibraryOfflineRegionSources(
            offlineRegions: [
                OfflineRegionListItem(
                    id: "offline-download-1",
                    userLabel: "Offline",
                    bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
                    sourceRegionID: "beta",
                    metadataJSON: nil
                ),
                OfflineRegionListItem(
                    id: "offline-download-2",
                    userLabel: "Offline 2",
                    bounds: RegionBounds(north: 3, east: 3, south: 2, west: 2),
                    sourceRegionID: "gamma",
                    metadataJSON: "{\"region_id\":\"download-2\",\"source_region_name\":\"Gamma Basin\"}"
                )
            ]
        )

        #expect(sources.count == 2)
        #expect(sources[0].regionID == nil)
        #expect(sources[0].sourceRegionID == "beta")
        #expect(sources[1].regionID == "download-2")
        #expect(sources[1].sourceRegionName == "Gamma Basin")
    }

    @Test func buildLibraryRegionLabelsUsesOnlineNamesThenOfflineMetadataThenRawID() {
        let labels = buildLibraryRegionLabels(
            availableRegionsRoot: NavRegion(
                id: "root",
                name: "Root",
                bounds: nil,
                available: true,
                subRegions: [
                    NavRegion(
                        id: "alpha",
                        name: "Alpha Range",
                        bounds: nil,
                        available: true,
                        subRegions: [],
                        availableStyleIDs: [],
                        defaultStyleID: nil,
                        info: nil
                    )
                ],
                availableStyleIDs: [],
                defaultStyleID: nil,
                info: nil
            ),
            offlineSources: [
                LibraryOfflineRegionSource(
                    regionID: "offline-download-1",
                    sourceRegionID: "beta",
                    sourceRegionName: "Beta Plateau"
                ),
                LibraryOfflineRegionSource(
                    regionID: "offline-download-2",
                    sourceRegionID: "alpha",
                    sourceRegionName: "Stale Alpha Name"
                )
            ]
        )

        #expect(labels["alpha"] == "Alpha Range")
        #expect(labels["beta"] == "Beta Plateau")
        #expect(labels["offline-download-1"] == "Beta Plateau")
        #expect(resolveLibraryRegionDisplayLabel(regionID: "raw-id", regionLabelsByID: labels) == "raw-id")
    }

    @Test func resolveLibraryRegionDisplayLabelReturnsUnknownRegionForBlankID() {
        #expect(resolveLibraryRegionDisplayLabel(regionID: "   ", regionLabelsByID: [:]) == "Unknown region")
    }

    @Test func buildCanvasLibraryGroupsSortsGroupsAndItemsLikeAndroid() {
        let olderAlpha = savedCanvas(id: "canvas-1", regionID: "alpha", updatedAt: 100)
        let newerAlpha = savedCanvas(id: "canvas-2", regionID: "alpha", updatedAt: 300)
        let beta = savedCanvas(id: "canvas-3", regionID: "beta", updatedAt: 200)

        let groups = buildCanvasLibraryGroups(
            canvases: [beta, olderAlpha, newerAlpha],
            regionLabelsByID: [
                "alpha": "Alpha Range",
                "beta": "Beta Plateau"
            ]
        )

        #expect(groups.map(\.regionDisplayLabel) == ["Alpha Range", "Beta Plateau"])
        #expect(groups.first?.items.map(\.canvas.id) == ["canvas-2", "canvas-1"])
    }

    @Test func buildRecordingLibraryGroupsUsesRecordingRegionMetadataForGrouping() {
        let older = savedRecording(id: "recording-2", regionID: "gamma", updatedAt: 100)
        let newer = savedRecording(id: "recording-1", regionID: "gamma", updatedAt: 400)

        let groups = buildRecordingLibraryGroups(
            recordings: [older, newer],
            regionLabelsByID: ["gamma": "Gamma Basin"]
        )

        #expect(groups.count == 1)
        #expect(groups.first?.regionDisplayLabel == "Gamma Basin")
        #expect(groups.first?.items.map(\.recording.id) == ["recording-1", "recording-2"])
    }

    @Test func resolveLibraryCanvasOpenDecisionPromptsForDirtyCrossRegionOpen() {
        let session = DrawingCanvasSessionState()
        session.loadedCanvasRegionID = "region-1"
        session.currentCanvasName = "Draft"

        let decision = resolveLibraryCanvasOpenDecision(
            savedCanvas: savedCanvas(id: "canvas-2", regionID: "region-2", updatedAt: 10),
            requestToken: 7,
            currentRegionID: "region-1",
            drawingCanvasSession: session,
            currentSavedCanvases: [],
            canOpenTargetRegion: true
        )

        guard case let .promptToSave(pending, saveName) = decision else {
            Issue.record("Expected promptToSave decision")
            return
        }

        #expect(pending.request.requestToken == 7)
        #expect(pending.request.regionID == "region-2")
        #expect(saveName == "Draft")
    }

    @Test func resolveLibraryCanvasOpenDecisionNavigatesWhenCleanOrSameRegion() {
        let session = DrawingCanvasSessionState()
        session.loadedCanvasRegionID = "region-1"
        let saved = savedCanvas(id: "canvas-2", regionID: "region-1", updatedAt: 10)

        let decision = resolveLibraryCanvasOpenDecision(
            savedCanvas: saved,
            requestToken: 9,
            currentRegionID: "region-1",
            drawingCanvasSession: session,
            currentSavedCanvases: [],
            canOpenTargetRegion: true
        )

        #expect(decision == .navigate(LibraryCanvasOpenPayload(requestToken: 9, regionID: "region-1", canvasID: "canvas-2", canvasName: "canvas-2")))
    }

    @Test func resolvedCanvasAndImportedGeoJSONActionsUseCanvasRoutingRules() {
        let canvasPayload = LibraryCanvasOpenPayload(
            requestToken: 1,
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Canvas One"
        )

        #expect(resolveCanvasResolvedMapOpenAction(.openCanvas(canvasPayload)) == canvasPayload)
        #expect(resolveCanvasResolvedMapOpenAction(.openImportedGPX(RouteDisplayPayload(recordingID: "r", regionID: "region-1", name: "GPX", pointCount: 1))) == nil)
        #expect(shouldConsumeImportedGeoJSONResolvedOpenAction(.openImportedGeoJSON(ImportedGeoJSONOpenPayload(regionID: "region-1", canvasID: "canvas-1", canvasName: "Canvas One"))))
    }
}

private func savedCanvas(id: String, regionID: String, updatedAt: Int64) -> SavedCanvas {
    SavedCanvas(
        id: id,
        userID: "user-1",
        regionID: regionID,
        info: CanvasInfo(title: id, notes: ""),
        createdAtEpochMilliseconds: updatedAt - 1,
        updatedAtEpochMilliseconds: updatedAt,
        drawings: []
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
