import Foundation

func requestCanvasCloseIfDirty(
    drawingCanvasSession: DrawingCanvasSessionState,
    setPendingCanvasCloseAction: (PendingCanvasCloseAction?) -> Void,
    setShowUnsavedCanvasChangesDialog: (Bool) -> Void,
    continueClose: @escaping @MainActor @Sendable () -> Void
) {
    if !hasUnsavedCanvasChanges(drawingCanvasSession: drawingCanvasSession) {
        continueClose()
        return
    }

    setPendingCanvasCloseAction(PendingCanvasCloseAction(continueClose: continueClose))
    setShowUnsavedCanvasChangesDialog(true)
}

func continuePendingCanvasClose(
    pendingCanvasCloseAction: PendingCanvasCloseAction?,
    setPendingCanvasCloseAction: (PendingCanvasCloseAction?) -> Void,
    setShowUnsavedCanvasChangesDialog: (Bool) -> Void
) {
    guard let pendingCanvasCloseAction else {
        return
    }

    setPendingCanvasCloseAction(nil)
    setShowUnsavedCanvasChangesDialog(false)
    pendingCanvasCloseAction.continueClose()
}

func cancelPendingCanvasClose(
    setPendingCanvasCloseAction: (PendingCanvasCloseAction?) -> Void,
    setShowUnsavedCanvasChangesDialog: (Bool) -> Void
) {
    setPendingCanvasCloseAction(nil)
    setShowUnsavedCanvasChangesDialog(false)
}

func openSaveCanvasDialog(
    currentCanvasName: String?,
    setSaveCanvasName: (String) -> Void,
    setShowSaveCanvasDialog: (Bool) -> Void
) {
    setSaveCanvasName(currentCanvasName ?? "")
    setShowSaveCanvasDialog(true)
}

func cacheCurrentDraft(
    drawingCanvasSession: DrawingCanvasSessionState,
    regionID: String?
) {
    guard let regionID else {
        return
    }
    drawingCanvasSession.cacheCurrentDraft(regionID: regionID)
}

func beginDrawingForActiveRegion(
    drawingCanvasSession: DrawingCanvasSessionState,
    activeCanvasRegionID: String?,
    clearTrackedLine: () -> Void,
    setDrawingCanvasVisible: (Bool) -> Void,
    setActivityState: (MapActivityState) -> Void
) {
    guard let activeCanvasRegionID else {
        return
    }

    clearTrackedLine()
    drawingCanvasSession.loadDraftForRegion(activeCanvasRegionID)
    setDrawingCanvasVisible(true)
    setActivityState(.draw)
}

func resetDrawingSessionForRegionOpen(
    drawingCanvasSession: DrawingCanvasSessionState,
    clearTrackedLine: () -> Void,
    discardCurrentDraft: Bool,
    uiDrawingCanvasVisible: Bool,
    setActivityState: (MapActivityState) -> Void,
    setDrawingCanvasVisible: (Bool) -> Void,
    setPendingDiscardedCanvasRegionID: (String?) -> Void,
    dismissPresentedCanvasUI: () -> Void,
    setSkipDraftRestoreForNextRegionLoad: (Bool) -> Void
) {
    let loadedRegionID = drawingCanvasSession.loadedCanvasRegionID
    if discardCurrentDraft {
        if let loadedRegionID {
            drawingCanvasSession.removeDraft(forRegionID: loadedRegionID)
            setPendingDiscardedCanvasRegionID(loadedRegionID)
        }
    } else {
        cacheCurrentDraft(drawingCanvasSession: drawingCanvasSession, regionID: loadedRegionID)
        setPendingDiscardedCanvasRegionID(nil)
    }

    clearTrackedLine()
    drawingCanvasSession.canvasState.cancelActiveStroke()
    drawingCanvasSession.clearActiveCanvas(resetHistory: true)
    drawingCanvasSession.loadedCanvasRegionID = nil
    drawingCanvasSession.canvasState.resetToDefaults(resetHistory: true)
    setActivityState(.default)
    setDrawingCanvasVisible(uiDrawingCanvasVisible)
    dismissPresentedCanvasUI()
    setSkipDraftRestoreForNextRegionLoad(true)
}

