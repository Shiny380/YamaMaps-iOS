import Foundation
import Testing
@testable import yama

@MainActor
struct OfflineRegionGestureArbitrationTests {
    @Test func selectionGestureDoesNotStartWhenRectangleAlreadyExists() {
        let policy = OfflineRegionSelectionGesturePolicy()

        #expect(policy.shouldBeginSelectionGesture(selectionIsEmpty: true))
        #expect(!policy.shouldBeginSelectionGesture(selectionIsEmpty: false))
    }

    @Test func multiTouchPointerEndResolvesToChangedStateUntilFinalLift() {
        let policy = OfflineRegionSelectionGesturePolicy()
        let multiTouchResolution = policy.resolveTouchEnd(
            isDelegatingToMap: true,
            remainingTouchCount: 1
        )
        let finalLiftResolution = policy.resolveTouchEnd(
            isDelegatingToMap: false,
            remainingTouchCount: 0
        )

        #expect(multiTouchResolution == OfflineRegionGestureTouchEndResolution(
            gestureEvent: .multiTouchPointerEnded,
            recognizerTransition: .changed
        ))
        #expect(finalLiftResolution == OfflineRegionGestureTouchEndResolution(
            gestureEvent: .touchEnded,
            recognizerTransition: .ended
        ))
    }

    @Test func singleFingerDragCreatesRectangleAfterTouchSlop() {
        var state = OfflineRegionGestureArbitrationState()

        _ = reduceOfflineRegionGestureEvent(
            .touchBegan(OfflineSelectionVertex(latitude: 0, longitude: 0)),
            state: &state,
            selectionIsEmpty: true
        )
        let result = reduceOfflineRegionGestureEvent(
            .touchMoved(OfflineSelectionVertex(latitude: 2, longitude: 3), hasExceededSlop: true),
            state: &state,
            selectionIsEmpty: true
        )

        #expect(result.selectionCommand == .setRectangle(
            firstCorner: OfflineSelectionVertex(latitude: 0, longitude: 0),
            secondCorner: OfflineSelectionVertex(latitude: 2, longitude: 3)
        ))
        #expect(result.mapCommands.isEmpty)
    }

    @Test func secondFingerClearsSelectionAndHandsBackToMap() {
        var state = OfflineRegionGestureArbitrationState(
            isDelegatingToMap: false,
            ignoreSingleFingerUntilTouchEnd: false,
            pendingOrigin: OfflineSelectionVertex(latitude: 0, longitude: 0)
        )

        let startDelegation = reduceOfflineRegionGestureEvent(
            .secondFingerBegan,
            state: &state,
            selectionIsEmpty: true
        )
        let endDelegation = reduceOfflineRegionGestureEvent(
            .multiTouchPointerEnded,
            state: &state,
            selectionIsEmpty: true
        )

        #expect(startDelegation.selectionCommand == .clear)
        #expect(startDelegation.mapCommands == [.syntheticDown, .forwardCurrentEvent])
        #expect(endDelegation.mapCommands == [.forwardCurrentEvent, .cancel])
        #expect(!state.isDelegatingToMap)
        #expect(state.ignoreSingleFingerUntilTouchEnd)
        #expect(state.pendingOrigin == nil)
    }

    @Test func singleFingerMoveIsIgnoredUntilTouchEndsAfterMultiTouch() {
        var state = OfflineRegionGestureArbitrationState(
            isDelegatingToMap: false,
            ignoreSingleFingerUntilTouchEnd: true,
            pendingOrigin: nil
        )

        let ignoredMove = reduceOfflineRegionGestureEvent(
            .touchMoved(OfflineSelectionVertex(latitude: 2, longitude: 3), hasExceededSlop: true),
            state: &state,
            selectionIsEmpty: true
        )
        let ended = reduceOfflineRegionGestureEvent(
            .touchEnded,
            state: &state,
            selectionIsEmpty: true
        )

        #expect(ignoredMove.selectionCommand == nil)
        #expect(ignoredMove.mapCommands.isEmpty)
        #expect(ended.mapCommands.isEmpty)
        #expect(state == OfflineRegionGestureArbitrationState())
    }

    @Test func existingSelectionBypassesOverlayHandling() {
        var state = OfflineRegionGestureArbitrationState(
            isDelegatingToMap: true,
            ignoreSingleFingerUntilTouchEnd: false,
            pendingOrigin: nil
        )

        let result = reduceOfflineRegionGestureEvent(
            .touchMoved(OfflineSelectionVertex(latitude: 2, longitude: 3), hasExceededSlop: true),
            state: &state,
            selectionIsEmpty: false
        )

        #expect(result.selectionCommand == nil)
        #expect(result.mapCommands.isEmpty)
        #expect(state == OfflineRegionGestureArbitrationState())
    }
}
