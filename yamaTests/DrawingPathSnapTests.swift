import Testing
@testable import yama

@MainActor
struct DrawingPathSnapTests {
    @Test func resolveTapAddPathActionAppendsSnappedChunksForLineAndPolygon() {
        let snappedAnchor = anchor(point(0, 2))
        let snapper: (GeoPoint, ScreenPoint, PathSnapAnchor?, Set<String>) -> PathSnapResult = { _, _, _, _ in
            .snapped(anchor: snappedAnchor, appendPoints: [point(0, 1), point(0, 2)])
        }

        let lineAction = DrawingPathSnap.resolveTapAddPathAction(
            selectedTool: .line,
            isPathSnapEnabled: true,
            rawPoint: point(4, 4),
            screenPoint: ScreenPoint(x: 10, y: 10),
            previousAnchor: anchor(point(0, 0)),
            snapLayerIDs: ["roads"],
            snapper: snapper
        )
        let polygonAction = DrawingPathSnap.resolveTapAddPathAction(
            selectedTool: .polygon,
            isPathSnapEnabled: true,
            rawPoint: point(4, 4),
            screenPoint: ScreenPoint(x: 10, y: 10),
            previousAnchor: anchor(point(0, 0)),
            snapLayerIDs: ["roads"],
            snapper: snapper
        )

        #expect(lineAction == .appendSnapped(points: [point(0, 1), point(0, 2)], anchor: snappedAnchor))
        #expect(polygonAction == .appendSnapped(points: [point(0, 1), point(0, 2)], anchor: snappedAnchor))
    }

    @Test func resolveTapAddPathActionFallsBackToRawAndNoOps() {
        let missAction = DrawingPathSnap.resolveTapAddPathAction(
            selectedTool: .line,
            isPathSnapEnabled: true,
            rawPoint: point(4, 4),
            screenPoint: ScreenPoint(x: 10, y: 10),
            previousAnchor: nil,
            snapLayerIDs: ["roads"],
            snapper: { _, _, _, _ in .notSnapped(.tooFar) }
        )
        let zeroLengthAction = DrawingPathSnap.resolveTapAddPathAction(
            selectedTool: .polygon,
            isPathSnapEnabled: true,
            rawPoint: point(4, 4),
            screenPoint: ScreenPoint(x: 10, y: 10),
            previousAnchor: anchor(point(0, 0)),
            snapLayerIDs: ["roads"],
            snapper: { _, _, _, _ in .notSnapped(.zeroLengthContinuation) }
        )

        #expect(missAction == .appendRaw(point(4, 4)))
        #expect(zeroLengthAction == .noOp)
    }

    @Test func resolveVisibleRenderedLineLayerIDsOnlyKeepsVisibleLineLayers() {
        let groups = [
            "visible": LayerGroup(
                id: "visible",
                label: "Visible",
                layers: [StyleLayer(id: "roads"), StyleLayer(id: "fills"), StyleLayer(id: "hidden-line")],
                visible: true
            ),
            "hidden": LayerGroup(
                id: "hidden",
                label: "Hidden",
                layers: [StyleLayer(id: "other-roads")],
                visible: false
            )
        ]

        let layerIDs = DrawingPathSnap.resolveVisibleRenderedLineLayerIDs(layerGroups: groups) { layerID in
            switch layerID {
            case "roads":
                RenderedLayerInfo(layerID: "roads", typeName: "LineLayer", visibility: "visible", sourceID: "roads-source", sourceLayerID: "roads-layer")
            case "fills":
                RenderedLayerInfo(layerID: "fills", typeName: "FillLayer", visibility: "visible", sourceID: "fills-source", sourceLayerID: "fills-layer")
            case "hidden-line":
                RenderedLayerInfo(layerID: "hidden-line", typeName: "LineLayer", visibility: "none", sourceID: "hidden-source", sourceLayerID: "hidden-layer")
            case "other-roads":
                RenderedLayerInfo(layerID: "other-roads", typeName: "LineLayer", visibility: "visible", sourceID: "other-source", sourceLayerID: "other-layer")
            default:
                nil
            }
        }

        #expect(layerIDs == ["roads"])
    }

    @Test func seedContinuationPathSnapAnchorAcceptsMatchingSnapAndRejectsMisses() {
        let tail = point(0, 1)
        let matchingAnchor = anchor(tail)

        let matching = DrawingPathSnap.seedContinuationPathSnapAnchor(
            tailPoint: tail,
            screenProjector: { _ in ScreenPoint(x: 40, y: 50) },
            snapLayerIDs: ["roads"],
            snapper: { _, _, _, _ in .snapped(anchor: matchingAnchor, appendPoints: [tail]) }
        )
        let mismatched = DrawingPathSnap.seedContinuationPathSnapAnchor(
            tailPoint: tail,
            screenProjector: { _ in ScreenPoint(x: 40, y: 50) },
            snapLayerIDs: ["roads"],
            snapper: { _, _, _, _ in .snapped(anchor: anchor(point(2, 2)), appendPoints: [point(2, 2)]) }
        )

        #expect(matching == matchingAnchor)
        #expect(mismatched == nil)
    }

    @Test func pathSnapToggleHelpersFollowActiveShapeRules() {
        #expect(DrawingPathSnap.shouldShowPathSnapToggle(selectedTool: .line, canCancelActiveShape: false, canCompleteActiveShape: false))
        #expect(DrawingPathSnap.shouldShowPathSnapToggle(selectedTool: .polygon, canCancelActiveShape: false, canCompleteActiveShape: false))
        #expect(!DrawingPathSnap.shouldShowPathSnapToggle(selectedTool: .rectangle, canCancelActiveShape: false, canCompleteActiveShape: false))
        #expect(DrawingPathSnap.isPathSnapToggleEnabled(selectedTool: .line))
        #expect(!DrawingPathSnap.isPathSnapToggleEnabled(selectedTool: .rectangle))
    }

    private func point(_ latitude: Double, _ longitude: Double) -> GeoPoint {
        GeoPoint(latitude: latitude, longitude: longitude)
    }

    private func anchor(_ snappedPoint: GeoPoint) -> PathSnapAnchor {
        PathSnapAnchor(
            featureReference: SnapFeatureReference(
                sourceID: "source",
                sourceLayerID: "layer",
                featureID: "feature",
                coordinateHash: nil,
                stableID: "source|layer|feature"
            ),
            layerID: "roads",
            sourceGeometry: [point(0, 0), snappedPoint],
            snappedPoint: snappedPoint,
            segmentIndex: 0,
            segmentT: 1,
            distanceAlongLineMeters: segmentDistanceMeters(point(0, 0), snappedPoint),
            tapDistancePixels: 4
        )
    }
}
