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
        let content = contentState(for: state)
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
        return RouteRecordingActivityAttributes.ContentState(
            status: state.status == .recording ? .recording : .paused,
            message: state.message,
            primaryAction: primaryAction,
            accumulatedRecordedMilliseconds: state.accumulatedRecordedMilliseconds,
            timerStartDate: timerStartDate(for: state)
        )
    }

    private func timerStartDate(for state: RecordingPresentationState) -> Date? {
        guard let activeStart = state.activeRecordingStartedElapsedRealtimeMilliseconds else {
            resetTimerCache()
            return nil
        }
        if cachedActiveStartElapsedRealtimeMilliseconds != activeStart {
            let activeElapsed = max(0, nowElapsedRealtimeMilliseconds() - activeStart)
            let totalElapsed = state.accumulatedRecordedMilliseconds + activeElapsed
            cachedActiveStartElapsedRealtimeMilliseconds = activeStart
            cachedTimerStartDate = now().addingTimeInterval(-Double(totalElapsed) / 1_000)
        }
        return cachedTimerStartDate
    }

    private func resetTimerCache() {
        cachedActiveStartElapsedRealtimeMilliseconds = nil
        cachedTimerStartDate = nil
    }
}
