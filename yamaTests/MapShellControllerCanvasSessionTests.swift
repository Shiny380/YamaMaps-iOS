import Foundation
import Testing
@testable import yama

@MainActor
struct MapShellControllerCanvasSessionTests {
    @Test func sceneInputUsesCanvasSessionNameWhenDrawModeIsActive() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )

        controller.drawingCanvasSession.currentCanvasName = "Ridge survey"
        controller.changeActivityState(to: .draw)

        #expect(controller.sceneInput.currentCanvasName == "Ridge survey")
    }

    @Test func beginDrawingAndSaveActiveCanvasRefreshesSavedList() async throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            canvasRepository: CanvasRepository(rootDirectoryURL: tempDirectory),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        controller.selectTarget(SelectedMapTarget.online(SelectedOnlineMapTarget(regionID: "region-1")!))

        controller.drawingCanvasSession.currentCanvasName = "Ridge survey"
        controller.drawingCanvasSession.currentCanvasNotes = "tree line"
        controller.drawingCanvasSession.canvasState.setTool(.line)
        controller.drawingCanvasSession.canvasState.startStroke(point: GeoPoint(latitude: -35.0, longitude: 149.0))
        controller.drawingCanvasSession.canvasState.appendPoint(GeoPoint(latitude: -35.001, longitude: 149.001))
        controller.drawingCanvasSession.canvasState.finishStroke()

        controller.beginDrawingForSelectedRegion()
        let savedCanvas = try #require(try await controller.saveActiveCanvas(name: "Ridge survey"))

        #expect(controller.activeCanvasRegionID == "region-1")
        #expect(controller.drawingCanvasSession.loadedCanvasRegionID == "region-1")
        #expect(controller.savedCanvases == [savedCanvas])
        #expect(controller.drawingCanvasSession.currentCanvasSourceID == savedCanvas.id)
        #expect(controller.drawingCanvasSession.currentCanvasBaseline == CanvasDraftBaseline.fromSavedCanvas(savedCanvas))
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.sourceCanvasID == savedCanvas.id)
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.baseline == CanvasDraftBaseline.fromSavedCanvas(savedCanvas))
    }

    @Test func requestCloseDrawingIfDirtyUsesPendingDialogFlow() {
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        controller.drawingCanvasSession.currentCanvasName = "Unsaved"
        let continued = SendableFlag()

        controller.requestCloseDrawingIfDirty {
            continued.value = true
        }

        #expect(!continued.value)
        #expect(controller.pendingCanvasCloseAction != nil)
        #expect(controller.sceneUIState.activeDialog == .unsavedCanvasChanges)

        controller.hidePendingCanvasCloseDialog()

        #expect(!continued.value)
        #expect(controller.pendingCanvasCloseAction != nil)
        #expect(controller.sceneUIState.activeDialog == nil)

        controller.confirmPendingCanvasClose()

        #expect(continued.value)
        #expect(controller.pendingCanvasCloseAction == nil)
        #expect(controller.sceneUIState.activeDialog == nil)
    }

    @Test func deletingSavedCanvasUnlinksActiveDraftAndRefreshesSavedList() async throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            canvasRepository: CanvasRepository(rootDirectoryURL: tempDirectory),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        controller.selectTarget(SelectedMapTarget.online(SelectedOnlineMapTarget(regionID: "region-1")!))
        controller.drawingCanvasSession.currentCanvasName = "Ridge"
        let savedCanvas = try #require(try await controller.saveActiveCanvas(name: "Ridge"))
        controller.loadSavedCanvasIntoActiveSession(savedCanvas)

        try await controller.deleteSavedCanvas(savedCanvas)

        #expect(controller.savedCanvases.isEmpty)
        #expect(controller.drawingCanvasSession.currentCanvasSourceID == nil)
        #expect(controller.drawingCanvasSession.currentCanvasBaseline == .empty)
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.sourceCanvasID == nil)
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.baseline == .empty)
    }

    @Test func updatingSavedCanvasInfoPersistsAndSyncsLinkedDraft() async throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            canvasRepository: CanvasRepository(rootDirectoryURL: tempDirectory),
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        controller.selectTarget(SelectedMapTarget.online(SelectedOnlineMapTarget(regionID: "region-1")!))
        controller.drawingCanvasSession.currentCanvasName = "Ridge"
        let savedCanvas = try #require(try await controller.saveActiveCanvas(name: "Ridge"))
        controller.loadSavedCanvasIntoActiveSession(savedCanvas)

        let updatedCanvas = try await controller.updateSavedCanvasInfo(savedCanvas, title: "Ridge revised", notes: "updated notes")

        #expect(updatedCanvas.id == savedCanvas.id)
        #expect(controller.savedCanvases == [updatedCanvas])
        #expect(controller.drawingCanvasSession.currentCanvasInfo == updatedCanvas.info)
        #expect(controller.drawingCanvasSession.currentCanvasBaseline == CanvasDraftBaseline.fromSavedCanvas(updatedCanvas))
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.info == updatedCanvas.info)
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.baseline == CanvasDraftBaseline.fromSavedCanvas(updatedCanvas))
    }

    @Test func importingGeoJSONCanvasInCurrentRegionCreatesNewSavedCanvasAndRefreshesList() throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            canvasRepository: repository,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        controller.selectTarget(SelectedMapTarget.online(SelectedOnlineMapTarget(regionID: "region-1")!))
        controller.drawingCanvasSession.currentCanvasName = "Existing draft"
        let existingCanvas = try repository.saveCanvas(
            userID: "user-1",
            regionID: "region-1",
            canvasID: nil,
            name: "Imported ridge",
            notes: "existing",
            drawings: [sampleDrawing(id: "existing-1")]
        )
        controller.refreshSavedCanvasesForSelectedRegion()

        let savedCanvas = try controller.importGeoJSONCanvas(
            ImportedCanvasPayload(
                drawings: [sampleDrawing(id: "imported-1")],
                canvasName: "Imported ridge",
                canvasNotes: "from geojson",
                regionID: "region-1",
                skippedFeatureCount: 2
            )
        )

        #expect(savedCanvas.id.isEmpty == false)
        #expect(savedCanvas.id != existingCanvas.id)
        #expect(savedCanvas.info == CanvasInfo(title: "Imported ridge", notes: "from geojson"))
        #expect(controller.savedCanvases.count == 2)
        #expect(controller.savedCanvases.contains(where: { $0.id == existingCanvas.id }))
        #expect(controller.savedCanvases.contains(where: { $0.id == savedCanvas.id }))
        #expect(controller.drawingCanvasSession.currentCanvasName == "Existing draft")
        #expect(controller.drawingCanvasSession.currentCanvasSourceID == nil)
    }

    @Test func importingGeoJSONCanvasIntoDifferentRegionDoesNotReplaceCurrentDraft() throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let controller = MapShellController(
            user: User(id: "user-1", displayName: nil, email: nil),
            mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
            canvasRepository: repository,
            loadCachedRegions: { nil },
            refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
            loadCachedStyles: { [] },
            refreshStyles: { [] }
        )
        controller.selectTarget(SelectedMapTarget.online(SelectedOnlineMapTarget(regionID: "region-1")!))
        controller.drawingCanvasSession.currentCanvasName = "Current draft"

        let savedCanvas = try controller.importGeoJSONCanvas(
            ImportedCanvasPayload(
                drawings: [sampleDrawing(id: "imported-2")],
                canvasName: "Imported valley",
                canvasNotes: "other region",
                regionID: "region-2",
                skippedFeatureCount: 0
            )
        )

        #expect(controller.savedCanvases.isEmpty)
        #expect(controller.drawingCanvasSession.currentCanvasName == "Current draft")
        #expect(try repository.loadCanvases(userID: "user-1", regionID: "region-2") == [savedCanvas])
    }

    @Test func presentDialogShowsAndClearsCollaborationPlanState() {
        let controller = makeController()

        controller.presentDialog(.collaborationPlan)
        #expect(controller.sceneUIState.activeDialog == .collaborationPlan)

        controller.presentDialog(nil)
        #expect(controller.sceneUIState.activeDialog == nil)
    }

    @Test func selectingInitialRegionLoadsCachedDraftIntoSession() throws {
        let controller = makeController()
        let expectedDraft = CanvasDraft(
            sourceCanvasID: "canvas-1",
            info: CanvasInfo(title: "Ridge survey", notes: "tree line"),
            drawings: [sampleDrawing(id: "draw-1")]
        )
        controller.drawingCanvasSession.setDraft(expectedDraft, forRegionID: "region-1")

        controller.selectTarget(SelectedMapTarget.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))

        #expect(controller.drawingCanvasSession.loadedCanvasRegionID == "region-1")
        #expect(controller.drawingCanvasSession.currentCanvasSourceID == "canvas-1")
        #expect(controller.drawingCanvasSession.currentCanvasInfo == expectedDraft.info)
        #expect(controller.drawingCanvasSession.canvasState.drawings == expectedDraft.drawings)
    }

    @Test func switchingConcreteMapTargetDiscardsExistingDraftAndSkipsAutoRestore() throws {
        let controller = makeController()
        let regionDraft = CanvasDraft(
            sourceCanvasID: "canvas-1",
            info: CanvasInfo(title: "Ridge survey", notes: "tree line"),
            drawings: [sampleDrawing(id: "draw-1")]
        )
        controller.drawingCanvasSession.setDraft(regionDraft, forRegionID: "region-1")
        controller.selectTarget(SelectedMapTarget.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))

        controller.selectTarget(
            SelectedMapTarget.offline(
                try #require(
                    SelectedOfflineMapTarget(
                        offlineRegionID: "pack-1",
                        sourceRegionID: "region-1"
                    )
                )
            )
        )

        #expect(controller.drawingCanvasSession.lastOpenedMapRegionKey == "offline:pack-1")
        #expect(controller.drawingCanvasSession.loadedCanvasRegionID == "region-1")
        #expect(controller.drawingCanvasSession.currentCanvasSourceID == nil)
        #expect(controller.drawingCanvasSession.currentCanvasInfo == nil)
        #expect(controller.drawingCanvasSession.canvasState.drawings.isEmpty)
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1") == nil)
        #expect(controller.pendingDiscardedCanvasRegionID == nil)
        #expect(controller.skipDraftRestoreForNextRegionLoad == false)
        #expect(controller.sceneUIState.activityState == .default)
    }

    @Test func enteringDrawClosesLayerSheetAndLeavingDrawCachesDraftWithoutActiveStroke() throws {
        let controller = makeController()
        controller.selectTarget(SelectedMapTarget.online(try #require(SelectedOnlineMapTarget(regionID: "region-1"))))
        controller.presentSheet(.layers)

        controller.changeActivityState(to: .draw)

        #expect(controller.sceneUIState.activityState == .draw)
        #expect(controller.sceneUIState.activeSheet == nil)

        controller.drawingCanvasSession.currentCanvasName = "Unsaved"
        controller.drawingCanvasSession.canvasState.setTool(.line)
        controller.drawingCanvasSession.canvasState.startStroke(point: GeoPoint(latitude: -35.0, longitude: 149.0))
        controller.drawingCanvasSession.canvasState.appendPoint(GeoPoint(latitude: -35.001, longitude: 149.001))

        controller.changeActivityState(to: .default)

        #expect(controller.sceneUIState.activityState == .default)
        #expect(controller.drawingCanvasSession.canvasState.activeStroke.isEmpty)
        #expect(controller.drawingCanvasSession.canvasState.selectedDrawingID == nil)
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.info == CanvasInfo(title: "Unsaved", notes: ""))
        #expect(controller.drawingCanvasSession.draft(forRegionID: "region-1")?.drawings.isEmpty == true)
    }
}

@MainActor
private func makeController() -> MapShellController {
    MapShellController(
        user: User(id: "user-1", displayName: nil, email: nil),
        mapSessionStore: LocalStubMapSessionStore(snapshot: nil),
        loadCachedRegions: { nil },
        refreshRegions: { RefreshAvailableRegionsResult(providers: [], changed: false) },
        loadCachedStyles: { [] },
        refreshStyles: { [] }
    )
}

private func sampleDrawing(id: String) -> MapDrawing {
    MapDrawing(
        id: id,
        featureType: .line,
        points: [
            GeoPoint(latitude: -35.0, longitude: 149.0),
            GeoPoint(latitude: -35.001, longitude: 149.001)
        ]
    )
}

private final class SendableFlag: @unchecked Sendable {
    var value = false
}

private struct LocalStubMapSessionStore: MapSessionStoring {
    let snapshot: MapSessionSnapshot?

    func loadSnapshot() throws -> MapSessionSnapshot? {
        snapshot
    }

    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws {}
}
