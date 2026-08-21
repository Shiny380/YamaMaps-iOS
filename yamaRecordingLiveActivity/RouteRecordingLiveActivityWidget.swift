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
    private let displayLocale = Locale(identifier: "en_US_POSIX")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RouteRecordingActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                Text(context.attributes.name)
                    .font(.headline)
                Text(context.state.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                durationView(for: context.state)
                statsView(for: context.state)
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
                        statsView(for: context.state)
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
        let totalSeconds = max(0, milliseconds / 1_000)
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", locale: displayLocale, hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", locale: displayLocale, minutes, seconds)
    }

    private func statsView(for state: RouteRecordingActivityAttributes.ContentState) -> some View {
        HStack(spacing: 8) {
            statItem(label: "Dist.", value: formattedDistance(state.totalDistanceMeters))
            statItem(label: "Pace", value: state.averagePaceMillisecondsPerKilometer.map(formattedDuration) ?? "--:--")
            statItem(label: "Asc.", value: formattedElevation(state.totalAscentMeters))
            statItem(label: "Desc.", value: formattedElevation(state.totalDescentMeters))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formattedDistance(_ meters: Double) -> String {
        formattedMeasurement(meters)
    }

    private func formattedElevation(_ meters: Double) -> String {
        formattedMeasurement(meters)
    }

    private func formattedMeasurement(_ meters: Double) -> String {
        if meters >= 1_000 {
            let kilometers = meters / 1_000
            let format = kilometers < 10 ? "%.2fkm" : "%.1fkm"
            return String(format: format, locale: displayLocale, kilometers)
        }
        return String(format: "%.0fm", locale: displayLocale, meters)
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
