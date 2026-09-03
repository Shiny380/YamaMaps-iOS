import Testing
@testable import yama

struct LibraryActivitySyncUIStateTests {
    @Test func mapsActivitySyncStatusesAndActions() {
        expect(nil, label: "Local only", action: .enable)
        expect(state(status: .dirty), label: "Sync pending", action: .disable)
        expect(state(status: .syncing), label: "Syncing", action: nil)
        expect(state(status: .clean), label: "Synced", action: .disable)
        expect(state(status: .paused), label: "Sync paused", action: nil)
        expect(state(status: .error), label: "Sync failed", action: .retry)
        expect(state(status: .clean, syncEnabled: false), label: "Sync off", action: .enable)
        expect(state(status: .error, deletionPending: true), label: "Removing", action: nil)
    }

    @Test func cloudOnlyUsesCloudChipWithoutAction() {
        #expect(LibraryActivitySyncUIState.cloudOnly.chip.label == "Cloud")
        #expect(LibraryActivitySyncUIState.cloudOnly.action == nil)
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
