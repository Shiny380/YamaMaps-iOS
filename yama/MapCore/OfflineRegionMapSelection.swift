import SwiftUI
#if canImport(MapLibre)
import CoreLocation
@preconcurrency import MapLibre

@MainActor
final class OfflineRegionMapBridge {
    weak var mapView: MLNMapView?
    private weak var gestureRecognizer: OfflineRegionSelectionGestureRecognizer?

    func attach(mapView: MLNMapView) {
        self.mapView = mapView
    }

    func updateSelectionMode(
        isEnabled: Bool,
        selection: Binding<OfflineRegionSelectionDraft>
    ) {
        guard let mapView else {
            return
        }

        mapView.isScrollEnabled = !isEnabled

        if gestureRecognizer == nil {
            let recognizer = OfflineRegionSelectionGestureRecognizer()
            recognizer.bridge = self
            mapView.addGestureRecognizer(recognizer)
            gestureRecognizer = recognizer
        }

        gestureRecognizer?.selection = selection
        gestureRecognizer?.isEnabled = isEnabled
    }

    func coordinate(for point: CGPoint) -> OfflineSelectionVertex? {
        guard let mapView else {
            return nil
        }

        let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            return nil
        }

        return OfflineSelectionVertex(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    func point(for vertex: OfflineSelectionVertex) -> CGPoint? {
        guard let mapView else {
            return nil
        }

        let coordinate = CLLocationCoordinate2D(latitude: vertex.latitude, longitude: vertex.longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            return nil
        }

        return mapView.convert(coordinate, toPointTo: mapView)
    }

    func estimateFirstTileZoom(for bounds: RegionBounds, padding: CGFloat = 64) -> Double {
        guard let mapView else {
            return 1.0
        }

        let previousCenter = mapView.centerCoordinate
        let previousZoom = mapView.zoomLevel
        let previousDirection = mapView.direction
        let previousPitch = mapView.camera.pitch

        defer {
            mapView.setCenter(
                previousCenter,
                zoomLevel: previousZoom,
                direction: previousDirection,
                animated: false,
                completionHandler: nil
            )
            let restoredCamera = (mapView.camera.copy() as? MLNMapCamera) ?? MLNMapCamera()
            restoredCamera.pitch = previousPitch
            mapView.camera = restoredCamera
        }

        mapView.setVisibleCoordinateBounds(
            bounds.mapLibreCoordinateBounds,
            edgePadding: UIEdgeInsets(top: padding, left: padding, bottom: padding, right: padding),
            animated: false,
            completionHandler: nil
        )
        return mapView.zoomLevel
    }
}

private final class OfflineRegionSelectionGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var bridge: OfflineRegionMapBridge?
    var selection: Binding<OfflineRegionSelectionDraft> = .constant(OfflineRegionSelectionDraft())

