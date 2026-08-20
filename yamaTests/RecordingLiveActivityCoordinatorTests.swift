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
            activeRecordingStartedElapsedRealtimeMilliseconds: nil,
            routeTotals: .init(),
            hasRecordedPoints: false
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
            activeRecordingStartedElapsedRealtimeMilliseconds: 1,
            routeTotals: .init(),
            hasRecordedPoints: false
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

struct RouteRecordingActivityStatsUpdatePolicyTests {
    @Test func preservesStatsBelowIndependentThresholds() {
        let previous = contentState(distance: 100, ascent: 20, descent: 15, pace: 300_000)
        let next = contentState(distance: 124, ascent: 44, descent: 39, pace: 324_000)

        let resolved = RouteRecordingActivityStatsUpdatePolicy.contentState(
            next,
            preservingStatsFrom: previous
        )

        #expect(resolved.totalDistanceMeters == 100)
        #expect(resolved.totalAscentMeters == 20)
        #expect(resolved.totalDescentMeters == 15)
        #expect(resolved.averagePaceMillisecondsPerKilometer == 300_000)
    }

    @Test func updatesStatsAtIndependentThresholds() {
        let previous = contentState(distance: 100, ascent: 20, descent: 15, pace: 300_000)
        let next = contentState(distance: 125, ascent: 45, descent: 40, pace: 325_000)

        let resolved = RouteRecordingActivityStatsUpdatePolicy.contentState(
            next,
            preservingStatsFrom: previous
        )

        #expect(resolved.totalDistanceMeters == 125)
        #expect(resolved.totalAscentMeters == 45)
        #expect(resolved.totalDescentMeters == 40)
        #expect(resolved.averagePaceMillisecondsPerKilometer == 325_000)
    }

    @Test func statChangeRefreshesAllStatsAndKeepsLifecycleStateCurrent() {
        let previous = contentState(
            distance: 100,
            ascent: 20,
            descent: 15,
            pace: nil,
            message: "Recording in progress"
        )
        let next = contentState(
            distance: 124,
            ascent: 44,
            descent: 39,
            pace: 300_000,
            message: "GPS accuracy is poor; recording will continue"
        )

        let resolved = RouteRecordingActivityStatsUpdatePolicy.contentState(
            next,
            preservingStatsFrom: previous
        )

        #expect(resolved.averagePaceMillisecondsPerKilometer == 300_000)
        #expect(resolved.message == "GPS accuracy is poor; recording will continue")
        #expect(resolved.totalDistanceMeters == 124)
        #expect(resolved.totalAscentMeters == 44)
        #expect(resolved.totalDescentMeters == 39)
    }

    private func contentState(
        distance: Double,
        ascent: Double,
        descent: Double,
        pace: Int64?,
        message: String = "Recording in progress"
    ) -> RouteRecordingActivityAttributes.ContentState {
        RouteRecordingActivityAttributes.ContentState(
            status: .recording,
            message: message,
            primaryAction: .pause,
            accumulatedRecordedMilliseconds: 60_000,
            timerStartDate: nil,
            totalDistanceMeters: distance,
            totalAscentMeters: ascent,
            totalDescentMeters: descent,
            averagePaceMillisecondsPerKilometer: pace
        )
    }
}
