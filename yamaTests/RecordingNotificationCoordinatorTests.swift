import Testing
@testable import yama

struct RecordingNotificationCoordinatorTests {
    @Test func notificationCategoryMatchesPrimaryAction() {
        #expect(resolveRecordingNotificationCategoryIdentifier(.start) == "route_recording_start")
        #expect(resolveRecordingNotificationCategoryIdentifier(.resume) == "route_recording_resume")
        #expect(resolveRecordingNotificationCategoryIdentifier(.pause) == "route_recording_pause")
    }

    @Test func notificationActionIdentifiersMapBackToServiceActions() {
        #expect(resolveRecordingServiceAction(notificationActionIdentifier: "route_recording_action_start") == .start)
        #expect(resolveRecordingServiceAction(notificationActionIdentifier: "route_recording_action_resume") == .resume)
        #expect(resolveRecordingServiceAction(notificationActionIdentifier: "route_recording_action_pause") == .pause)
        #expect(resolveRecordingServiceAction(notificationActionIdentifier: "route_recording_action_stop") == .stop)
        #expect(resolveRecordingServiceAction(notificationActionIdentifier: "unknown") == nil)
    }
}
