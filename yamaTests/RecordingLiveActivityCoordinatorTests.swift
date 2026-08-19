import Testing
@testable import yama

@MainActor
struct RecordingLiveActivityCoordinatorTests {
    @Test func reconciliationKeepsCurrentActivityAndEndsDuplicates() {
        let reconciliation = resolveRecordingActivityReconciliation(
            existingActivityIDs: ["old", "current", "duplicate"],
            currentActivityID: "current"
        )

        #expect(reconciliation.retainedActivityID == "current")
        #expect(reconciliation.staleActivityIDs == ["old", "duplicate"])
    }

    @Test func reconciliationUsesFirstActivityWhenCurrentIsStale() {
        let reconciliation = resolveRecordingActivityReconciliation(
            existingActivityIDs: ["first", "duplicate"],
            currentActivityID: "missing"
        )

        #expect(reconciliation.retainedActivityID == "first")
        #expect(reconciliation.staleActivityIDs == ["duplicate"])
    }

    @Test func reconciliationReusesSystemActivityWhenCoordinatorHasNone() {
        let reconciliation = resolveRecordingActivityReconciliation(
            existingActivityIDs: ["system-activity"],
            currentActivityID: nil
        )

        #expect(reconciliation.retainedActivityID == "system-activity")
        #expect(reconciliation.staleActivityIDs.isEmpty)
    }

    @Test func reconciliationHandlesNoActivities() {
        let reconciliation = resolveRecordingActivityReconciliation(
            existingActivityIDs: [],
            currentActivityID: "missing"
        )

        #expect(reconciliation.retainedActivityID == nil)
        #expect(reconciliation.staleActivityIDs.isEmpty)
    }

    @Test func disabledActivitiesActivateAndPublishFallback() async {
        var activationCount = 0
        var published: [RecordingNotificationModel] = []
        var deactivationCount = 0
        let coordinator = RecordingLiveActivityCoordinator(
            fallbackActivator: { activationCount += 1 },
            fallbackPublisher: { published.append($0) },
            fallbackDeactivator: { deactivationCount += 1 },
            activitiesEnabled: { false }
        )
        let state = RecordingPresentationState(
            status: .paused,
            message: "Recording paused",
            primaryAction: .resume,
            accumulatedRecordedMilliseconds: 3_000,
            activeRecordingStartedElapsedRealtimeMilliseconds: nil
        )

        await coordinator.publish(state)

        #expect(coordinator.mode == .notificationFallback)
        #expect(activationCount == 1)
        #expect(published.count == 1)
        #expect(published[0].contentText == "Recording paused")
        #expect(deactivationCount == 0)
    }

    @Test func disabledActivitiesWithoutNotificationPermissionUseNoPresentation() async {
        var activationCount = 0
        var published: [RecordingNotificationModel] = []
        let coordinator = RecordingLiveActivityCoordinator(
            fallbackActivator: { activationCount += 1 },
            fallbackPublisher: { published.append($0) },
            fallbackDeactivator: {},
            fallbackIsAvailable: { false },
            activitiesEnabled: { false }
        )

        await coordinator.publish(.init(
            status: .recording,
            message: "Recording",
            primaryAction: .pause,
            accumulatedRecordedMilliseconds: 0,
            activeRecordingStartedElapsedRealtimeMilliseconds: 1
        ))

        #expect(coordinator.mode == .none)
        #expect(activationCount == 0)
        #expect(published.isEmpty)
    }

    @Test func clearDeactivatesFallbackAndResetsMode() async {
        var deactivationCount = 0
        let coordinator = RecordingLiveActivityCoordinator(
            fallbackActivator: {},
            fallbackPublisher: { _ in },
            fallbackDeactivator: { deactivationCount += 1 },
            activitiesEnabled: { false }
        )

        await coordinator.clear()

        #expect(coordinator.mode == .none)
        #expect(deactivationCount == 1)
    }
}
