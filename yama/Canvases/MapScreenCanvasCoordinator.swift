import Foundation
import Observation

@MainActor
@Observable
final class MapScreenCanvasCoordinator {
    struct Dependencies {
        let drawingCanvasSession: DrawingCanvasSessionState
        let recordingRepository: RecordingGPXRepository
        let onBeginDrawing: () -> Void
        let onRequestCloseDrawing: (@escaping @Sendable () -> Void) -> Void
        let onLoadSavedCanvas: (SavedCanvas) -> Void
        let onDeleteSavedCanvas: (SavedCanvas) throws -> Void
        let onSaveActiveCanvas: (_ name: String, _ notes: String?, _ overwriteCanvasID: String?) throws -> SavedCanvas?
        let onApplyDraftCanvasInfo: (_ title: String, _ notes: String) -> Void
        let onUpdateSavedCanvasInfo: (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) throws -> SavedCanvas
        let onImportGeoJSONCanvas: (ImportedCanvasPayload) throws -> SavedCanvas
        let onOpenRegionByID: (String) -> RegionOpenByIDResult
        let onClearDisplayedRoute: () -> Void
        let onActivityStateChange: (MapActivityState) -> Void
    }

    struct Context {
        var selectedTargetRegionID: String?
        var activeRegionName: String?
        var savedCanvases: [SavedCanvas] = []
        var savedRecordings: [SavedRouteRecording] = []
        var displayedSavedRecording: DisplayedSavedRecording?
        var recordingRegionID: String?
    }

    struct PresentationState {
        var isPresentingCanvasPicker = false
        var isPresentingCanvasImport = false
        var isPresentingCanvasSaveDialog = false
        var canvasSaveName = ""
        var infoEditor = CanvasInfoEditorState()
        var export = CanvasExportState()
    }

    struct CanvasInfoEditorState {
        var isPresenting = false
        var target: CanvasInfoEditorTarget?
        var title = ""
        var notes = ""
        var isPresentingDismissChanges = false

        mutating func openDraft(currentCanvasName: String?, currentCanvasNotes: String) {
            target = .draft
            title = currentCanvasName ?? ""
            notes = currentCanvasNotes
            isPresenting = true
        }

        mutating func openSavedCanvas(_ savedCanvas: SavedCanvas) {
            target = .savedCanvas(savedCanvas)
            title = savedCanvas.name
            notes = savedCanvas.notes
            isPresenting = true
        }

        mutating func dismiss() {
            isPresentingDismissChanges = false
            isPresenting = false
            target = nil
            title = ""
            notes = ""
        }
    }

    struct CanvasExportState {
        var context: CanvasExportContext?
        var scope: ExportScope = .entireCanvas
        var format: DrawingExportFormat = .geoJSON
        var fileName = ""
        var document: ExportedCanvasDocument?

        mutating func present(
            context: CanvasExportContext,
            preferredScope: ExportScope
        ) {
            let initialScope = resolveInitialExportScope(
                availableScopes: context.availableScopes,
                preferredScope: preferredScope,
                hasSelectedDrawing: context.hasSelectedDrawing
            )
            let initialFormat = context.availableFormats(for: initialScope).first ?? .geoJSON
            self.context = context
            scope = initialScope
            format = initialFormat
            syncFileName()
        }

        mutating func dismissDialog() {
            context = nil
        }

        mutating func syncFileName() {
            guard let context else {
                return
            }
            fileName = buildDrawingExportFileName(
                regionID: context.metadata.regionID,
                canvasName: context.metadata.canvasName,
                selectedDrawingID: context.selectedDrawingID,
                scope: scope,
                format: format
            )
        }

        func buildDocument(using recordingRepository: RecordingGPXRepository) throws -> ExportedCanvasDocument {
            guard let context else {
                throw GeoJSONExportError.selectedDrawingUnavailable
            }

            let normalizedFileName = normalizeDrawingExportFileName(fileName, format: format)
            let temporaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
                .appendingPathComponent(normalizedFileName, isDirectory: false)

            let fileContents: String
            switch format {
            case .geoJSON:
                fileContents = try DrawingGeoJSONExporter.buildGeoJSON(
                    drawings: context.drawings,
                    metadata: context.metadata,
                    scope: scope,
                    selectedDrawingID: context.selectedDrawingID
                )
            case .gpx:
                let route = DrawingGPXExporter.buildRoute(
                    drawings: context.drawings,
                    metadata: context.metadata,
                    scope: scope,
                    selectedDrawingID: context.selectedDrawingID,
                    routeName: stripDrawingExportFileExtension(normalizedFileName),
                    exportedAtEpochMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000)
                )
                fileContents = recordingRepository.exportRouteXML(route)
            }

