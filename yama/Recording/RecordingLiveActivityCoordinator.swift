import ActivityKit
import Foundation

struct RecordingActivityReconciliation: Equatable {
    let retainedActivityID: String?
    let staleActivityIDs: [String]
}

func resolveRecordingActivityReconciliation(
    existingActivityIDs: [String],
    currentActivityID: String?
) -> RecordingActivityReconciliation {
    let retainedActivityID = existingActivityIDs.contains(currentActivityID ?? "")
        ? currentActivityID
        : existingActivityIDs.first
    return RecordingActivityReconciliation(
        retainedActivityID: retainedActivityID,
        staleActivityIDs: existingActivityIDs.filter { $0 != retainedActivityID }
    )
}

struct RouteRecordingActivityStatsUpdatePolicy {
    static let distanceMeters = 25.0
    static let elevationMeters = 25.0
    static let paceMillisecondsPerKilometer: Int64 = 25_000

    static func contentState(
        _ next: RouteRecordingActivityAttributes.ContentState,
        preservingStatsFrom previous: RouteRecordingActivityAttributes.ContentState?
    ) -> RouteRecordingActivityAttributes.ContentState {
        guard let previous else {
            return next
        }
        guard shouldUpdateStats(next, from: previous) else {
            return RouteRecordingActivityAttributes.ContentState(
                status: next.status,
                message: next.message,
                primaryAction: next.primaryAction,
                accumulatedRecordedMilliseconds: next.accumulatedRecordedMilliseconds,
                timerStartDate: next.timerStartDate,
                totalDistanceMeters: previous.totalDistanceMeters,
                totalAscentMeters: previous.totalAscentMeters,
                totalDescentMeters: previous.totalDescentMeters,
                averagePaceMillisecondsPerKilometer: previous.averagePaceMillisecondsPerKilometer
            )
        }
        return next
    }

    private static func shouldUpdateStats(
        _ next: RouteRecordingActivityAttributes.ContentState,
        from previous: RouteRecordingActivityAttributes.ContentState
    ) -> Bool {
        abs(next.totalDistanceMeters - previous.totalDistanceMeters) >= distanceMeters
            || abs(next.totalAscentMeters - previous.totalAscentMeters) >= elevationMeters
            || abs(next.totalDescentMeters - previous.totalDescentMeters) >= elevationMeters
            || paceChanged(
                next.averagePaceMillisecondsPerKilometer,
                previous.averagePaceMillisecondsPerKilometer
            )
    }

    private static func paceChanged(_ next: Int64?, _ previous: Int64?) -> Bool {
        guard let next, let previous else {
            return next != previous
        }
        return abs(next - previous) >= paceMillisecondsPerKilometer
    }
}

@MainActor
final class RecordingLiveActivityCoordinator: RecordingPresentationPublishing {
    enum PresentationMode: Equatable {
        case none
        case liveActivity
        case notificationFallback
    }

    private let fallbackActivator: () -> Void
    private let fallbackPublisher: (RecordingNotificationModel) -> Void
    private let fallbackDeactivator: () -> Void
    private let fallbackIsAvailable: () -> Bool
    private let activitiesEnabled: () -> Bool
    private let now: () -> Date
    private let nowElapsedRealtimeMilliseconds: () -> Int64
    private var activity: Activity<RouteRecordingActivityAttributes>?
    private var lastState: RouteRecordingActivityAttributes.ContentState?
    private var cachedActiveStartElapsedRealtimeMilliseconds: Int64?
    private var cachedTimerStartDate: Date?
    private(set) var mode: PresentationMode = .none

