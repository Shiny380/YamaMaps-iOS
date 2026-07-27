import Foundation
import Observation

enum CanvasDraftBaselineKind: String, Equatable, Sendable, Codable {
    case empty
    case saved
    case published
}

struct CanvasDraftBaseline: Equatable, Sendable, Codable {
    let kind: CanvasDraftBaselineKind
    let canvasID: String?
    let info: CanvasInfo
    let drawings: [MapDrawing]

    init(
        kind: CanvasDraftBaselineKind,
        canvasID: String? = nil,
        info: CanvasInfo = CanvasInfo(),
        drawings: [MapDrawing] = []
    ) {
        self.kind = kind
        self.canvasID = canvasID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.info = info
        self.drawings = drawings
    }

    static func fromSavedCanvas(_ savedCanvas: SavedCanvas) -> CanvasDraftBaseline {
        CanvasDraftBaseline(
            kind: .saved,
            canvasID: savedCanvas.id,
            info: savedCanvas.info,
            drawings: savedCanvas.drawings
        )
    }

    static func fromPublishedCanvas(info: CanvasInfo, drawings: [MapDrawing]) -> CanvasDraftBaseline {
        CanvasDraftBaseline(
            kind: .published,
            info: info,
            drawings: drawings
        )
    }

    static let empty = CanvasDraftBaseline(kind: .empty)
}

struct CanvasDraft: Equatable, Sendable, Codable {
    let sourceCanvasID: String?
    let info: CanvasInfo
    let drawings: [MapDrawing]
    let history: DrawingHistorySnapshot
    let baseline: CanvasDraftBaseline

    init(
        sourceCanvasID: String? = nil,
        info: CanvasInfo = CanvasInfo(),
        drawings: [MapDrawing] = [],
        history: DrawingHistorySnapshot = DrawingHistorySnapshot(),
        baseline: CanvasDraftBaseline = .empty
    ) {
        self.sourceCanvasID = sourceCanvasID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.info = info
        self.drawings = drawings
        self.history = history
        self.baseline = baseline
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
    var currentCanvasBaseline: CanvasDraftBaseline = .empty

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
        notes: String? = nil,
        baseline: CanvasDraftBaseline? = nil
    ) -> CanvasDraft {
        CanvasDraft(
            sourceCanvasID: sourceCanvasID ?? currentCanvasSourceID,
            info: normalizeCanvasInfo(
                title: name ?? currentCanvasName,
                notes: notes ?? currentCanvasNotes
            ) ?? CanvasInfo(),
            drawings: canvasState.snapshotDrawings(),
            history: canvasState.snapshotHistory(),
            baseline: baseline ?? currentCanvasBaseline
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
        currentCanvasBaseline = draft.baseline
    }

    func clearActiveCanvas(resetHistory: Bool = true) {
        canvasState.clear(resetHistory: resetHistory)
        currentCanvasSourceID = nil
        currentCanvasInfo = nil
        currentCanvasBaseline = .empty
    }

    func replaceCanvasSourceID(oldCanvasID: String, newCanvasID: String) {
        guard !oldCanvasID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !newCanvasID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              oldCanvasID != newCanvasID else {
            return
        }

        if currentCanvasSourceID == oldCanvasID {
            currentCanvasSourceID = newCanvasID
            currentCanvasBaseline = replaceBaselineCanvasID(
                currentCanvasBaseline,
                oldCanvasID: oldCanvasID,
                newCanvasID: newCanvasID
            )
        }

        wipCanvasesByRegion = wipCanvasesByRegion.mapValues { draft in
            guard draft.sourceCanvasID == oldCanvasID else {
                return draft
            }
            return CanvasDraft(
                sourceCanvasID: newCanvasID,
                info: draft.info,
                drawings: draft.drawings,
                history: draft.history,
                baseline: replaceBaselineCanvasID(
                    draft.baseline,
                    oldCanvasID: oldCanvasID,
                    newCanvasID: newCanvasID
                )
            )
        }
    }

    private func replaceBaselineCanvasID(
        _ baseline: CanvasDraftBaseline,
        oldCanvasID: String,
        newCanvasID: String
    ) -> CanvasDraftBaseline {
        guard baseline.kind == .saved,
              baseline.canvasID == oldCanvasID else {
            return baseline
        }
        return CanvasDraftBaseline(
            kind: .saved,
            canvasID: newCanvasID,
            info: baseline.info,
            drawings: baseline.drawings
        )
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