    private var arbitrationState = OfflineRegionGestureArbitrationState()
    private var pendingScreenOrigin: CGPoint?
    private let touchSlop: CGFloat = 8

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delegate = self
    }

    override func reset() {
        super.reset()
        arbitrationState = OfflineRegionGestureArbitrationState()
        pendingScreenOrigin = nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isEnabled,
              let bridge,
              let touch = touches.first,
              let view else {
            state = .failed
            return
        }

        let touchCount = event.allTouches?.count ?? touches.count
        if touchCount >= 2 {
            applySelectionCommand(.clear)
            state = .cancelled
            return
        }

        let point = touch.location(in: view)
        pendingScreenOrigin = point
        guard let vertex = bridge.coordinate(for: point) else {
            state = .failed
            return
        }

        _ = reduceOfflineRegionGestureEvent(
            .touchBegan(vertex),
            state: &arbitrationState,
            selectionIsEmpty: selection.wrappedValue.isEmpty
        )
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isEnabled,
              let bridge,
              let touch = touches.first,
              let view else {
            return
        }

        let touchCount = event.allTouches?.count ?? touches.count
        if touchCount >= 2 {
            let result = reduceOfflineRegionGestureEvent(
                .secondFingerBegan,
                state: &arbitrationState,
                selectionIsEmpty: selection.wrappedValue.isEmpty
            )
            applySelectionCommand(result.selectionCommand)
            state = .cancelled
            return
        }

        let point = touch.location(in: view)
        guard let pendingScreenOrigin,
              let vertex = bridge.coordinate(for: point) else {
            return
        }

        let hasExceededSlop = hypot(point.x - pendingScreenOrigin.x, point.y - pendingScreenOrigin.y) > touchSlop
        let result = reduceOfflineRegionGestureEvent(
            .touchMoved(vertex, hasExceededSlop: hasExceededSlop),
            state: &arbitrationState,
            selectionIsEmpty: selection.wrappedValue.isEmpty
        )
        applySelectionCommand(result.selectionCommand)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        let result = reduceOfflineRegionGestureEvent(
            .touchEnded,
            state: &arbitrationState,
            selectionIsEmpty: selection.wrappedValue.isEmpty
        )
        applySelectionCommand(result.selectionCommand)
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        let result = reduceOfflineRegionGestureEvent(
            .cancelled,
            state: &arbitrationState,
            selectionIsEmpty: selection.wrappedValue.isEmpty
        )
        applySelectionCommand(result.selectionCommand)
        state = .cancelled
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    private func applySelectionCommand(_ command: OfflineRegionSelectionCommand?) {
        guard let command else {
            return
        }

        switch command {
        case let .setRectangle(firstCorner, secondCorner):
            var draft = selection.wrappedValue
            draft.setRectangleFromCorners(firstCorner: firstCorner, secondCorner: secondCorner)
            selection.wrappedValue = draft
        case .clear:
            var draft = selection.wrappedValue
            draft.clear()
            selection.wrappedValue = draft
        }
    }
}

struct OfflineRegionMapSelectionOverlay: View {
    let bridge: OfflineRegionMapBridge
    @Binding var selection: OfflineRegionSelectionDraft
    let color: Color
    let camera: SavedMapCamera

    var body: some View {
        GeometryReader { _ in
            ZStack {
                if let points = projectedRectanglePoints, points.count == 4 {
                    Path { path in
                        path.addLines(points)
                        path.closeSubpath()
                    }
                    .fill(color.opacity(0.2))

                    Path { path in
                        path.addLines(points)
                        path.closeSubpath()
                    }
                    .stroke(color, lineWidth: 2)
                }

                if let rectangle = selection.rectangle {
                    ForEach(OfflineSelectionRectangleCorner.allCases, id: \.self) { corner in
                        if let point = bridge.point(for: rectangle.point(for: corner)) {
                            Circle()
                                .fill(color)
                                .frame(width: 20, height: 20)
                                .position(point)
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            guard let vertex = bridge.coordinate(for: value.location) else {
                                                return
                                            }
                                            selection.updateRectangleCorner(corner: corner, newCorner: vertex)
                                        }
                                )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .id("\(camera.latitude)-\(camera.longitude)-\(camera.zoom)-\(camera.bearing)-\(camera.pitch)")
    }

    private var projectedRectanglePoints: [CGPoint]? {
        let points = selection.rectangleVertices.compactMap(bridge.point(for:))
        return points.count == selection.rectangleVertices.count ? points : nil
    }
}

private extension RegionBounds {
    var mapLibreCoordinateBounds: MLNCoordinateBounds {
        MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: south, longitude: west),
            ne: CLLocationCoordinate2D(latitude: north, longitude: east)
        )
    }
}

#else

@MainActor
final class OfflineRegionMapBridge {
    func attach(mapView _: AnyObject) {}
    func updateSelectionMode(isEnabled _: Bool, selection _: Binding<OfflineRegionSelectionDraft>) {}
    func coordinate(for _: CGPoint) -> OfflineSelectionVertex? { nil }
    func point(for _: OfflineSelectionVertex) -> CGPoint? { nil }
    func estimateFirstTileZoom(for _: RegionBounds, padding _: CGFloat = 64) -> Double { 1.0 }
}

struct OfflineRegionMapSelectionOverlay: View {
    let bridge: OfflineRegionMapBridge
    @Binding var selection: OfflineRegionSelectionDraft
    let color: Color
    let camera: SavedMapCamera

    var body: some View {
        EmptyView()
    }
}

#endif
