import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

@main
struct RouteRecordingLiveActivityWidgetBundle: WidgetBundle {
    var body: some Widget {
        RouteRecordingLiveActivityWidget()
    }
}

struct RouteRecordingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RouteRecordingActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                Text(context.attributes.name)
                    .font(.headline)
                Text(context.state.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                durationView(for: context.state)
                primaryButton(for: context.state.primaryAction)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .activityBackgroundTint(Color.black.opacity(0.9))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.status == .recording ? "record.circle.fill" : "pause.circle.fill")
                        .foregroundStyle(context.state.status == .recording ? .red : .yellow)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.status == .recording ? "Recording" : "Paused")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        durationView(for: context.state)
                        primaryButton(for: context.state.primaryAction)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.status == .recording ? "record.circle.fill" : "pause.circle.fill")
                    .foregroundStyle(context.state.status == .recording ? .red : .yellow)
            } compactTrailing: {
                if let timerStartDate = context.state.timerStartDate {
                    Text(timerStartDate, style: .timer)
                        .monospacedDigit()
                } else {
                    Text(formattedDuration(context.state.accumulatedRecordedMilliseconds))
                        .monospacedDigit()
                }
            } minimal: {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private func durationView(for state: RouteRecordingActivityAttributes.ContentState) -> some View {
        if let timerStartDate = state.timerStartDate {
            Text(timerStartDate, style: .timer)
                .monospacedDigit()
        } else {
            Text(formattedDuration(state.accumulatedRecordedMilliseconds))
                .monospacedDigit()
        }
    }

    private func formattedDuration(_ milliseconds: Int64) -> String {
        let seconds = max(0, milliseconds / 1_000)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    @ViewBuilder
    private func primaryButton(for action: RouteRecordingActivityAction) -> some View {
        switch action {
        case .start:
            Button(intent: StartRouteRecordingIntent()) { Text("Start") }
        case .resume:
            Button(intent: ResumeRouteRecordingIntent()) { Text("Resume") }
        case .pause:
            Button(intent: PauseRouteRecordingIntent()) { Text("Pause") }
        }
    }
}
