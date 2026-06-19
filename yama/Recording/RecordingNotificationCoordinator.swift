import Foundation
import UserNotifications

private let recordingNotificationRequestIdentifier = "route_recording"
private let recordingNotificationCategoryStart = "route_recording_start"
private let recordingNotificationCategoryResume = "route_recording_resume"
private let recordingNotificationCategoryPause = "route_recording_pause"
private let recordingNotificationActionStart = "route_recording_action_start"
private let recordingNotificationActionResume = "route_recording_action_resume"
private let recordingNotificationActionPause = "route_recording_action_pause"
private let recordingNotificationActionStop = "route_recording_action_stop"

func resolveRecordingNotificationCategoryIdentifier(_ action: RecordingNotificationAction) -> String {
    switch action {
    case .start:
        recordingNotificationCategoryStart
    case .resume:
        recordingNotificationCategoryResume
    case .pause:
        recordingNotificationCategoryPause
    }
}

func resolveRecordingServiceAction(notificationActionIdentifier: String) -> RecordingServiceAction? {
    switch notificationActionIdentifier {
    case recordingNotificationActionStart:
        .start
    case recordingNotificationActionResume:
        .resume
    case recordingNotificationActionPause:
        .pause
    case recordingNotificationActionStop:
        .stop
    default:
        nil
    }
}

@MainActor
final class RecordingNotificationCoordinator: NSObject {
    private let center: UNUserNotificationCenter
    private var actionHandler: ((RecordingServiceAction) async -> Void)?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        super.init()
    }

    func configure() {
        center.delegate = self
        center.setNotificationCategories([
            makeCategory(
                identifier: recordingNotificationCategoryStart,
                primaryActionIdentifier: recordingNotificationActionStart,
                primaryActionTitle: "Start"
            ),
            makeCategory(
                identifier: recordingNotificationCategoryResume,
                primaryActionIdentifier: recordingNotificationActionResume,
                primaryActionTitle: "Resume"
            ),
            makeCategory(
                identifier: recordingNotificationCategoryPause,
                primaryActionIdentifier: recordingNotificationActionPause,
                primaryActionTitle: "Pause"
            )
        ])
    }

    func setActionHandler(_ actionHandler: @escaping (RecordingServiceAction) async -> Void) {
        self.actionHandler = actionHandler
    }

    func publish(_ model: RecordingNotificationModel) {
        let content = UNMutableNotificationContent()
        content.title = model.title
        content.body = model.contentText
        content.categoryIdentifier = resolveRecordingNotificationCategoryIdentifier(model.action)
        content.sound = nil
        content.threadIdentifier = recordingNotificationRequestIdentifier
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .passive
        }

        let request = UNNotificationRequest(
            identifier: recordingNotificationRequestIdentifier,
            content: content,
            trigger: nil
        )
        center.removePendingNotificationRequests(withIdentifiers: [recordingNotificationRequestIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [recordingNotificationRequestIdentifier])
        center.add(request)
    }

    func clear() {
        center.removePendingNotificationRequests(withIdentifiers: [recordingNotificationRequestIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [recordingNotificationRequestIdentifier])
    }

    private func makeCategory(
        identifier: String,
        primaryActionIdentifier: String,
        primaryActionTitle: String
    ) -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: identifier,
            actions: [
                UNNotificationAction(
                    identifier: primaryActionIdentifier,
                    title: primaryActionTitle
                ),
                UNNotificationAction(
                    identifier: recordingNotificationActionStop,
                    title: "Stop",
                    options: [.destructive]
                )
            ],
            intentIdentifiers: [],
            options: []
        )
    }
}

extension RecordingNotificationCoordinator: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        []
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action: RecordingServiceAction?
        switch response.actionIdentifier {
        case recordingNotificationActionStart:
            action = .start
        case recordingNotificationActionResume:
            action = .resume
        case recordingNotificationActionPause:
            action = .pause
        case recordingNotificationActionStop:
            action = .stop
        default:
            action = nil
        }
        guard let action else {
            return
        }
        await MainActor.run {
            let handler = self.actionHandler
            Task {
                await handler?(action)
            }
        }
    }
}
