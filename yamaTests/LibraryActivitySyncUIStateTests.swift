import Testing
@testable import yama

@MainActor
struct LibraryActivitySyncUIStateTests {
    @Test func mapsActivitySyncStatusesAndActions() {
        expect(nil, label: "Local only", action: .enable)
        expect(state(status: .dirty), label: "Sync pending", action: .disable)
        expect(state(status: .syncing), label: "Syncing", action: nil)
        expect(state(status: .clean), label: "Synced", action: .disable)
        expect(state(status: .remoteMissing), label: "Cloud copy removed", action: .enable)
        expect(state(status: .paused), label: "Sync paused", action: nil)
        expect(state(status: .error), label: "Sync failed", action: .retry)
        expect(state(status: .clean, syncEnabled: false), label: "Sync off", action: .enable)
        expect(state(status: .error, deletionPending: true), label: "Removing", action: nil)
    }

    @Test func remoteMissingUsesFailedChip() {
        #expect(buildLibraryActivitySyncUIState(state: state(status: .remoteMissing)).chip.kind == .failed)
    }

    @Test func automaticSyncRequiresProAndExplicitActionForRemoteMissingActivity() {
        #expect(!shouldQueueAutomaticActivitySync(
            state: nil,
            hasActiveProEntitlement: false
        ))
        #expect(!shouldQueueAutomaticActivitySync(
            state: state(status: .dirty),
            hasActiveProEntitlement: false
        ))
        #expect(!shouldQueueAutomaticActivitySync(
            state: state(status: .remoteMissing),
            hasActiveProEntitlement: true
        ))
        #expect(shouldQueueAutomaticActivitySync(
            state: nil,
            hasActiveProEntitlement: true
        ))
        #expect(shouldQueueAutomaticActivitySync(
            state: state(status: .paused),
            hasActiveProEntitlement: true
        ))
    }

    @Test func cloudOnlyUsesCloudChipWithoutAction() {
        #expect(LibraryActivitySyncUIState.cloudOnly.chip.label == "Cloud")
        #expect(LibraryActivitySyncUIState.cloudOnly.action == nil)
    }

    @Test func cloudOnlyPresentationDoesNotOfferEnableSync() {
        let ui = buildLibraryActivitySyncUIState(source: .cloudOnly)

        #expect(ui == .cloudOnly)
        #expect(ui.action == nil)
    }

    @Test func actionLabelsMatchInfoSheetActions() {
        #expect(LibraryActivitySyncAction.enable.label == "Enable sync")
        #expect(LibraryActivitySyncAction.retry.label == "Retry sync")
        #expect(LibraryActivitySyncAction.disable.label == "Disable sync")
    }

    @Test func disableSyncConfirmationKeepsActivityLocal() {
        let copy = buildActivityDisableSyncDialogCopy()

        #expect(copy.title == "Disable sync?")
        #expect(copy.confirmLabel == "Disable sync")
        #expect(copy.message == "This deletes cloud copy for this activity while keeping local copy on this device.")
    }

    private func expect(_ state: ActivitySyncState?, label: String, action: LibraryActivitySyncAction?) {
        let ui = buildLibraryActivitySyncUIState(state: state)
        #expect(ui.chip.label == label)
        #expect(ui.action == action)
    }

    private func state(
        status: ActivitySyncStatus,
        syncEnabled: Bool = true,
        deletionPending: Bool = false
    ) -> ActivitySyncState {
        ActivitySyncState(
            recordingID: "recording",
            activityID: "activity",
            contentHash: "hash",
            version: 1,
            syncEnabled: syncEnabled,
            status: status,
            deletionPending: deletionPending
        )
    }
}
