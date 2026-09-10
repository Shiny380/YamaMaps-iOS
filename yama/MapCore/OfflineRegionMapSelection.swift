import SwiftUI
#if canImport(MapLibre)
import CoreLocation
@preconcurrency import MapLibre

@MainActor
final class OfflineRegionMapBridge {
    weak var mapView: MLNMapView?
    private weak var gestureRecognizer: OfflineRegionSelectionGestureRecognizer?
    private var previousScrollEnabled = true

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

        if gestureRecognizer == nil {
            let recognizer = OfflineRegionSelectionGestureRecognizer()
            recognizer.bridge = self
            recognizer.mapGestureCommandHandler = InlineMapGestureCommandHandler()
            mapView.addGestureRecognizer(recognizer)
            gestureRecognizer = recognizer
        }

        gestureRecognizer?.selection = selection
        gestureRecognizer?.isEnabled = isEnabled
        if !isEnabled {
            setSingleFingerMapPanEnabled(true)
        }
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

    func setSingleFingerMapPanEnabled(_ isEnabled: Bool) {
        guard let mapView else {
            return
        }

        if isEnabled {
            mapView.isScrollEnabled = previousScrollEnabled
        } else {
            previousScrollEnabled = mapView.isScrollEnabled
            mapView.isScrollEnabled = false
        }
    }

    func estimateFirstTileZoom(for bounds: RegionBounds) -> Double {
        estimateFirstTileZoom(for: bounds, padding: mapCameraPaddingPoints)
    }

    func estimateFirstTileZoom(for bounds: RegionBounds, padding: CGFloat) -> Double {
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

private protocol OfflineRegionMapGestureCommandHandling: AnyObject {
    func handle(_ commands: [OfflineRegionMapGestureCommand])
}

private final class InlineMapGestureCommandHandler: OfflineRegionMapGestureCommandHandling {
    func handle(_ commands: [OfflineRegionMapGestureCommand]) {
        guard !commands.isEmpty else {
            return
        }

        // Android overlay must replay raw events into map because overlay owns touch stream.
        // iOS selection recognizer attaches directly to MLNMapView and allows simultaneous
        // recognition, so MapLibre gesture recognizers already receive same touches.
        // Keep explicit command sink so platform-specific forwarding can be added later
        // without mixing policy into recognizer logic.
    }
}

private final class OfflineRegionSelectionGestureRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var bridge: OfflineRegionMapBridge?
    var selection: Binding<OfflineRegionSelectionDraft> = .constant(OfflineRegionSelectionDraft())

    private var arbitrationState = OfflineRegionGestureArbitrationState()
    private var pendingScreenOrigin: CGPoint?
    private let touchSlop: CGFloat = 8
    private let gesturePolicy = OfflineRegionSelectionGesturePolicy()
    var mapGestureCommandHandler: (any OfflineRegionMapGestureCommandHandling)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delegate = self
    }

    override func reset() {
        super.reset()
        bridge?.setSingleFingerMapPanEnabled(true)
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

        guard gesturePolicy.shouldBeginSelectionGesture(selectionIsEmpty: selection.wrappedValue.isEmpty) else {
            bridge.setSingleFingerMapPanEnabled(true)
            state = .failed
            return
        }

        if touchCount(for: event, fallback: touches.count) >= 2 {
            handleGestureResult(
                reduceOfflineRegionGestureEvent(
                    .secondFingerBegan,
                    state: &arbitrationState,
                    selectionIsEmpty: selection.wrappedValue.isEmpty
                ),
                stateOnChange: .changed
            )
            return
        }

        bridge.setSingleFingerMapPanEnabled(false)

        let point = touch.location(in: view)
        pendingScreenOrigin = point
        guard let vertex = bridge.coordinate(for: point) else {
            state = .failed
            return
        }

        handleGestureResult(
            reduceOfflineRegionGestureEvent(
                .touchBegan(vertex),
                state: &arbitrationState,
                selectionIsEmpty: selection.wrappedValue.isEmpty
            ),
            stateOnChange: .began
        )
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isEnabled,
              let bridge,
              let touch = touches.first,
              let view else {
            return
        }

        if touchCount(for: event, fallback: touches.count) >= 2 {
            handleGestureResult(
                reduceOfflineRegionGestureEvent(
                    .secondFingerBegan,
                    state: &arbitrationState,
                    selectionIsEmpty: selection.wrappedValue.isEmpty
                ),
                stateOnChange: .changed
            )
            return
        }

        let point = touch.location(in: view)
        guard let pendingScreenOrigin,
              let vertex = bridge.coordinate(for: point) else {
            return
        }

        let hasExceededSlop = hypot(point.x - pendingScreenOrigin.x, point.y - pendingScreenOrigin.y) > touchSlop
        handleGestureResult(
            reduceOfflineRegionGestureEvent(
                .touchMoved(vertex, hasExceededSlop: hasExceededSlop),
                state: &arbitrationState,
                selectionIsEmpty: selection.wrappedValue.isEmpty
            ),
            stateOnChange: .changed
        )
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        let resolution = gesturePolicy.resolveTouchEnd(
            isDelegatingToMap: arbitrationState.isDelegatingToMap,
            remainingTouchCount: remainingTouchCount(after: event)
        )
        handleGestureResult(
            reduceOfflineRegionGestureEvent(
                resolution.gestureEvent,
                state: &arbitrationState,
                selectionIsEmpty: selection.wrappedValue.isEmpty
            ),
            stateOnChange: recognizerState(for: resolution.recognizerTransition)
        )
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        handleGestureResult(
            reduceOfflineRegionGestureEvent(
                .cancelled,
                state: &arbitrationState,
                selectionIsEmpty: selection.wrappedValue.isEmpty
            ),
            stateOnChange: .cancelled
        )
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    private func handleGestureResult(
        _ result: OfflineRegionGestureArbitrationResult,
        stateOnChange: UIGestureRecognizer.State
    ) {
        applySelectionCommand(result.selectionCommand)
        if result.mapCommands.isEmpty {
            if arbitrationState.isDelegatingToMap {
                bridge?.setSingleFingerMapPanEnabled(true)
            }
        } else if result.mapCommands.contains(where: { command in
            switch command {
            case .syntheticDown, .forwardCurrentEvent, .cancel:
                return true
            }
        }) {
            bridge?.setSingleFingerMapPanEnabled(true)
        }
        mapGestureCommandHandler?.handle(result.mapCommands)
        state = stateOnChange
    }

    private func touchCount(for event: UIEvent?, fallback: Int) -> Int {
        event?.allTouches?.count ?? fallback
    }

    private func remainingTouchCount(after event: UIEvent?) -> Int {
        event?.allTouches?.reduce(into: 0) { count, touch in
            switch touch.phase {
            case .ended, .cancelled:
                break
            default:
                count += 1
            }
        } ?? 0
    }

    private func recognizerState(
        for transition: OfflineRegionGestureRecognizerTransition
    ) -> UIGestureRecognizer.State {
        switch transition {
        case .changed:
            return .changed
        case .ended:
            return .ended
        }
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
    func estimateFirstTileZoom(for bounds: RegionBounds) -> Double {
        estimateFirstTileZoom(for: bounds, padding: mapCameraPaddingPoints)
    }

    func estimateFirstTileZoom(for _: RegionBounds, padding _: CGFloat) -> Double { 1.0 }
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
