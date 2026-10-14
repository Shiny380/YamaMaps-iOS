import Foundation
import Testing
@testable import yama

@MainActor
struct MapScreenCanvasCoordinatorTests {
    @Test func applyCanvasViewPresentationShowsCanvasInDefaultMode() {
        var events: [String] = []

        applyCanvasViewPresentation(
            setDrawingCanvasVisible: { isVisible in events.append("visible:\(isVisible)") },
            setActivityState: { state in events.append("state:\(state.rawValue)") }
        )

        #expect(events == ["visible:true", "state:default"])
    }

    @Test func externalPlanInfoAutoOpenRequiresNotesAndDifferentOwner() {
        #expect(shouldAutoOpenExternalPlanInfo(
            notes: "Meet at the upper car park.",
            ownerUserID: "owner",
            currentUserID: "viewer"
        ))
        #expect(!shouldAutoOpenExternalPlanInfo(
            notes: "Meet at the upper car park.",
            ownerUserID: "owner",
            currentUserID: "owner"
        ))
        #expect(!shouldAutoOpenExternalPlanInfo(
            notes: "   ",
            ownerUserID: "owner",
            currentUserID: "viewer"
        ))
        #expect(!shouldAutoOpenExternalPlanInfo(
            notes: "Important",
            ownerUserID: nil,
            currentUserID: "viewer"
        ))
    }

    @Test func compactInfoPresentationResetsOnDismiss() {
        var state = MapScreenCanvasCoordinator.CanvasInfoEditorState()
        state.openDraft(
            currentCanvasName: "Shared plan",
            currentCanvasNotes: "Important",
            isEditable: false,
            prefersCompactPresentation: true
        )

        #expect(state.isPresenting)
        #expect(state.prefersCompactPresentation)

        state.dismiss()

        #expect(!state.isPresenting)
        #expect(!state.prefersCompactPresentation)
    }

    @Test func canvasInfoAvailabilityGroupsCloudNoticeAndPublishMessage() async {
        var restoreRequested = false
        let availability = CanvasInfoSheetAvailability(
            cloudNotice: CanvasInfoSheetCloudNotice(
                message: "Restore this plan locally to manage cloud sync.",
                actionTitle: "Restore plan",
                action: { restoreRequested = true }
            ),
            publishUnavailableMessage: "Enable sync before publishing."
        )

        #expect(availability.cloudNotice?.message == "Restore this plan locally to manage cloud sync.")
        #expect(availability.cloudNotice?.actionTitle == "Restore plan")
        #expect(availability.publishUnavailableMessage == "Enable sync before publishing.")
        await availability.cloudNotice?.action?()
        #expect(restoreRequested)
    }

    @Test func resolveCloudOnlyPlanSaveIntentMapsUpdateAndCopyChoices() {
        let source = CloudOnlyPlanSource(summary: GeoJSONPrivateDocumentListItem(
            documentID: "cloud-plan",
            name: "Cloud plan",
            version: 1,
            sizeBytes: 1,
            publishedSlug: nil
        ))

        #expect(resolveCanvasSaveIntent(
            cloudOnlyPlanSource: source,
            choice: .updateCloud,
            syncCopyToCloud: false
        ) == .updateCloudOnly(source))
        #expect(resolveCanvasSaveIntent(
            cloudOnlyPlanSource: source,
            choice: .createCopy,
            syncCopyToCloud: false
        ) == .createCopy(syncToCloud: false))
        #expect(resolveCanvasSaveIntent(
            cloudOnlyPlanSource: source,
            choice: .createCopy,
            syncCopyToCloud: true
        ) == .createCopy(syncToCloud: true))
    }

    @Test func saveModeDistinguishesStandardAndEditableCloudPlans() {
        let editableSource = CloudOnlyPlanSource(summary: GeoJSONPrivateDocumentListItem(
            documentID: "editable-cloud",
            ownerUserID: "owner-1",
            name: "Editable cloud",
            version: 1,
            permission: .editor,
            sizeBytes: 1
        ))

        #expect(resolveCanvasSaveMode(
            savedCanvas: nil,
            cloudOnlyPlanSource: nil
        ) == .standard)
        #expect(resolveCanvasSaveMode(
            savedCanvas: nil,
            cloudOnlyPlanSource: editableSource
        ) == .cloudPlan)
        #expect(resolveCanvasSaveIntent(
            cloudOnlyPlanSource: editableSource,
            choice: .updateCloud,
            syncCopyToCloud: false
        ) == .updateCloudOnly(editableSource))
    }

    @Test func viewerPlansResolveToCopyOnlySaveIntent() {
        let viewerSource = CloudOnlyPlanSource(summary: GeoJSONPrivateDocumentListItem(
            documentID: "shared-cloud",
            ownerUserID: "owner-1",
            name: "Shared cloud",
            version: 1,
            permission: .viewer,
            sizeBytes: 1
        ))
        let viewerCanvas = SavedCanvas(
            id: "shared-local",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Shared local", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-doc",
                cloudVersion: 1,
                ownerUserID: "owner-1",
                permission: .viewer,
                syncStatus: .clean
            )
        )

        #expect(resolveCanvasSaveMode(
            savedCanvas: nil,
            cloudOnlyPlanSource: viewerSource
        ) == .copyOnly)
        #expect(resolveCanvasSaveMode(
            savedCanvas: viewerCanvas,
            cloudOnlyPlanSource: nil
        ) == .copyOnly)
        #expect(resolveCanvasSaveIntent(
            savedCanvas: viewerCanvas,
            cloudOnlyPlanSource: nil,
            choice: .updateCloud,
            syncCopyToCloud: true
        ) == .createCopy(syncToCloud: true))
    }

    @Test func startSavedRouteLineTrackingStartsTargetWithoutContextRefresh() {
        let coordinator = makeCoordinator()
        let recording = SavedRouteRecording(
            id: "route-1",
            name: "Route",
            savedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            backingFileURL: URL(fileURLWithPath: "/tmp/route.gpx"),
            regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region", regionSlug: "region", source: "online")
        )
        let displayed = DisplayedSavedRecording(
            recording: recording,
            payload: RouteDisplayPayload(recordingID: recording.id, regionID: "region-1", name: "Route", pointCount: 2),
            recordedDurationMilliseconds: nil,
            stats: calculateRecordedRouteStats(
                points: [
                    RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1),
                    RecordedTrackPoint(latitude: 0, longitude: 0.001, timeEpochMilliseconds: 2)
                ],
                recordedDurationMilliseconds: nil
            ),
            points: [
                RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1),
                RecordedTrackPoint(latitude: 0, longitude: 0.001, timeEpochMilliseconds: 2)
            ]
        )

        coordinator.startSavedRouteLineTracking(displayed)

        #expect(isTrackingSavedRoute(recordingID: recording.id, trackedLineTarget: coordinator.trackingState.trackedLineTarget))
    }

    @Test func transientCloudActivityTrackingResolvesDisplayedRoute() {
        let coordinator = makeCoordinator()
        let recording = SavedRouteRecording(
            id: "cloud-activity-1",
            name: "Cloud route",
            savedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            backingFileURL: URL(fileURLWithPath: "/tmp/cloud-activity.gpx"),
            regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region", regionSlug: "region", source: "cloud")
        )
        let points = [
            RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1),
            RecordedTrackPoint(latitude: 0, longitude: 0.001, timeEpochMilliseconds: 2)
        ]
        let displayed = DisplayedSavedRecording(
            recording: recording,
            payload: RouteDisplayPayload(recordingID: recording.id, regionID: "region-1", name: recording.name, pointCount: points.count),
            recordedDurationMilliseconds: nil,
            stats: calculateRecordedRouteStats(points: points, recordedDurationMilliseconds: nil),
            points: points,
            isTransient: true
        )
        coordinator.updateContext(.init(
            displayedSavedRecording: displayed,
            recordingRegionID: "region-1"
        ))

        coordinator.startDisplayedSavedRouteTracking()

        #expect(isTrackingSavedRoute(recordingID: recording.id, trackedLineTarget: coordinator.trackingState.trackedLineTarget))
        #expect(coordinator.isTrackingDisplayedSavedRoute())
        #expect(coordinator.resolvedTrackedLineDrawing() != nil)
    }

    @Test func requestDrawingStatsDismissAppliesEditableDrawingInfoAndClosesSheet() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "line-1",
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ]
        )
        coordinator.drawingCanvasState.loadCanvas(savedDrawings: [drawing])
        coordinator.trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: "Lookout",
            notes: "Great view",
            isEditable: true
        )

        coordinator.requestDrawingStatsDismiss()

        #expect(coordinator.trackingState.drawingStatsSheetState == nil)
        #expect(coordinator.drawingCanvasState.drawings.first?.name == "Lookout")
        #expect(coordinator.drawingCanvasState.drawings.first?.notes == "Great view")
    }

    @Test func openSelectedDrawingStatsPreservesTitleFocusIntent() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: 0, longitude: 0)]
        )

        coordinator.openSelectedDrawingStats(
            selectedDrawing: drawing,
            isEditable: true,
            focusTitleOnOpen: true
        )

        #expect(coordinator.trackingState.drawingStatsSheetState?.focusTitleOnOpen == true)
    }

    @Test func requestDrawingStatsDismissLeavesReadOnlyDrawingUnchanged() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: 0, longitude: 0)]
        )
        coordinator.drawingCanvasState.loadCanvas(savedDrawings: [drawing])
        coordinator.trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: "Read only",
            notes: "Ignored",
            isEditable: false
        )

        coordinator.requestDrawingStatsDismiss()

        #expect(coordinator.trackingState.drawingStatsSheetState == nil)
        #expect(coordinator.drawingCanvasState.drawings.first?.name == "")
        #expect(coordinator.drawingCanvasState.drawings.first?.notes == "")
    }

    @Test func cancelDrawingStatsDismissDiscardsEditableChangesAndClosesSheet() {
        let coordinator = makeCoordinator()
        let drawing = MapDrawing(
            id: "line-2",
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ],
            info: CanvasInfo(title: "Original", notes: "Keep")
        )
        coordinator.drawingCanvasState.loadCanvas(savedDrawings: [drawing])
        coordinator.trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: "Changed",
            notes: "Discard me",
            isEditable: true
        )

        coordinator.cancelDrawingStatsDismiss()

        #expect(coordinator.trackingState.drawingStatsSheetState == nil)
        #expect(coordinator.drawingCanvasState.drawings.first?.name == "Original")
        #expect(coordinator.drawingCanvasState.drawings.first?.notes == "Keep")
    }

    @Test func cloudOnlyCanvasInfoUsesUnavailableCloudAndPublishSections() {
        var session = DrawingCanvasSessionState()
        session.currentCloudOnlyPlanSource = CloudOnlyPlanSource(summary: GeoJSONPrivateDocumentListItem(
            documentID: "cloud-plan",
            name: "Cloud plan",
            version: 1,
            sizeBytes: 1,
            publishedSlug: nil
        ))
        let coordinator = makeCoordinator(drawingCanvasSession: session)

        coordinator.openCanvasInfoFromMap()

        #expect(coordinator.presentationState.infoEditor.isEditable)
        #expect(coordinator.canvasInfoCloudUnavailableMessage() == "Restore this plan locally to manage cloud sync.")
        #expect(coordinator.canvasInfoPublishUnavailableMessage() == "Save and sync this plan privately before publishing.")
        #expect(coordinator.currentCanvasInfoSheetCanvas().id == "cloud-cloud-plan")
    }

    @Test func restoringCurrentCloudOnlyPlanKeepsInfoSheetOpenWithLocalState() {
        let savedCanvas = SavedCanvas(
            id: "cloud-plan",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Restored", notes: "Notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let session = DrawingCanvasSessionState()
        session.loadedCanvasRegionID = savedCanvas.regionID
        session.currentCloudOnlyPlanSource = CloudOnlyPlanSource(summary: GeoJSONPrivateDocumentListItem(
            documentID: savedCanvas.id,
            name: savedCanvas.name,
            version: 1,
            sizeBytes: 1,
            publishedSlug: nil
        ))
        let coordinator = makeCoordinator(
            drawingCanvasSession: session,
            onLoadSavedCanvas: { canvas in
                loadSavedCanvasIntoSession(
                    regionID: canvas.regionID,
                    savedCanvas: canvas,
                    drawingCanvasSession: session
                )
            }
        )
        coordinator.openCanvasInfoFromMap()

        coordinator.replaceCurrentCloudOnlyPlan(with: savedCanvas)

        #expect(session.currentCanvasSourceID == savedCanvas.id)
        #expect(session.currentCloudOnlyPlanSource == nil)
        #expect(coordinator.presentationState.infoEditor.isPresenting)
        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(savedCanvas))
        #expect(coordinator.canvasInfoCloudUnavailableMessage() == nil)
    }

    @Test func savePlanFromDraftInfoAppliesChangesBeforeOpeningSaveDialog() async {
        var session = DrawingCanvasSessionState()
        session.currentCanvasInfo = CanvasInfo(title: "Original", notes: "Keep")
        let coordinator = makeCoordinator(drawingCanvasSession: session) { title, notes in
            session.currentCanvasInfo = CanvasInfo(title: title, notes: notes)
        }
        coordinator.openCanvasInfoEditor()
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Updated"

        await coordinator.openCanvasSaveFromInfo()

        #expect(session.currentCanvasInfo == CanvasInfo(title: "Changed", notes: "Updated"))
        #expect(!coordinator.presentationState.infoEditor.isPresenting)
        #expect(coordinator.presentationState.isPresentingCanvasSaveDialog)
    }

    @Test func requestCanvasInfoDismissAppliesDraftChangesAndClosesSheet() {
        var session = DrawingCanvasSessionState()
        session.currentCanvasInfo = CanvasInfo(title: "Original", notes: "Keep")
        let coordinator = makeCoordinator(drawingCanvasSession: session) { title, notes in
            session.currentCanvasInfo = CanvasInfo(title: title, notes: notes)
        }

        coordinator.openCanvasInfoEditor()
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Updated"

        coordinator.requestCanvasInfoDismiss()

        #expect(coordinator.presentationState.infoEditor.isPresenting == false)
        #expect(session.currentCanvasInfo?.title == "Changed")
        #expect(session.currentCanvasInfo?.notes == "Updated")
    }

    @Test func openCanvasInfoEditorUsesSavedPlanWhenCurrentCanvasHasSource() {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Saved", notes: "Notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = savedCanvas.id
        let coordinator = makeCoordinator(drawingCanvasSession: session)
        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))

        coordinator.openCanvasInfoEditor()

        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(savedCanvas))
    }

    @Test func openCanvasInfoFromMapTreatsSavedSourceAsActiveDraft() {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Saved", notes: "Notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        var session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = savedCanvas.id
        session.currentCanvasInfo = savedCanvas.info
        let coordinator = makeCoordinator(drawingCanvasSession: session) { title, notes in
            session.currentCanvasInfo = CanvasInfo(title: title, notes: notes)
        }
        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))

        coordinator.openCanvasInfoFromMap()
        coordinator.presentationState.infoEditor.title = "Draft title"
        coordinator.presentationState.infoEditor.notes = "Draft notes"

        #expect(coordinator.presentationState.infoEditor.target == .draft)
        #expect(coordinator.currentCanvasInfoHasChanges())
        #expect(coordinator.currentCanvasInfoConfirmLabel() == "Close")

        coordinator.requestCanvasInfoDismiss()

        #expect(!coordinator.presentationState.infoEditor.isPresenting)
        #expect(session.currentCanvasInfo == CanvasInfo(title: "Draft title", notes: "Draft notes"))
    }

    @Test func openSavedPlanSheetRefreshesWhenCloudStateChanges() {
        let pendingCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Saved", notes: "Notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: [],
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudSyncDirty: true, syncStatus: .dirty)
        )
        let syncedCanvas = SavedCanvas(
            id: pendingCanvas.id,
            userID: pendingCanvas.userID,
            regionID: pendingCanvas.regionID,
            info: pendingCanvas.info,
            createdAtEpochMilliseconds: pendingCanvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: pendingCanvas.updatedAtEpochMilliseconds,
            drawings: pendingCanvas.drawings,
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudSyncDirty: false, syncStatus: .clean)
        )
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = pendingCanvas.id
        let coordinator = makeCoordinator(drawingCanvasSession: session)
        coordinator.updateContext(.init(savedCanvases: [pendingCanvas]))
        coordinator.openCanvasInfoEditor()

        coordinator.updateContext(.init(savedCanvases: [syncedCanvas]))

        #expect(coordinator.presentationState.infoEditor.isPresenting)
        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(syncedCanvas))
    }

    @Test func savedCanvasContextKeyChangesWhenPlanStateRefreshes() {
        let pendingCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Saved", notes: "Notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let syncedCanvas = SavedCanvas(
            id: pendingCanvas.id,
            userID: pendingCanvas.userID,
            regionID: pendingCanvas.regionID,
            info: pendingCanvas.info,
            createdAtEpochMilliseconds: pendingCanvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: pendingCanvas.updatedAtEpochMilliseconds,
            drawings: pendingCanvas.drawings,
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudSyncDirty: false, syncStatus: .clean)
        )

        #expect(makeSavedCanvasContextKey([pendingCanvas]) != makeSavedCanvasContextKey([syncedCanvas]))
    }

    @Test func cancelCanvasInfoDismissDiscardsDraftChangesAndClosesSheet() {
        var session = DrawingCanvasSessionState()
        session.currentCanvasInfo = CanvasInfo(title: "Original", notes: "Keep")
        let coordinator = makeCoordinator(drawingCanvasSession: session) { title, notes in
            session.currentCanvasInfo = CanvasInfo(title: title, notes: notes)
        }

        coordinator.openCanvasInfoEditor()
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Discard me"

        coordinator.cancelCanvasInfoDismiss()

        #expect(coordinator.presentationState.infoEditor.isPresenting == false)
        #expect(session.currentCanvasInfo?.title == "Original")
        #expect(session.currentCanvasInfo?.notes == "Keep")
    }

    @Test func contextRefreshRebasesPristineInfoDraftToUpdatedCanvas() {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Old title", notes: "Old notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let updatedCanvas = SavedCanvas(
            id: savedCanvas.id,
            userID: savedCanvas.userID,
            regionID: savedCanvas.regionID,
            info: CanvasInfo(title: "Cloud title", notes: "Cloud notes"),
            createdAtEpochMilliseconds: savedCanvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: 3,
            drawings: []
        )
        let coordinator = makeCoordinator()
        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))
        coordinator.openSavedCanvasInfo(savedCanvas)

        coordinator.updateContext(.init(savedCanvases: [updatedCanvas]))

        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(updatedCanvas))
        #expect(coordinator.presentationState.infoEditor.title == "Cloud title")
        #expect(coordinator.presentationState.infoEditor.notes == "Cloud notes")
    }

    @Test func contextRefreshPreservesDirtyInfoDraft() {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Old title", notes: "Old notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let updatedCanvas = SavedCanvas(
            id: savedCanvas.id,
            userID: savedCanvas.userID,
            regionID: savedCanvas.regionID,
            info: CanvasInfo(title: "Cloud title", notes: "Cloud notes"),
            createdAtEpochMilliseconds: savedCanvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: 3,
            drawings: []
        )
        let coordinator = makeCoordinator()
        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))
        coordinator.openSavedCanvasInfo(savedCanvas)
        coordinator.presentationState.infoEditor.title = "My edit"
        coordinator.presentationState.infoEditor.notes = "My unsaved notes"

        coordinator.updateContext(.init(savedCanvases: [updatedCanvas]))

        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(updatedCanvas))
        #expect(coordinator.presentationState.infoEditor.title == "My edit")
        #expect(coordinator.presentationState.infoEditor.notes == "My unsaved notes")
    }

    @Test func applyManagedCanvasNotifiesOwnerAndRebasesPristineInfoDraft() {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Saved", notes: "Old notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let updatedCanvas = SavedCanvas(
            id: savedCanvas.id,
            userID: savedCanvas.userID,
            regionID: savedCanvas.regionID,
            info: CanvasInfo(title: "Cloud title", notes: "Cloud notes"),
            createdAtEpochMilliseconds: savedCanvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: 3,
            drawings: []
        )
        var managedCanvas: SavedCanvas?
        let coordinator = makeCoordinator(onManagedSavedCanvas: { managedCanvas = $0 })
        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))
        coordinator.openSavedCanvasInfo(savedCanvas)

        coordinator.applyManagedCanvas(updatedCanvas)

        #expect(managedCanvas == updatedCanvas)
        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(updatedCanvas))
        #expect(coordinator.presentationState.infoEditor.title == "Cloud title")
        #expect(coordinator.presentationState.infoEditor.notes == "Cloud notes")
    }

    @Test func applyManagedCanvasPreservesDirtyInfoDraft() {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Saved", notes: "Old notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let updatedCanvas = SavedCanvas(
            id: savedCanvas.id,
            userID: savedCanvas.userID,
            regionID: savedCanvas.regionID,
            info: CanvasInfo(title: "Cloud title", notes: "Cloud notes"),
            createdAtEpochMilliseconds: savedCanvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: 3,
            drawings: []
        )
        let coordinator = makeCoordinator()
        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))
        coordinator.openSavedCanvasInfo(savedCanvas)
        coordinator.presentationState.infoEditor.title = "My edit"
        coordinator.presentationState.infoEditor.notes = "My unsaved notes"

        coordinator.applyManagedCanvas(updatedCanvas)

        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(updatedCanvas))
        #expect(coordinator.presentationState.infoEditor.title == "My edit")
        #expect(coordinator.presentationState.infoEditor.notes == "My unsaved notes")
    }

    @Test func requestCanvasInfoDismissAppliesSavedCanvasChangesAndClosesSheet() async {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Original", notes: "Keep"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        var updatedCanvas: SavedCanvas?
        var updatedTitle: String?
        var updatedNotes: String?
        let coordinator = makeCoordinator(onUpdateSavedCanvasInfo: { canvas, title, notes in
            updatedCanvas = canvas
            updatedTitle = title
            updatedNotes = notes
            return canvas
        })

        coordinator.openSavedCanvasInfo(savedCanvas)
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Updated"

        coordinator.requestCanvasInfoDismiss()
        await waitUntil { updatedCanvas != nil }

        #expect(updatedCanvas?.id == savedCanvas.id)
        #expect(updatedTitle == "Changed")
        #expect(updatedNotes == "Updated")
        #expect(coordinator.presentationState.infoEditor.isPresenting == false)
    }

    @Test func reopeningCopyRestrictedViewerDraftReusesBlankCanvasFlow() async {
        let restrictedDrawing = MapDrawing(
            id: "restricted-line",
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ]
        )
        let restrictedCanvas = SavedCanvas(
            id: "shared-viewer",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Restricted", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            drawings: [restrictedDrawing],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-doc",
                cloudVersion: 1,
                ownerUserID: "owner-1",
                permission: .viewer,
                restrictions: [geoJSONDocumentRestrictionCopy],
                syncStatus: .clean
            )
        )
        let session = DrawingCanvasSessionState()
        loadSavedCanvasIntoSession(
            regionID: restrictedCanvas.regionID,
            savedCanvas: restrictedCanvas,
            drawingCanvasSession: session
        )
        var beganDrawing = false
        let coordinator = makeCoordinator(
            drawingCanvasSession: session,
            onBeginDrawing: { beganDrawing = true },
            onRequestCloseDrawing: { $0() }
        )
        coordinator.updateContext(.init(
            selectedTargetRegionID: "region-1",
            savedCanvases: [restrictedCanvas]
        ))

        coordinator.reopenCurrentDraftCanvas()
        await waitUntil { beganDrawing }

        #expect(session.currentCanvasSourceID == nil)
        #expect(session.currentCloudOnlyPlanSource == nil)
        #expect(session.canvasState.drawings.isEmpty)
        #expect(session.draft(forRegionID: "region-1") == CanvasDraft())
    }

    @Test func copyRestrictedEditorPickerOpenUsesBrowseThenResumesOriginal() async {
        let restrictedEditor = SavedCanvas(
            id: "shared-editor",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Restricted editor", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-doc",
                cloudVersion: 1,
                ownerUserID: "owner-1",
                permission: .editor,
                restrictions: [geoJSONDocumentRestrictionCopy],
                syncStatus: .clean
            )
        )
        let session = DrawingCanvasSessionState()
        var beganDrawing = false
        var presentedBrowse = false
        let coordinator = makeCoordinator(
            drawingCanvasSession: session,
            onBeginDrawing: { beganDrawing = true },
            onRequestCloseDrawing: { $0() },
            onLoadSavedCanvas: { canvas in
                loadSavedCanvasIntoSession(
                    regionID: canvas.regionID,
                    savedCanvas: canvas,
                    drawingCanvasSession: session
                )
            },
            onPresentCanvasView: { presentedBrowse = true }
        )
        coordinator.updateContext(.init(
            selectedTargetRegionID: "region-1",
            savedCanvases: [restrictedEditor]
        ))

        coordinator.openSavedCanvas(restrictedEditor)
        await waitUntil { presentedBrowse }

        #expect(!beganDrawing)
        #expect(presentedBrowse)
        #expect(session.currentCanvasSourceID == restrictedEditor.id)
        #expect(!coordinator.canvasSaveMode.requiresCopy)
        #expect(!coordinator.canCopyOrExportCurrentCanvas)

        coordinator.beginPlanning()
        #expect(beganDrawing)
        #expect(session.currentCanvasSourceID == restrictedEditor.id)
    }

    @Test func openingSavedCanvasExportClosesCanvasPicker() {
        let coordinator = makeCoordinator()
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Plan", notes: ""),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            drawings: []
        )
        coordinator.openCanvasPicker()

        coordinator.openSavedCanvasExport(savedCanvas)

        #expect(!coordinator.presentationState.isPresentingCanvasPicker)
        #expect(coordinator.presentationState.export.context != nil)
    }

    @Test func applyingSavedCanvasChangesKeepsInfoSheetOpen() async throws {
        let savedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Original", notes: "Keep"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
        let updatedCanvas = SavedCanvas(
            id: "canvas-1",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Changed", notes: "Updated"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 3,
            drawings: []
        )
        let coordinator = makeCoordinator(onUpdateSavedCanvasInfo: { _, _, _ in updatedCanvas })

        coordinator.updateContext(.init(savedCanvases: [savedCanvas]))
        coordinator.openSavedCanvasInfo(savedCanvas)
        coordinator.presentationState.infoEditor.title = "Changed"
        coordinator.presentationState.infoEditor.notes = "Updated"

        try await coordinator.applyCurrentSavedCanvasInfo()

        #expect(coordinator.presentationState.infoEditor.isPresenting)
        #expect(coordinator.presentationState.infoEditor.target == .savedCanvas(updatedCanvas))
    }

    private func makeCoordinator(
        drawingCanvasSession: DrawingCanvasSessionState? = nil,
        onApplyDraftCanvasInfo: @escaping (_ title: String, _ notes: String) -> Void = { _, _ in },
        onUpdateSavedCanvasInfo: @escaping (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas = { savedCanvas, _, _ in savedCanvas },
        onManagedSavedCanvas: @escaping (SavedCanvas) -> Void = { _ in },
        onBeginDrawing: @escaping () -> Void = {},
        onRequestCloseDrawing: @escaping (@escaping @MainActor @Sendable () -> Void) -> Void = { _ in },
        onLoadSavedCanvas: @escaping (SavedCanvas) -> Void = { _ in },
        onPresentCanvasView: @escaping () -> Void = {}
    ) -> MapScreenCanvasCoordinator {
        MapScreenCanvasCoordinator(
            dependencies: .init(
                drawingCanvasSession: drawingCanvasSession ?? DrawingCanvasSessionState(),
                recordingRepository: RecordingGPXRepository(),
                onBeginDrawing: onBeginDrawing,
                onRequestCloseDrawing: onRequestCloseDrawing,
                onLoadSavedCanvas: onLoadSavedCanvas,
                onDeleteSavedCanvas: { _, _ in },
                onSaveActiveCanvas: { _, _, _, _ in nil },
                onApplyDraftCanvasInfo: onApplyDraftCanvasInfo,
                onUpdateSavedCanvasInfo: onUpdateSavedCanvasInfo,
                onManagedSavedCanvas: onManagedSavedCanvas,
                managementActions: .unavailable,
                planRegionResolver: PlanRegionResolver(exactRegionIDs: [:], candidates: []),
                onImportGeoJSONCanvas: { _ in fatalError("unused") },
                onOpenRegionByID: { _ in .unresolved },
                onClearDisplayedRoute: {},
                onActivityStateChange: { _ in },
                onPresentCanvasView: onPresentCanvasView
            )
        )
    }

    private func waitUntil(
        _ predicate: @escaping @MainActor () -> Bool,
        attempts: Int = 20
    ) async {
        for _ in 0..<attempts {
            if predicate() {
                return
            }
            await Task.yield()
        }
    }
}
