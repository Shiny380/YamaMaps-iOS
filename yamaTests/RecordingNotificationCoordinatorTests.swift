import Testing
@testable import yama

struct RecordingNotificationCoordinatorTests {
    @Test func notificationModelUsesPresentationMessage() {
        let model = resolveRecordingNotificationModel(.init(
            status: .recording,
            message: "Recording",
            primaryAction: .pause,
            accumulatedRecordedMilliseconds: 0,
            activeRecordingStartedElapsedRealtimeMilliseconds: 1
        ))

        #expect(model.title == "Route recording")
        #expect(model.contentText == "Recording")
    }
}
