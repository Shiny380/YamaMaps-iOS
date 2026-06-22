import Foundation

struct PendingCanvasCloseAction: Sendable {
    let continueClose: @Sendable () -> Void
}

struct CanvasCloseSaveDecision: Equatable, Sendable {
    let shouldOverwriteCurrent: Bool
    let requestedName: String
}

func hasUnsavedCanvasChanges(
    drawingCanvasSession: DrawingCanvasSessionState,
    savedCanvases: [SavedCanvas]
) -> Bool {
    let currentDraft = drawingCanvasSession.snapshotCurrentDraft()
    let baseline = resolveCanvasBaselineDraft(
        currentCanvasSourceID: drawingCanvasSession.currentCanvasSourceID,
        savedCanvases: savedCanvases
    )
    return currentDraft.drawings != baseline.drawings || currentDraft.info != baseline.info
}

func resolveCanvasCloseSaveDecision(
    currentCanvasID: String?,
    currentCanvasName: String?,
    savedCanvases: [SavedCanvas]
) -> CanvasCloseSaveDecision {
    let savedCanvas = resolveSavedCanvas(currentCanvasID: currentCanvasID, savedCanvases: savedCanvases)
    let normalizedCurrentName = currentCanvasName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let fallbackSavedName = savedCanvas?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let requestedName = normalizedCurrentName.isEmpty ? fallbackSavedName : normalizedCurrentName
    let shouldOverwriteCurrent = currentCanvasID != nil &&
        !requestedName.isEmpty &&
        savedCanvas != nil &&
        (
            normalizedCurrentName.isEmpty ||
                resolveCanvasIDForSave(
                    currentCanvasID: currentCanvasID,
                    currentCanvasName: savedCanvas?.name,
                    requestedName: requestedName
                ) != nil
        )

    return CanvasCloseSaveDecision(
        shouldOverwriteCurrent: shouldOverwriteCurrent,
        requestedName: requestedName
    )
}

func resolveCanvasCloseDialogPrefillName(
    currentCanvasID: String?,
    currentCanvasName: String?,
    savedCanvases: [SavedCanvas]
) -> String {
    let normalizedCurrentName = currentCanvasName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !normalizedCurrentName.isEmpty {
        return currentCanvasName ?? ""
    }
    return resolveSavedCanvas(currentCanvasID: currentCanvasID, savedCanvases: savedCanvases)?.name ?? ""
}

func loadSavedCanvasIntoSession(
    regionID: String,
    savedCanvas: SavedCanvas,
    drawingCanvasSession: DrawingCanvasSessionState
) {
    drawingCanvasSession.canvasState.loadCanvas(savedDrawings: savedCanvas.drawings)
    drawingCanvasSession.currentCanvasSourceID = savedCanvas.id
    drawingCanvasSession.currentCanvasInfo = savedCanvas.info
    drawingCanvasSession.setDraft(
        CanvasDraft(
            sourceCanvasID: savedCanvas.id,
            info: savedCanvas.info,
            drawings: savedCanvas.drawings
        ),
        forRegionID: regionID
    )
}

func applyDraftCanvasInfoToSession(
    drawingCanvasSession: DrawingCanvasSessionState,
    regionID: String?,
    sourceCanvasID: String?,
    title: String,
    notes: String
) {
    drawingCanvasSession.currentCanvasSourceID = sourceCanvasID
    drawingCanvasSession.currentCanvasName = title
    drawingCanvasSession.currentCanvasNotes = notes
    guard let regionID else {
        return
    }
    drawingCanvasSession.setDraft(
        drawingCanvasSession.snapshotCurrentDraft(
            sourceCanvasID: sourceCanvasID,
            name: title,
            notes: notes
        ),
        forRegionID: regionID
    )
}

func detachDeletedCanvasFromDrafts(
    drawingCanvasSession: DrawingCanvasSessionState,
    activeCanvasRegionID: String?,
    regionID: String,
    deletedCanvasID: String
) {
    if let existingDraft = drawingCanvasSession.draft(forRegionID: regionID),
       existingDraft.sourceCanvasID == deletedCanvasID {
        drawingCanvasSession.setDraft(
            CanvasDraft(
                sourceCanvasID: nil,
                info: existingDraft.info,
                drawings: existingDraft.drawings,
                history: existingDraft.history
            ),
            forRegionID: regionID
        )
    }

    if activeCanvasRegionID == regionID,
       drawingCanvasSession.currentCanvasSourceID == deletedCanvasID {
        drawingCanvasSession.currentCanvasSourceID = nil
        let activeDraft = drawingCanvasSession.draft(forRegionID: regionID)
        drawingCanvasSession.currentCanvasInfo = activeDraft?.info.isEmpty == false
            ? activeDraft?.info
            : drawingCanvasSession.currentCanvasInfo
    }
}

func syncSavedCanvasToDrafts(
    drawingCanvasSession: DrawingCanvasSessionState,
    activeCanvasRegionID: String?,
    regionID: String,
    savedCanvas: SavedCanvas
) {
    if let existingDraft = drawingCanvasSession.draft(forRegionID: regionID),
       existingDraft.sourceCanvasID == savedCanvas.id {
        drawingCanvasSession.setDraft(
            CanvasDraft(
                sourceCanvasID: existingDraft.sourceCanvasID,
                info: savedCanvas.info,
                drawings: existingDraft.drawings,
                history: existingDraft.history
            ),
            forRegionID: regionID
        )
    }

    if activeCanvasRegionID == regionID,
       drawingCanvasSession.currentCanvasSourceID == savedCanvas.id {
        drawingCanvasSession.currentCanvasInfo = savedCanvas.info
    }
}

private func resolveCanvasBaselineDraft(
    currentCanvasSourceID: String?,
    savedCanvases: [SavedCanvas]
) -> CanvasDraft {
    guard let savedCanvas = resolveSavedCanvas(currentCanvasID: currentCanvasSourceID, savedCanvases: savedCanvases) else {
        return CanvasDraft()
    }
    return CanvasDraft(
        sourceCanvasID: savedCanvas.id,
        info: savedCanvas.info,
        drawings: savedCanvas.drawings
    )
}

private func resolveSavedCanvas(
    currentCanvasID: String?,
    savedCanvases: [SavedCanvas]
) -> SavedCanvas? {
    guard let currentCanvasID else {
        return nil
    }
    return savedCanvases.first(where: { $0.id == currentCanvasID })
}
