import Foundation
import Observation

struct CanvasDraft: Equatable, Sendable, Codable {
    let sourceCanvasID: String?
    let info: CanvasInfo
    let drawings: [MapDrawing]
    let history: DrawingHistorySnapshot

    init(
        sourceCanvasID: String? = nil,
        info: CanvasInfo = CanvasInfo(),
        drawings: [MapDrawing] = [],
        history: DrawingHistorySnapshot = DrawingHistorySnapshot()
    ) {
        self.sourceCanvasID = sourceCanvasID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.info = info
        self.drawings = drawings
        self.history = history
    }

    var name: String? {
        info.title
    }

    var notes: String {
        info.notes
    }
}

@MainActor
@Observable
final class DrawingCanvasSessionState {
    let canvasState = DrawingCanvasState()

    private(set) var wipCanvasesByRegion: [String: CanvasDraft] = [:]
    var loadedCanvasRegionID: String?
    var lastOpenedMapRegionKey: String?
    var currentCanvasSourceID: String?
    var currentCanvasInfo: CanvasInfo?

    var currentCanvasName: String? {
        get { currentCanvasInfo?.title }
        set {
            currentCanvasInfo = normalizeCanvasInfo(
                title: newValue,
                notes: currentCanvasInfo?.notes ?? ""
            )
        }
    }

    var currentCanvasNotes: String {
        get { currentCanvasInfo?.notes ?? "" }
        set {
            currentCanvasInfo = normalizeCanvasInfo(
                title: currentCanvasInfo?.title,
                notes: newValue
            )
        }
    }

    func draft(forRegionID regionID: String) -> CanvasDraft? {
        wipCanvasesByRegion[regionID]
    }

    func setDraft(_ draft: CanvasDraft, forRegionID regionID: String) {
        let normalizedRegionID = regionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedRegionID.isEmpty else {
            return
        }
        wipCanvasesByRegion[normalizedRegionID] = draft
    }

    func removeDraft(forRegionID regionID: String) {
        wipCanvasesByRegion.removeValue(forKey: regionID)
    }

    func cacheCurrentDraft(regionID: String? = nil) {
        guard let resolvedRegionID = (regionID ?? loadedCanvasRegionID)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !resolvedRegionID.isEmpty else {
            return
        }
        wipCanvasesByRegion[resolvedRegionID] = snapshotCurrentDraft()
    }

    func snapshotCurrentDraft(
        sourceCanvasID: String? = nil,
        name: String? = nil,
        notes: String? = nil
    ) -> CanvasDraft {
        CanvasDraft(
            sourceCanvasID: sourceCanvasID ?? currentCanvasSourceID,
            info: normalizeCanvasInfo(
                title: name ?? currentCanvasName,
                notes: notes ?? currentCanvasNotes
            ) ?? CanvasInfo(),
            drawings: canvasState.snapshotDrawings(),
            history: canvasState.snapshotHistory()
        )
    }

    func loadDraftForRegion(_ regionID: String) {
        let draft = wipCanvasesByRegion[regionID] ?? CanvasDraft()
        canvasState.loadCanvas(
            savedDrawings: draft.drawings,
            historySnapshot: draft.history
        )
        currentCanvasSourceID = draft.sourceCanvasID
        currentCanvasInfo = draft.info.isEmpty ? nil : draft.info
    }

    func clearActiveCanvas(resetHistory: Bool = true) {
        canvasState.clear(resetHistory: resetHistory)
        currentCanvasSourceID = nil
        currentCanvasInfo = nil
    }

    private func normalizeCanvasInfo(title: String?, notes: String) -> CanvasInfo? {
        let info = CanvasInfo(
            title: title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            notes: notes
        )
        return info.isEmpty ? nil : info
    }
}

func resolveCanvasRegionID(
    selectedTarget: SelectedMapTarget?,
    offlineMetadata: OfflineRegionMetadata? = nil,
    onlineRegionID: String? = nil
) -> String? {
    switch selectedTarget {
    case .online:
        return onlineRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? selectedTarget?.canonicalRegionID
    case .offline:
        return offlineMetadata?.sourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? selectedTarget?.canonicalRegionID
    case nil:
        return onlineRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? offlineMetadata?.sourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