func syncCanvasSessionRegionChange(
    activeCanvasRegionID: String?,
    pendingDiscardedCanvasRegionID: String?,
    skipDraftRestoreForNextRegionLoad: Bool,
    drawingCanvasSession: DrawingCanvasSessionState,
    cacheCurrentDraft: (String?) -> Void,
    refreshSavedCanvases: (String?) -> Void,
    loadDraftForRegion: (String) -> Void,
    clearPendingDiscardedCanvasRegionID: () -> Void,
    clearSkipDraftRestoreForNextRegionLoad: () -> Void
) {
    let regionID = activeCanvasRegionID
    if let regionID, pendingDiscardedCanvasRegionID == regionID {
        drawingCanvasSession.removeDraft(forRegionID: regionID)
    }

    let didRegionChange = drawingCanvasSession.loadedCanvasRegionID != activeCanvasRegionID
    let shouldSkipDraftRestore = skipDraftRestoreForNextRegionLoad
    if didRegionChange {
        cacheCurrentDraft(drawingCanvasSession.loadedCanvasRegionID)
        drawingCanvasSession.canvasState.cancelActiveStroke()
    }

    refreshSavedCanvases(regionID)
    if let regionID {
        if didRegionChange && !shouldSkipDraftRestore {
            loadDraftForRegion(regionID)
        }
    } else {
        drawingCanvasSession.clearActiveCanvas(resetHistory: true)
    }

    drawingCanvasSession.loadedCanvasRegionID = regionID
    if shouldSkipDraftRestore {
        clearSkipDraftRestoreForNextRegionLoad()
    }
    if pendingDiscardedCanvasRegionID == regionID {
        clearPendingDiscardedCanvasRegionID()
    }
}

func handleDrawingActivityCleanup(
    activityState: MapActivityState,
    cacheCurrentDraft: () -> Void,
    drawingCanvasState: DrawingCanvasState,
    closeLayersSheet: () -> Void
) {
    if activityState == .draw || activityState == .record {
        closeLayersSheet()
    }
    if activityState != .draw {
        cacheCurrentDraft()
        drawingCanvasState.cancelActiveStroke()
        drawingCanvasState.clearSelectionState()
    }
}

func shouldOpenCopyRestrictedPlanReadOnly(canCopyOrExport: Bool) -> Bool {
    !canCopyOrExport
}

func shouldStartBlankPlanForPlanning(
    canEdit: Bool,
    canCopyOrExport: Bool
) -> Bool {
    !canEdit && !canCopyOrExport
}

func requestNewCanvasWithCloseCheck(
    regionID: String?,
    requestCanvasCloseIfDirty: (@escaping @MainActor @Sendable () -> Void) -> Void,
    clearTrackedLine: @escaping () -> Void,
    clearActiveCanvas: @escaping () -> Void,
    setRegionDraft: @escaping (String, CanvasDraft) -> Void,
    dismissPicker: @escaping () -> Void,
    enterDrawSession: @escaping () -> Void
) {
    guard let regionID else {
        return
    }

    requestCanvasCloseIfDirty {
        clearTrackedLine()
        clearActiveCanvas()
        setRegionDraft(regionID, CanvasDraft())
        dismissPicker()
        enterDrawSession()
    }
}

func requestSavedCanvasOpenWithCloseCheck(
    regionID: String?,
    currentCanvasSourceID: String?,
    savedCanvas: SavedCanvas,
    requestCanvasCloseIfDirty: (@escaping @MainActor @Sendable () -> Void) -> Void,
    clearTrackedLine: @escaping () -> Void,
    loadCanvas: @escaping (SavedCanvas) -> Void,
    dismissPicker: @escaping () -> Void,
    completeCanvasOpen: @escaping () -> Void
) {
    guard regionID != nil else {
        return
    }

    if savedCanvas.id == currentCanvasSourceID {
        dismissPicker()
        completeCanvasOpen()
        return
    }

    requestCanvasCloseIfDirty {
        clearTrackedLine()
        loadCanvas(savedCanvas)
        dismissPicker()
        completeCanvasOpen()
    }
}

func applyCanvasViewPresentation(
    setDrawingCanvasVisible: (Bool) -> Void,
    setActivityState: (MapActivityState) -> Void
) {
    setDrawingCanvasVisible(true)
    setActivityState(.default)
}
