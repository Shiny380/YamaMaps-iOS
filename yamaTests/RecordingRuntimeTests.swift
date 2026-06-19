import Testing
@testable import yama

@MainActor
struct RecordingRuntimeTests {
    @Test func runtimeOwnsSharedRecordingServicesGlobally() {
        #expect(RecordingRuntime.shared === RecordingRuntime.shared)
        #expect(RecordingRuntime.shared.session === RecordingRuntime.session)
        #expect(RecordingRuntime.shared.locationProvider === RecordingRuntime.shared.locationProvider)
        #expect(RecordingRuntime.shared.entryService === RecordingRuntime.shared.entryService)
        #expect(RecordingRuntime.shared.captureController === RecordingRuntime.shared.captureController)
        #expect(RecordingRuntime.shared.notificationCoordinator === RecordingRuntime.shared.notificationCoordinator)
        #expect(RecordingRuntime.shared.backgroundShell === RecordingRuntime.shared.backgroundShell)
    }
}
