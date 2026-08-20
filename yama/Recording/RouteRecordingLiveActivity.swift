import ActivityKit
import AppIntents
import Foundation

struct RouteRecordingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: RouteRecordingActivityStatus
        let message: String
        let primaryAction: RouteRecordingActivityAction
        let accumulatedRecordedMilliseconds: Int64
        let timerStartDate: Date?
        let totalDistanceMeters: Double
        let totalAscentMeters: Double
        let totalDescentMeters: Double
        let averagePaceMillisecondsPerKilometer: Int64?
    }

    let name: String
}

enum RouteRecordingActivityStatus: String, Codable, Hashable {
    case recording
    case paused
}

enum RouteRecordingActivityAction: String, Codable, Hashable {
    case start
    case resume
    case pause
}

enum RouteRecordingLiveActivityActionError: Error, Equatable {
    case handlerUnavailable
}

@MainActor
enum RouteRecordingLiveActivityActionHandler {
    static var handler: ((RouteRecordingActivityAction) async -> Void)?

    static func perform(_ action: RouteRecordingActivityAction) async -> Bool {
        guard let handler else {
            return false
        }
        await handler(action)
        return true
    }
}

struct StartRouteRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start recording"

    func perform() async throws -> some IntentResult {
        guard await RouteRecordingLiveActivityActionHandler.perform(.start) else {
            throw RouteRecordingLiveActivityActionError.handlerUnavailable
        }
        return .result()
    }
}

struct ResumeRouteRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Resume recording"

    func perform() async throws -> some IntentResult {
        guard await RouteRecordingLiveActivityActionHandler.perform(.resume) else {
            throw RouteRecordingLiveActivityActionError.handlerUnavailable
        }
        return .result()
    }
}

struct PauseRouteRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause recording"

    func perform() async throws -> some IntentResult {
        guard await RouteRecordingLiveActivityActionHandler.perform(.pause) else {
            throw RouteRecordingLiveActivityActionError.handlerUnavailable
        }
        return .result()
    }
}