    init(
        fallbackActivator: @escaping () -> Void,
        fallbackPublisher: @escaping (RecordingNotificationModel) -> Void,
        fallbackDeactivator: @escaping () -> Void,
        fallbackIsAvailable: @escaping () -> Bool = { true },
        activitiesEnabled: @escaping () -> Bool = { ActivityAuthorizationInfo().areActivitiesEnabled },
        now: @escaping () -> Date = { .now },
        nowElapsedRealtimeMilliseconds: @escaping () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1_000) }
    ) {
        self.fallbackActivator = fallbackActivator
        self.fallbackPublisher = fallbackPublisher
        self.fallbackDeactivator = fallbackDeactivator
        self.fallbackIsAvailable = fallbackIsAvailable
        self.activitiesEnabled = activitiesEnabled
        self.now = now
        self.nowElapsedRealtimeMilliseconds = nowElapsedRealtimeMilliseconds
    }

    var areActivitiesEnabled: Bool {
        activitiesEnabled()
    }

    func reconcile(snapshot: RecordingSessionSnapshot) async {
        guard snapshot.hasDraft else {
            await endAllActivities()
            resetTimerCache()
            fallbackDeactivator()
            mode = .none
            return
        }
        await reconcile(state: resolveRecordingPresentationState(snapshot))
    }

    func reconcile(state: RecordingPresentationState) async {
        await publish(state)
    }

    func publish(_ state: RecordingPresentationState) async {
        guard areActivitiesEnabled else {
            await activateFallback(for: state)
            return
        }

        // Intent actions can relaunch app without prior scene reconciliation.
        // Reuse existing activity instead of creating duplicate presentation.
        await reconcileExistingActivities()
        fallbackDeactivator()
        mode = .none
        let content = RouteRecordingActivityStatsUpdatePolicy.contentState(
            contentState(for: state),
            preservingStatsFrom: lastState
        )
        do {
            if let activity {
                guard lastState != content else {
                    mode = .liveActivity
                    return
                }
                await activity.update(ActivityContent(state: content, staleDate: nil))
            } else {
                activity = try Activity.request(
                    attributes: RouteRecordingActivityAttributes(name: "Yama Maps"),
                    content: ActivityContent(state: content, staleDate: nil),
                    pushType: nil
                )
            }
            lastState = content
            mode = .liveActivity
        } catch {
            await activateFallback(for: state)
        }
    }

    func clear() async {
        fallbackDeactivator()
        await endAllActivities()
        resetTimerCache()
        mode = .none
    }

    private func activateFallback(for state: RecordingPresentationState) async {
        await endAllActivities()
        resetTimerCache()
        guard fallbackIsAvailable() else {
            fallbackDeactivator()
            mode = .none
            return
        }
        fallbackActivator()
        fallbackPublisher(resolveRecordingNotificationModel(state))
        mode = .notificationFallback
    }

    private func reconcileExistingActivities() async {
        let activities = Activity<RouteRecordingActivityAttributes>.activities
        let reconciliation = resolveRecordingActivityReconciliation(
            existingActivityIDs: activities.map(\.id),
            currentActivityID: activity?.id
        )
        let retainedActivity = activities.first { $0.id == reconciliation.retainedActivityID }
        if activity?.id != retainedActivity?.id {
            lastState = nil
        }
        activity = retainedActivity
        for staleActivity in activities where reconciliation.staleActivityIDs.contains(staleActivity.id) {
            await staleActivity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func endAllActivities() async {
        for activity in Activity<RouteRecordingActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
        lastState = nil
    }

    private func contentState(for state: RecordingPresentationState) -> RouteRecordingActivityAttributes.ContentState {
        let primaryAction: RouteRecordingActivityAction
        switch state.primaryAction {
        case .start: primaryAction = .start
        case .resume: primaryAction = .resume
        case .pause: primaryAction = .pause
        }
        let recordedDurationMilliseconds = recordedDurationMilliseconds(for: state)
        let routeStats = calculateLiveRecordingStats(
            hasRecordedPoints: state.hasRecordedPoints,
            routeTotals: state.routeTotals,
            recordedDurationMilliseconds: recordedDurationMilliseconds
        ).routeStats
        return RouteRecordingActivityAttributes.ContentState(
            status: state.status == .recording ? .recording : .paused,
            message: state.message,
            primaryAction: primaryAction,
            accumulatedRecordedMilliseconds: state.accumulatedRecordedMilliseconds,
            timerStartDate: timerStartDate(for: state),
            totalDistanceMeters: state.routeTotals.totalDistanceMeters,
            totalAscentMeters: state.routeTotals.totalAscentMeters,
            totalDescentMeters: state.routeTotals.totalDescentMeters,
            averagePaceMillisecondsPerKilometer: routeStats?.averagePaceMillisecondsPerKilometer
        )
    }

    private func recordedDurationMilliseconds(for state: RecordingPresentationState) -> Int64 {
        guard let activeStart = state.activeRecordingStartedElapsedRealtimeMilliseconds else {
            return state.accumulatedRecordedMilliseconds
        }
        return state.accumulatedRecordedMilliseconds + max(0, nowElapsedRealtimeMilliseconds() - activeStart)
    }

    private func timerStartDate(for state: RecordingPresentationState) -> Date? {
        guard let activeStart = state.activeRecordingStartedElapsedRealtimeMilliseconds else {
            resetTimerCache()
            return nil
        }
        if cachedActiveStartElapsedRealtimeMilliseconds != activeStart {
            cachedActiveStartElapsedRealtimeMilliseconds = activeStart
            cachedTimerStartDate = now().addingTimeInterval(
                -Double(recordedDurationMilliseconds(for: state)) / 1_000
            )
        }
        return cachedTimerStartDate
    }

    private func resetTimerCache() {
        cachedActiveStartElapsedRealtimeMilliseconds = nil
        cachedTimerStartDate = nil
    }
}
