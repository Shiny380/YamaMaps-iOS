import Foundation

struct OfflineRegionSelectionGesturePolicy: Equatable, Sendable {
    func shouldBeginSelectionGesture(selectionIsEmpty: Bool) -> Bool {
        selectionIsEmpty
    }

    func resolveTouchEnd(
        isDelegatingToMap: Bool,
        remainingTouchCount: Int
    ) -> OfflineRegionGestureTouchEndResolution {
        if isDelegatingToMap, remainingTouchCount > 0 {
            return OfflineRegionGestureTouchEndResolution(
                gestureEvent: .multiTouchPointerEnded,
                recognizerTransition: .changed
            )
        }

        return OfflineRegionGestureTouchEndResolution(
            gestureEvent: .touchEnded,
            recognizerTransition: .ended
        )
    }
}

enum OfflineRegionGestureRecognizerTransition: Equatable, Sendable {
    case changed
    case ended
}

struct OfflineRegionGestureTouchEndResolution: Equatable, Sendable {
    let gestureEvent: OfflineRegionGestureEvent
    let recognizerTransition: OfflineRegionGestureRecognizerTransition
}

struct OfflineRegionGestureArbitrationState: Equatable, Sendable {
    var isDelegatingToMap = false
    var ignoreSingleFingerUntilTouchEnd = false
    var pendingOrigin: OfflineSelectionVertex?

    mutating func reset() {
        isDelegatingToMap = false
        ignoreSingleFingerUntilTouchEnd = false
        pendingOrigin = nil
    }
}

enum OfflineRegionSelectionCommand: Equatable, Sendable {
    case setRectangle(firstCorner: OfflineSelectionVertex, secondCorner: OfflineSelectionVertex)
    case clear
}

enum OfflineRegionMapGestureCommand: Equatable, Sendable {
    case syntheticDown
    case forwardCurrentEvent
    case cancel
}

struct OfflineRegionGestureArbitrationResult: Equatable, Sendable {
    var selectionCommand: OfflineRegionSelectionCommand?
    var mapCommands: [OfflineRegionMapGestureCommand]

    init(
        selectionCommand: OfflineRegionSelectionCommand? = nil,
        mapCommands: [OfflineRegionMapGestureCommand] = []
    ) {
        self.selectionCommand = selectionCommand
        self.mapCommands = mapCommands
    }
}

enum OfflineRegionGestureEvent: Equatable, Sendable {
    case touchBegan(OfflineSelectionVertex)
    case touchMoved(OfflineSelectionVertex, hasExceededSlop: Bool)
    case secondFingerBegan
    case multiTouchPointerEnded
    case touchEnded
    case cancelled
}

func reduceOfflineRegionGestureEvent(
    _ event: OfflineRegionGestureEvent,
    state: inout OfflineRegionGestureArbitrationState,
    selectionIsEmpty: Bool
) -> OfflineRegionGestureArbitrationResult {
    let shouldHandleOverlay = state.pendingOrigin != nil || selectionIsEmpty
    if !shouldHandleOverlay {
        state.reset()
        return OfflineRegionGestureArbitrationResult()
    }

    switch event {
    case let .touchBegan(point):
        state.reset()
        state.pendingOrigin = point
        return OfflineRegionGestureArbitrationResult()

    case let .touchMoved(point, hasExceededSlop):
        if state.isDelegatingToMap {
            return OfflineRegionGestureArbitrationResult(mapCommands: [.forwardCurrentEvent])
        }
        guard !state.ignoreSingleFingerUntilTouchEnd,
              hasExceededSlop,
              let pendingOrigin = state.pendingOrigin else {
            return OfflineRegionGestureArbitrationResult()
        }
        return OfflineRegionGestureArbitrationResult(
            selectionCommand: .setRectangle(firstCorner: pendingOrigin, secondCorner: point)
        )

    case .secondFingerBegan:
        var commands: [OfflineRegionMapGestureCommand] = []
        if !state.isDelegatingToMap {
            commands.append(.syntheticDown)
            state.isDelegatingToMap = true
        }
        commands.append(.forwardCurrentEvent)
        return OfflineRegionGestureArbitrationResult(
            selectionCommand: .clear,
            mapCommands: commands
        )

    case .multiTouchPointerEnded:
        guard state.isDelegatingToMap else {
            state.pendingOrigin = nil
            state.ignoreSingleFingerUntilTouchEnd = true
            return OfflineRegionGestureArbitrationResult()
        }
        state.isDelegatingToMap = false
        state.pendingOrigin = nil
        state.ignoreSingleFingerUntilTouchEnd = true
        return OfflineRegionGestureArbitrationResult(mapCommands: [.forwardCurrentEvent, .cancel])

    case .touchEnded:
        let commands: [OfflineRegionMapGestureCommand] = state.isDelegatingToMap ? [.forwardCurrentEvent] : []
        state.reset()
        return OfflineRegionGestureArbitrationResult(mapCommands: commands)

    case .cancelled:
        let commands: [OfflineRegionMapGestureCommand] = state.isDelegatingToMap ? [.cancel] : []
        state.reset()
        return OfflineRegionGestureArbitrationResult(mapCommands: commands)
    }
}
