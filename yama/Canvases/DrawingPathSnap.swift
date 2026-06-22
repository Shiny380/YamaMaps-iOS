import Foundation

struct RenderedLayerInfo: Equatable, Sendable {
    let layerID: String
    let typeName: String
    let visibility: String?
    let sourceID: String?
    let sourceLayerID: String?
}

enum TapAddPathAction: Equatable, Sendable {
    case appendRaw(GeoPoint)
    case appendSnapped(points: [GeoPoint], anchor: PathSnapAnchor)
    case noOp
}

enum PathSnapFailureReason: Equatable, Sendable {
    case noCandidate
    case tooFar
    case zeroLengthContinuation
}

enum PathSnapResult: Equatable, Sendable {
    case snapped(anchor: PathSnapAnchor, appendPoints: [GeoPoint])
    case notSnapped(PathSnapFailureReason)
}

enum DrawingPathSnap {
    static let continuationSnapSeedToleranceMeters = 1.0

    static func resolveTapAddPathAction(
        selectedTool: DrawingToolMode,
        isPathSnapEnabled: Bool,
        rawPoint: GeoPoint,
        screenPoint: ScreenPoint,
        previousAnchor: PathSnapAnchor?,
        snapLayerIDs: Set<String>,
        snapper: (_ rawPoint: GeoPoint, _ screenPoint: ScreenPoint, _ previousAnchor: PathSnapAnchor?, _ snapLayerIDs: Set<String>) -> PathSnapResult
    ) -> TapAddPathAction {
        guard supportsTapPathSnap(selectedTool), isPathSnapEnabled, !snapLayerIDs.isEmpty else {
            return .appendRaw(rawPoint)
        }

        switch snapper(rawPoint, screenPoint, previousAnchor, snapLayerIDs) {
        case let .snapped(anchor, appendPoints):
            return .appendSnapped(points: appendPoints, anchor: anchor)
        case let .notSnapped(reason):
            switch reason {
            case .noCandidate, .tooFar:
                return .appendRaw(rawPoint)
            case .zeroLengthContinuation:
                return .noOp
            }
        }
    }

    static func supportsTapPathSnap(_ selectedTool: DrawingToolMode) -> Bool {
        selectedTool == .line || selectedTool == .polygon
    }

    static func resolveVisibleRenderedLineLayerIDs(
        layerGroups: [String: LayerGroup],
        layerInfoResolver: (String) -> RenderedLayerInfo?
    ) -> Set<String> {
        var visibleLayerIDs = Set<String>()
        for group in layerGroups.values where group.visible {
            for layer in group.layers {
                guard let layerInfo = layerInfoResolver(layer.id), isVisibleLineLayer(layerInfo) else {
                    continue
                }
                visibleLayerIDs.insert(layer.id)
            }
        }
        return visibleLayerIDs
    }

    static func seedContinuationPathSnapAnchor(
        tailPoint: GeoPoint,
        screenProjector: (GeoPoint) -> ScreenPoint?,
        snapLayerIDs: Set<String>,
        snapper: (_ rawPoint: GeoPoint, _ screenPoint: ScreenPoint, _ previousAnchor: PathSnapAnchor?, _ snapLayerIDs: Set<String>) -> PathSnapResult
    ) -> PathSnapAnchor? {
        guard !snapLayerIDs.isEmpty,
              let projected = screenProjector(tailPoint) else {
            return nil
        }

        guard case let .snapped(anchor, _) = snapper(tailPoint, projected, nil, snapLayerIDs),
              segmentDistanceMeters(tailPoint, anchor.snappedPoint) <= continuationSnapSeedToleranceMeters else {
            return nil
        }
        return anchor
    }

    static func shouldShowPathSnapToggle(
        selectedTool: DrawingToolMode,
        canCancelActiveShape: Bool,
        canCompleteActiveShape: Bool
    ) -> Bool {
        supportsTapPathSnap(selectedTool) || canCancelActiveShape || canCompleteActiveShape
    }

    static func isPathSnapToggleEnabled(selectedTool: DrawingToolMode) -> Bool {
        supportsTapPathSnap(selectedTool)
    }

    private static func isVisibleLineLayer(_ layerInfo: RenderedLayerInfo) -> Bool {
        layerInfo.typeName == "LineLayer" &&
            layerInfo.visibility?.caseInsensitiveCompare("none") != .orderedSame &&
            !isContourLayer(layerInfo)
    }

    private static func isContourLayer(_ layerInfo: RenderedLayerInfo) -> Bool {
        containsContourToken(layerInfo.layerID) ||
            containsContourToken(layerInfo.sourceID) ||
            containsContourToken(layerInfo.sourceLayerID)
    }

    private static func containsContourToken(_ value: String?) -> Bool {
        value?.localizedCaseInsensitiveContains("contour") == true
    }
}