            try CanvasDocumentIO.writeText(fileContents, to: temporaryURL)
            return ExportedCanvasDocument(fileURL: temporaryURL, fileName: normalizedFileName)
        }
    }

    struct TrackingState {
        var drawingStatsSheetState: DrawingStatsSheetState?
        var selectedPoiDistanceDisplay: String?
        var trackedLineTarget: TrackedLineTarget?
        var trackedLineDistances: LineTrackingResult?

        mutating func clearTracking() {
            trackedLineTarget = nil
            trackedLineDistances = nil
        }

        mutating func startTracking(_ target: TrackedLineTarget) {
            trackedLineTarget = target
            trackedLineDistances = nil
        }

        mutating func applyLineTrackingResolution(_ resolution: LineTrackingEffectResolution) {
            trackedLineTarget = resolution.trackedLineTarget
            trackedLineDistances = resolution.trackedLineDistances
        }
    }

    let dependencies: Dependencies

    var onShowToast: (String) -> Void = { _ in }
    var onShowFollowupToast: (String) -> Void = { _ in }
    var context = Context()
    var presentationState = PresentationState()
    var trackingState = TrackingState()

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var drawingCanvasState: DrawingCanvasState {
        dependencies.drawingCanvasSession.canvasState
    }

    func updateContext(_ context: Context) {
        self.context = context
    }

    func selectedDrawing() -> MapDrawing? {
        guard let selectedDrawingID = drawingCanvasState.selectedDrawingID else {
            return nil
        }
        return drawingCanvasState.drawings.first { $0.id == selectedDrawingID }
    }

    func resolvedTrackedLineDrawing() -> MapDrawing? {
        resolveTrackedLineDrawing(
            drawings: drawingCanvasState.drawings,
            trackedLineTarget: trackingState.trackedLineTarget,
            activeRecordingRegionID: context.recordingRegionID,
            availableSavedRouteRecordingIDs: Set(context.savedRecordings.map(\.id))
        )
    }

    func trackedLineDrawingID() -> String? {
        resolvedTrackedLineDrawing()?.id
    }

    func lineTrackingEffectKey(currentLocation: MapCurrentLocation?) -> LineTrackingEffectKey {
        LineTrackingEffectKey(
            trackedLineTarget: trackingState.trackedLineTarget,
            trackedLineDrawing: resolvedTrackedLineDrawing(),
            currentLocation: currentLocation
        )
    }

    func lineTrackingDisplay() -> String? {
        guard trackingState.trackedLineTarget != nil else {
            return nil
        }
        return formatLineTrackingDisplay(result: trackingState.trackedLineDistances, drawing: resolvedTrackedLineDrawing())
    }

    func isLineTrackingActive() -> Bool {
        trackingState.trackedLineTarget != nil
    }

    func currentCanvasSourceID() -> String? {
        dependencies.drawingCanvasSession.currentCanvasSourceID
    }

    func hasCurrentDraftCanvas() -> Bool {
        guard let selectedTargetRegionID = context.selectedTargetRegionID,
              let draft = dependencies.drawingCanvasSession.draft(forRegionID: selectedTargetRegionID) else {
            return false
        }
        return !draft.drawings.isEmpty || draft.sourceCanvasID != nil
    }

    func openCanvasPicker() {
        presentationState.isPresentingCanvasPicker = true
    }

    func dismissCanvasPicker() {
        presentationState.isPresentingCanvasPicker = false
    }

    func openCanvasImportPicker() {
        presentationState.isPresentingCanvasPicker = false
        presentationState.isPresentingCanvasImport = true
    }

    func dismissCanvasImportPicker() {
        presentationState.isPresentingCanvasImport = false
    }

    func openCanvasSaveDialog() {
        presentationState.canvasSaveName = dependencies.drawingCanvasSession.currentCanvasName ?? ""
        presentationState.isPresentingCanvasSaveDialog = true
    }

    func dismissCanvasSaveDialog() {
        presentationState.isPresentingCanvasSaveDialog = false
    }

    func confirmCanvasSave() {
        let requestedName = presentationState.canvasSaveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedName.isEmpty else {
            return
        }
        do {
            _ = try dependencies.onSaveActiveCanvas(
                requestedName,
                dependencies.drawingCanvasSession.currentCanvasNotes,
                dependencies.drawingCanvasSession.currentCanvasSourceID
            )
            presentationState.isPresentingCanvasSaveDialog = false
            onShowToast("Saved plan")
        } catch {
            onShowToast("Failed to save plan")
        }
    }

    func openCanvasInfoEditor() {
        presentationState.infoEditor.openDraft(
            currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
            currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes
        )
    }

    func resolvedCanvasInfoConfirmLabel() -> String {
        canvasInfoConfirmLabel(
            target: presentationState.infoEditor.target,
            currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
            currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            title: presentationState.infoEditor.title,
            notes: presentationState.infoEditor.notes
        )
    }

    func canConfirmCurrentCanvasInfo() -> Bool {
        canConfirmCanvasInfo(
            target: presentationState.infoEditor.target,
            title: presentationState.infoEditor.title
        )
    }

    func currentCanvasInfoHasChanges() -> Bool {
        hasCanvasInfoChanges(
            target: presentationState.infoEditor.target,
            currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
            currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            title: presentationState.infoEditor.title,
            notes: presentationState.infoEditor.notes
        )
    }

    func requestCanvasInfoDismiss() {
        if currentCanvasInfoHasChanges() {
            presentationState.infoEditor.isPresentingDismissChanges = true
        } else {
            dismissCanvasInfoEditor()
        }
    }

    func dismissCanvasInfoEditor() {
        presentationState.infoEditor.dismiss()
    }

    func confirmCanvasInfo() {
        guard canConfirmCurrentCanvasInfo() else {
            return
        }

        switch presentationState.infoEditor.target {
        case .draft:
            dependencies.onApplyDraftCanvasInfo(
                presentationState.infoEditor.title,
                presentationState.infoEditor.notes
            )
            dismissCanvasInfoEditor()
        case let .savedCanvas(savedCanvas):
            guard currentCanvasInfoHasChanges() else {
                dismissCanvasInfoEditor()
                return
            }
            let requestedTitle = presentationState.infoEditor.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !requestedTitle.isEmpty else {
                return
            }
            do {
                _ = try dependencies.onUpdateSavedCanvasInfo(
                    savedCanvas,
                    requestedTitle,
                    presentationState.infoEditor.notes
                )
                dismissCanvasInfoEditor()
            } catch {
                onShowToast("Failed to update plan info")
            }
        case nil:
            break
        }
    }

    func openSelectedDrawingStats(selectedDrawing: MapDrawing?) {
        guard let selectedDrawing else {
            return
        }
        trackingState.drawingStatsSheetState = openDrawingStatsSheet(drawing: selectedDrawing)
    }

    func dismissDrawingStats() {
        trackingState.drawingStatsSheetState = nil
    }

    func confirmDrawingStats(title: String, notes: String) {
        guard let drawing = trackingState.drawingStatsSheetState?.drawing else {
            trackingState.drawingStatsSheetState = nil
            return
        }
        drawingCanvasState.updateDrawingInfo(drawingID: drawing.id, title: title, notes: notes)
        if let updated = drawingCanvasState.drawings.first(where: { $0.id == drawing.id }) {
            trackingState.drawingStatsSheetState = DrawingStatsSheetState(
                drawing: updated,
                title: title,
                notes: notes,
                lineElevationState: trackingState.drawingStatsSheetState?.lineElevationState ?? .idle
            )
        } else {
            trackingState.drawingStatsSheetState = nil
        }
    }

    func openCanvasExport() {
        let context = buildDrawingSessionCanvasExportContext(
            drawings: drawingCanvasState.snapshotDrawings(),
            regionID: context.selectedTargetRegionID,
            canvasName: dependencies.drawingCanvasSession.currentCanvasName,
            canvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            canvasID: dependencies.drawingCanvasSession.currentCanvasSourceID,
            selectedDrawingID: drawingCanvasState.selectedDrawingID,
            hasActiveStroke: drawingCanvasState.hasActiveStroke
        )
        presentCanvasExport(context: context, preferredScope: .selectedDrawing)
    }

    func openSavedCanvasExport(_ savedCanvas: SavedCanvas) {
        let context = buildSavedCanvasExportContext(savedCanvas)
        presentCanvasExport(context: context, preferredScope: .entireCanvas)
    }

    func presentCanvasExport(
        context: CanvasExportContext,
        preferredScope: ExportScope
    ) {
        presentationState.export.present(context: context, preferredScope: preferredScope)
    }

    func dismissCanvasExportDialog() {
        presentationState.export.dismissDialog()
    }

    func syncCanvasExportScope(_ newScope: ExportScope) {
        guard let canvasExportContext = presentationState.export.context else {
            return
        }
        let availableFormats = canvasExportContext.availableFormats(for: newScope)
        if !availableFormats.contains(presentationState.export.format), let firstFormat = availableFormats.first {
            presentationState.export.format = firstFormat
        }
        presentationState.export.syncFileName()
    }

    func syncCanvasExportFormat() {
        guard presentationState.export.context != nil else {
            return
        }
        presentationState.export.syncFileName()
    }

    func confirmCanvasExport() {
        guard presentationState.export.context != nil else {
            return
        }

        do {
            let exportDocument = try presentationState.export.buildDocument(using: dependencies.recordingRepository)
            presentationState.export.dismissDialog()
            presentationState.export.document = exportDocument
        } catch GeoJSONExportError.selectedDrawingRequired {
            onShowToast("Select a drawing first")
        } catch GeoJSONExportError.selectedDrawingUnavailable {
            onShowToast("Selected drawing is no longer available")
        } catch GeoJSONExportError.invalidGeometry {
            onShowToast("Unable to export drawing geometry")
        } catch {
            onShowToast("Failed to export plan")
        }
    }

    func completeCanvasExport(_ exportDocument: ExportedCanvasDocument) {
        onShowToast("Exported \(exportDocument.fileName)")
        cleanupCanvasExportDocument(exportDocument)
    }

    func cancelCanvasExport(_ exportDocument: ExportedCanvasDocument) {
        cleanupCanvasExportDocument(exportDocument)
    }

    func cleanupCanvasExportDocument(_ exportDocument: ExportedCanvasDocument) {
        try? FileManager.default.removeItem(at: exportDocument.fileURL.deletingLastPathComponent())
        presentationState.export.document = nil
    }

    func importCanvas(_ sourceURL: URL, activeRegionID: String?) {
        presentationState.isPresentingCanvasImport = false

        do {
            let outcome = try importGeoJSONCanvas(
                sourceURL: sourceURL,
                activeRegionID: activeRegionID,
                onImportGeoJSONCanvas: dependencies.onImportGeoJSONCanvas,
                onOpenRegionByID: dependencies.onOpenRegionByID
            )
            onShowToast(outcome.successMessage)
            if let followupMessage = outcome.followupMessage {
                onShowFollowupToast(followupMessage)
            }
        } catch let error as GeoJSONImportError {
            onShowToast(error.errorDescription ?? "GeoJSON import failed")
        } catch let error as CanvasDocumentIOError {
            switch error {
            case .unableToOpenSelectedFile:
                onShowToast("Unable to open the selected file.")
            case .unableToOpenExportDestination:
                onShowToast("GeoJSON import failed.")
            }
        } catch {
            onShowToast("GeoJSON import failed.")
        }
    }

    func createNewCanvas() {
        dependencies.onRequestCloseDrawing {
            Task { @MainActor in
                self.dependencies.onClearDisplayedRoute()
                self.dependencies.drawingCanvasSession.clearActiveCanvas(resetHistory: true)
                if let selectedTargetRegionID = self.context.selectedTargetRegionID {
                    self.dependencies.drawingCanvasSession.setDraft(CanvasDraft(), forRegionID: selectedTargetRegionID)
                }
                self.presentationState.isPresentingCanvasPicker = false
                self.dependencies.onBeginDrawing()
            }
        }
    }

    func reopenCurrentDraftCanvas() {
        presentationState.isPresentingCanvasPicker = false
        dependencies.onBeginDrawing()
    }

    func openSavedCanvas(_ savedCanvas: SavedCanvas) {
        requestSavedCanvasOpenWithCloseCheck(
            regionID: context.selectedTargetRegionID,
            currentCanvasSourceID: dependencies.drawingCanvasSession.currentCanvasSourceID,
            savedCanvas: savedCanvas,
            requestCanvasCloseIfDirty: dependencies.onRequestCloseDrawing,
            clearTrackedLine: dependencies.onClearDisplayedRoute,
            loadCanvas: dependencies.onLoadSavedCanvas,
            dismissPicker: { Task { @MainActor in self.presentationState.isPresentingCanvasPicker = false } },
            enterDrawSession: { Task { @MainActor in self.dependencies.onBeginDrawing() } }
        )
    }

    func openSavedCanvasInfo(_ savedCanvas: SavedCanvas) {
        presentationState.infoEditor.openSavedCanvas(savedCanvas)
        presentationState.isPresentingCanvasPicker = false
    }

    func deleteSavedCanvas(_ savedCanvas: SavedCanvas) {
        do {
            try dependencies.onDeleteSavedCanvas(savedCanvas)
            onShowToast("Deleted \(savedCanvas.name)")
        } catch {
            onShowToast("Failed to delete plan")
        }
    }

    func closeDrawingTools() {
        closeDrawingPalette(setActivityState: dependencies.onActivityStateChange)
    }

    func startSelectedDrawingLineTracking(selectedDrawing: MapDrawing?) {
        guard let selectedDrawing, selectedDrawing.isTrackableLineDrawing else {
            return
        }
        trackingState.startTracking(.drawing(selectedDrawing.id))
    }

    func startDisplayedSavedRouteTracking() {
        guard let displayedSavedRecording = context.displayedSavedRecording,
              let target = savedRouteToTrackedLineTarget(
                recordingID: displayedSavedRecording.recording.id,
                routeRegionID: context.recordingRegionID,
                points: displayedSavedRecording.points
              ) else {
            return
        }
        trackingState.startTracking(target)
    }

    func stopLineTracking() {
        trackingState.clearTracking()
    }

    func syncLineTrackingEffect(currentLocation: MapCurrentLocation?) {
        let resolution = resolveLineTrackingEffectResolution(
            trackedLineTarget: trackingState.trackedLineTarget,
            trackedLineDrawing: resolvedTrackedLineDrawing(),
            currentLocation: currentLocation
        )
        trackingState.applyLineTrackingResolution(resolution)
    }

    func syncCanvasEffectsForTargetChange() {
        stopLineTracking()
    }

    func syncCanvasEffectsForRegionNavigationChange() {
        stopLineTracking()
    }

    func syncCanvasEffectsForActivityChange() {
    }

    func syncCanvasExportPresentationForScopeChange() {
        syncCanvasExportScope(presentationState.export.scope)
    }

    func syncCanvasExportPresentationForFormatChange() {
        syncCanvasExportFormat()
    }

    func refreshSelectedPoiDistanceDisplay(
        currentLocation: MapCurrentLocation?,
        loadFallbackLastKnownLocation: @escaping @Sendable () async -> PoiDistanceLocationFix?
    ) async {
        guard let activeSelectedDrawing = selectedDrawing() else {
            trackingState.selectedPoiDistanceDisplay = nil
            return
        }
        guard let poiPoint = activeSelectedDrawing.selectedPoiPointOrNull() else {
            trackingState.selectedPoiDistanceDisplay = nil
            return
        }

        let selectedDrawingID = activeSelectedDrawing.id
        let currentFix = currentLocation.map(PoiDistanceLocationFix.init)
        let nowUptimeSeconds = ProcessInfo.processInfo.systemUptime
        let display = await resolveSelectedPoiDistanceDisplay(
            poiPoint: poiPoint,
            currentUserLocation: currentFix,
            nowUptimeSeconds: nowUptimeSeconds,
            loadFallbackLastKnownLocation: loadFallbackLastKnownLocation
        )

        guard selectedDrawing()?.id == selectedDrawingID,
              selectedDrawing()?.selectedPoiPointOrNull() == poiPoint else {
            return
        }
        trackingState.selectedPoiDistanceDisplay = display
    }
}

