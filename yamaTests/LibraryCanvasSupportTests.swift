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

    @Test func buildCanvasLibraryGroupsSortsGroupsItemsAndDerivesSyncState() {
        let olderAlpha = savedCanvas(id: "canvas-1", regionID: "alpha", updatedAt: 100)
        let newerAlpha = savedCanvas(
            id: "canvas-2",
            regionID: "alpha",
            updatedAt: 300,
            cloud: SavedCanvasCloudState(syncEnabled: true, syncStatus: .clean),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-1")
        )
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
        #expect(groups.first?.items.first?.sync.label == "Synced")
        #expect(groups.first?.items.first?.showsPublishedBadge == true)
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

    @Test func buildPlanLibraryGroupsSortsLocalAndCloudRowsByUpdatedAtDescending() {
        let localGroups = buildCanvasLibraryGroups(
            canvases: [savedCanvas(id: "local", regionID: "gamma", updatedAt: 2_000)],
            regionLabelsByID: ["gamma": "Gamma Basin"]
        )
        let cloud = CloudOnlyPlanRow(
            summary: GeoJSONPrivateDocumentListItem(
                documentID: "cloud",
                name: "Cloud plan",
                version: 1,
                sizeBytes: 10,
                createdAt: "1970-01-01T00:00:00Z",
                updatedAt: "1970-01-01T00:00:01Z",
                publishedSlug: nil
            ),
            inferredRegionID: "gamma",
            regionDisplayLabel: "Gamma Basin"
        )

        let groups = buildPlanLibraryGroups(localGroups: localGroups, cloudOnlyRows: [cloud])

        #expect(groups.first?.items.map(\.id) == ["local:local", "cloud:cloud"])
    }

    @Test func buildActivityLibraryGroupsMergesLocalAndCloudRowsByCanonicalRegionID() {
        let localGroups = buildRecordingLibraryGroups(
            recordings: [savedRecording(id: "recording-1", regionID: "gamma", updatedAt: 400)],
            regionLabelsByID: ["gamma": "Gamma Basin"]
        )
        let cloud = CloudOnlyActivityRow(
            activity: ActivityCloudSummary(
                activityID: "activity-1",
                name: "Cloud walk",
                version: 1,
                sizeBytes: 10,
                createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-01T00:00:00Z"
            ),
            inferredRegionID: " gamma ",
            regionDisplayLabel: "Gamma Basin"
        )

        let groups = buildActivityLibraryGroups(localGroups: localGroups, cloudOnlyActivities: [cloud])

        #expect(groups.count == 1)
        #expect(groups[0].title == "Gamma Basin")
        #expect(groups[0].items.count == 2)
        #expect(groups[0].items.map(\.id) == ["cloud:activity-1", "local:recording-1"])
    }

    @Test func cloudOnlyPlansNormalizesRegionIDs() {
        let row = CloudOnlyPlanRow(
            summary: GeoJSONPrivateDocumentListItem(
                documentID: "plan-1",
                name: "Cloud plan",
                version: 1,
                sizeBytes: 10,
                createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-01T00:00:00Z",
                publishedSlug: nil
            ),
            inferredRegionID: " gamma ",
            regionDisplayLabel: "Gamma Basin"
        )

        #expect(cloudOnlyPlans(forRegionID: "gamma", from: [row]) == [row])
    }

    @Test func filteredCloudOnlyActivitiesNormalizesRegionIDs() {
        let row = CloudOnlyActivityRow(
            activity: ActivityCloudSummary(
                activityID: "activity-1",
                name: "Cloud walk",
                version: 1,
                sizeBytes: 10,
                createdAt: "2026-01-01T00:00:00Z",
                updatedAt: "2026-01-01T00:00:00Z"
            ),
            inferredRegionID: " gamma ",
            regionDisplayLabel: "Gamma Basin"
        )

        #expect(filteredCloudOnlyActivities(forRegionID: "gamma", from: [row]) == [row])
    }

    @Test func formatLibraryPublishedDateOmitsTime() throws {
        let formatted = try #require(formatLibraryPublishedDate("2026-01-01T13:45:00Z"))
        #expect(!formatted.contains(":"))
    }

    @Test func formatLibraryCloudDateTimeRejectsInvalidTimestamp() {
        #expect(formatLibraryCloudDateTime("2026-01-01T00:00:00Z") != nil)
        #expect(formatLibraryCloudDateTime("invalid") == nil)
    }

    @Test func buildLibraryCanvasSyncUIStateMapsStatuses() {
        let localOnly = buildLibraryCanvasSyncUIState(canvas: savedCanvas(id: "a", regionID: "r", updatedAt: 1))
        let disabled = buildLibraryCanvasSyncUIState(
            canvas: savedCanvas(
                id: "b",
                regionID: "r",
                updatedAt: 1,
                cloud: SavedCanvasCloudState(syncEnabled: false, syncStatus: .localOnly, deleteState: .softDeletedPublished, restorableCloudDocumentID: "doc")
            )
        )
        let remoteMissing = buildLibraryCanvasSyncUIState(
            canvas: savedCanvas(id: "missing", regionID: "r", updatedAt: 1, cloud: SavedCanvasCloudState(syncEnabled: false, syncStatus: .localOnly, deleteState: .remoteMissing))
        )
        let dirty = buildLibraryCanvasSyncUIState(
            canvas: savedCanvas(id: "c", regionID: "r", updatedAt: 1, cloud: SavedCanvasCloudState(syncEnabled: true, syncStatus: .dirty))
        )
        let outOfDate = buildLibraryCanvasSyncUIState(
            canvas: savedCanvas(id: "update", regionID: "r", updatedAt: 1, cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-update", cloudVersion: 1, cloudSyncDirty: false, syncStatus: .outOfDate))
        )
        let conflict = buildLibraryCanvasSyncUIState(
            canvas: savedCanvas(id: "d", regionID: "r", updatedAt: 1, cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc", cloudVersion: 2, cloudSyncDirty: true, syncStatus: .conflict))
        )

        #expect(localOnly.badge == .localOnly)
        #expect(localOnly.label == "Local only")
        #expect(disabled.label == "Local only")
        #expect(remoteMissing.badge == .remoteMissing)
        #expect(remoteMissing.label == "Cloud copy removed")
        #expect(remoteMissing.chip.kind == .failed)
        #expect(dirty.retryAvailable)
        #expect(outOfDate.label == "Update available")
        #expect(outOfDate.conflictPrompt?.actions.map(\.label) == ["Sync"])
        #expect(conflict.badge == LibraryCanvasSyncBadge.conflict)
        #expect(conflict.conflictPrompt != nil)
    }

    @Test func buildLibraryCanvasSyncDetailMessageUsesStatusSpecificCopy() {
        let remoteMissing = savedCanvas(
            id: "a",
            regionID: "r",
            updatedAt: 1,
            cloud: SavedCanvasCloudState(syncEnabled: false, syncStatus: .localOnly, deleteState: .remoteMissing)
        )
        let tooLarge = savedCanvas(
            id: "b",
            regionID: "r",
            updatedAt: 1,
            cloud: SavedCanvasCloudState(syncEnabled: true, syncStatus: .error, syncErrorCode: .tooLarge)
        )

        #expect(buildLibraryCanvasSyncDetailMessage(canvas: remoteMissing) == "Cloud copy disappeared. This plan was kept locally only.")
        #expect(buildLibraryCanvasSyncDetailMessage(canvas: tooLarge) == "This plan is too large for cloud sync. Reduce it, then retry.")
    }

    @Test func buildLibraryCanvasSyncMetaLineFormatsAvailableMetadata() {
        let canvas = savedCanvas(
            id: "canvas-1",
            regionID: "region-1",
            updatedAt: 1,
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-1",
                cloudVersion: 4,
                cloudSizeBytes: 2_048,
                syncStatus: .clean,
                lastSyncSucceededAtEpochMilliseconds: 1_700_000_000_000
            )
        )

        let line = buildLibraryCanvasSyncMetaLine(canvas: canvas)
        #expect(line != nil)
        #expect(line?.contains("Cloud v4") == true)
        #expect(line?.contains("KB") == true)
        #expect(line?.contains("Last synced") == true)
    }

    @Test func buildSavedCanvasActionDialogAndToastCopyMatchesSyncPublishState() {
        let syncedPublished = savedCanvas(
            id: "canvas-1",
            regionID: "region-1",
            updatedAt: 1,
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1", syncStatus: .clean),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-1")
        )

        #expect(buildSavedCanvasDisableSyncDialogCopy(canvas: syncedPublished).message.contains("published cloud copies"))
        #expect(buildSavedCanvasDeleteDialogCopy(canvas: syncedPublished).title == "Delete synced plan?")

        let deleteConfirmation = SavedCanvasDeleteConfirmationState(canvas: syncedPublished)
        #expect(deleteConfirmation.canvas == syncedPublished)
        #expect(deleteConfirmation.copy == buildSavedCanvasDeleteDialogCopy(canvas: syncedPublished))
        #expect(deleteConfirmation.hasCloudCopy)
        #expect(buildLibraryEnableSyncSuccessMessage(canvas: syncedPublished) == "Sync enabled. Uploading latest plan.")
        #expect(buildLibraryDisableSyncSuccessMessage(canvas: syncedPublished) == "Private sync disabled. Published copy deleted.")
        #expect(buildLibraryDeleteCanvasSuccessMessage(deleteCloudCopy: true) == "Plan deleted from device and cloud.")
        #expect(buildLibraryDeleteCanvasSuccessMessage(deleteCloudCopy: false) == "Plan deleted from this device.")
        #expect(buildLibraryConflictResolutionSuccessMessage(action: .overwriteCloud) == "Cloud version overwritten with local plan.")
        #expect(buildLibraryRetrySyncSuccessMessage() == "Plan sync finished.")
    }

    @Test func deleteConfirmationFindsCloudCopyWhenSyncIsDisabled() {
        let canvas = savedCanvas(
            id: "canvas-1",
            regionID: "region-1",
            updatedAt: 1,
            cloud: SavedCanvasCloudState(syncEnabled: false, cloudDocumentID: "doc-1", syncStatus: .localOnly)
        )

        #expect(SavedCanvasDeleteConfirmationState(canvas: canvas).hasCloudCopy)
    }

    @Test func sharedManagementActionsReportUnavailableForSyncAndPublish() async {
        let canvas = savedCanvas(
            id: "canvas-1",
            regionID: "region-1",
            updatedAt: 1
        )
        let actions = makeSavedCanvasManagementActions(
            userID: "user-1",
            syncCoordinator: nil,
            publishController: nil
        )

        await #expect(throws: SavedCanvasManagementUnavailableError.self) {
            try await actions.disableSync(canvas)
        }
        await #expect(throws: SavedCanvasManagementUnavailableError.self) {
            try await actions.refreshPublishState(canvas)
        }
    }

    @Test func publishHelpersMatchExpectedStateRules() {
        let canvas = savedCanvas(
            id: "canvas-1",
            regionID: "region-1",
            updatedAt: 1,
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudVersion: 5, syncStatus: .clean),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-1", publishedSourceVersion: 4)
        )

        #expect(shouldAutoRefreshPublishState(canvas: canvas))
        #expect(canRebuildPublishedSnapshot(canvas: canvas))
        #expect(buildPublishedVersionSummary(sourceVersion: 4, localCloudVersion: 5) == "Published v4 • local v5")
        #expect(libraryPublishActionProgressMessage(.rebuild) == "Republishing new version...")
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
            targetRegionID: "region-2"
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
            targetRegionID: "region-1"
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

        let importedPayload = ImportedGeoJSONOpenPayload(
            regionID: "region-1",
            canvasID: "canvas-1",
            canvasName: "Canvas One"
        )

        #expect(resolveCanvasResolvedMapOpenAction(.openCanvas(canvasPayload)) == canvasPayload)
        #expect(resolveCanvasResolvedMapOpenAction(.openImportedGPX(RouteDisplayPayload(recordingID: "r", regionID: "region-1", name: "GPX", pointCount: 1))) == nil)
        #expect(resolveImportedGeoJSONResolvedMapOpenAction(.openImportedGeoJSON(importedPayload)) == importedPayload)
    }

    @Test func cloudOnlyPlansUseInferredRegionAndCloudPlansFallback() {
        let local = savedCanvas(id: "local", regionID: "alpha", updatedAt: 1)
        let entries = [
            GeoJSONRemoteCacheEntry(
                summary: GeoJSONPrivateDocumentListItem(documentID: "remote-alpha", name: "Remote alpha", version: 1, sizeBytes: 1, publishedSlug: nil),
                geometryKey: "a",
                inferredRegionID: "alpha",
                isRegionUnmatched: false
            ),
            GeoJSONRemoteCacheEntry(
                summary: GeoJSONPrivateDocumentListItem(documentID: "remote-cloud", name: "Remote cloud", version: 1, sizeBytes: 1, publishedSlug: nil),
                geometryKey: "b",
                inferredRegionID: nil,
                isRegionUnmatched: true
            )
        ]

        let cloudRows = buildCloudOnlyPlanRows(
            cacheEntries: entries,
            localCanvases: [local],
            regionLabelsByID: ["alpha": "Alpha"]
        )
        let groups = buildPlanLibraryGroups(
            localGroups: buildCanvasLibraryGroups(canvases: [local], regionLabelsByID: ["alpha": "Alpha"]),
            cloudOnlyRows: cloudRows
        )

        #expect(groups.first(where: { $0.regionID == "alpha" })?.items.count == 2)
        #expect(groups.first(where: { $0.regionID == "cloud-plans" })?.regionDisplayLabel == "Cloud plans")
        #expect(cloudOnlyPlans(forRegionID: "alpha", from: cloudRows).map(\.id) == ["remote-alpha"])
        #expect(cloudOnlyPlans(forRegionID: nil, from: cloudRows).map(\.id) == ["remote-cloud"])
    }
}

private func savedCanvas(
    id: String,
    regionID: String,
    updatedAt: Int64,
    cloud: SavedCanvasCloudState = SavedCanvasCloudState(),
    publish: SavedCanvasPublishState = SavedCanvasPublishState()
) -> SavedCanvas {
    SavedCanvas(
        id: id,
        userID: "user-1",
        regionID: regionID,
        info: CanvasInfo(title: id, notes: ""),
        createdAtEpochMilliseconds: updatedAt - 1,
        updatedAtEpochMilliseconds: updatedAt,
        drawings: [],
        cloud: cloud,
        publish: publish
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
