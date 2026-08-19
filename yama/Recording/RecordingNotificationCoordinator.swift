import Foundation
import UserNotifications

private let recordingNotificationRequestIdentifier = "route_recording"

struct RecordingNotificationModel: Equatable, Sendable {
    let title: String
    let contentText: String
}

func resolveRecordingNotificationModel(_ state: RecordingPresentationState) -> RecordingNotificationModel {
    RecordingNotificationModel(
        title: "Route recording",
        contentText: state.message
    )
}

@MainActor
final class RecordingNotificationCoordinator {
    private let center: UNUserNotificationCenter
    private(set) var isActive = false

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func activate() {
        isActive = true
    }

    func deactivate() {
        clear()
        isActive = false
    }

    func publish(_ model: RecordingNotificationModel) {
        guard isActive else {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = model.title
        content.body = model.contentText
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
}