struct GeoJSONCanvasImportOutcome {
    let successMessage: String
    let followupMessage: String?
}

func buildDrawingSessionCanvasExportContext(
    drawings: [MapDrawing],
    regionID: String?,
    canvasName: String?,
    canvasNotes: String,
    canvasID: String?,
    selectedDrawingID: String?,
    hasActiveStroke: Bool,
    exportedAt: Date = Date()
) -> CanvasExportContext {
    CanvasExportContext(
        drawings: drawings,
        metadata: ExportableCanvasMetadata(
            regionID: regionID,
            canvasName: canvasName,
            canvasNotes: canvasNotes,
            canvasID: canvasID,
            exportedAt: ISO8601DateFormatter().string(from: exportedAt)
        ),
        selectedDrawingID: selectedDrawingID,
        availableScopes: drawingSessionExportScopes(),
        hasActiveStroke: hasActiveStroke
    )
}

func buildSavedCanvasExportContext(
    _ savedCanvas: SavedCanvas,
    exportedAt: Date = Date()
) -> CanvasExportContext {
    CanvasExportContext(
        drawings: savedCanvas.drawings,
        metadata: ExportableCanvasMetadata(
            regionID: savedCanvas.regionID,
            canvasName: savedCanvas.name,
            canvasNotes: savedCanvas.notes,
            canvasID: savedCanvas.id,
            exportedAt: ISO8601DateFormatter().string(from: exportedAt)
        ),
        selectedDrawingID: nil,
        availableScopes: savedCanvasExportScopes(),
        hasActiveStroke: false
    )
}

func importGeoJSONCanvas(
    sourceURL: URL,
    activeRegionID: String?,
    onImportGeoJSONCanvas: (ImportedCanvasPayload) throws -> SavedCanvas,
    onOpenRegionByID: (String) -> RegionOpenByIDResult
) throws -> GeoJSONCanvasImportOutcome {
    let geoJSON = try CanvasDocumentIO.readText(from: sourceURL)
    let imported = try DrawingGeoJSONImporter.parseGeoJSON(
        geoJSON,
        fileDisplayName: CanvasDocumentIO.resolveDisplayName(sourceURL: sourceURL)
    )
    let savedCanvas = try onImportGeoJSONCanvas(imported)
    let openResult = imported.regionID == activeRegionID
        ? nil
        : onOpenRegionByID(imported.regionID)
    let importAction = resolveExternalGeoJSONImportAction(
        targetRegionID: imported.regionID,
        activeCanvasRegionID: activeRegionID,
        openResult: openResult
    )

    let followupMessage: String?
    if case let .showError(message) = importAction {
        followupMessage = message
    } else {
        followupMessage = nil
    }

    return GeoJSONCanvasImportOutcome(
        successMessage: geoJSONImportSuccessMessage(
            savedCanvasName: savedCanvas.name,
            targetRegionID: imported.regionID,
            activeCanvasRegionID: activeRegionID,
            skippedFeatureCount: imported.skippedFeatureCount
        ),
        followupMessage: followupMessage
    )
}

struct LineTrackingEffectKey: Equatable {
    let trackedLineTarget: TrackedLineTarget?
    let trackedLineDrawing: MapDrawing?
    let currentLocation: MapCurrentLocation?
}

struct CanvasExportContext: Identifiable {
    let id = UUID()
    let drawings: [MapDrawing]
    let metadata: ExportableCanvasMetadata
    let selectedDrawingID: String?
    let availableScopes: [ExportScope]
    let hasActiveStroke: Bool

    var hasSelectedDrawing: Bool {
        selectedDrawingID != nil
    }

    func availableFormats(for scope: ExportScope) -> [DrawingExportFormat] {
        availableScopes == savedCanvasExportScopes()
            ? savedCanvasExportFormats()
            : drawingExportFormats(
                drawings: drawings,
                scope: scope,
                selectedDrawingID: selectedDrawingID
            )
    }
}

struct ExportedCanvasDocument: Identifiable {
    let id = UUID()
    let fileURL: URL
    let fileName: String
}
