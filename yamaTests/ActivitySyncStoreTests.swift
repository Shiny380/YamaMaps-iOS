import Foundation
import Testing
@testable import yama

struct ActivitySyncStoreTests {
    @Test func removesStaleStatesButRetainsPendingDeletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivitySyncStore(filesDirectoryURL: directory)
        try store.save(ActivitySyncState(recordingID: "active", activityID: "active-cloud", contentHash: "hash", version: 1, syncEnabled: true, status: .clean), userID: "user-1")
        try store.save(ActivitySyncState(recordingID: "stale", activityID: "stale-cloud", contentHash: "hash", version: 1, syncEnabled: true, status: .clean), userID: "user-1")
        try store.save(ActivitySyncState(recordingID: "pending", activityID: "pending-cloud", contentHash: "hash", version: 1, syncEnabled: false, status: .error, deletionPending: true), userID: "user-1")

        try store.removeStaleStates(userID: "user-1", activeRecordingIDs: ["active"])

        #expect(try store.state(userID: "user-1", recordingID: "active") != nil)
        #expect(try store.state(userID: "user-1", recordingID: "stale") == nil)
        #expect(try store.state(userID: "user-1", recordingID: "pending") != nil)
    }

    @Test func persistsPendingDeleteForUploadedActivity() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivitySyncStore(filesDirectoryURL: directory)
        let state = ActivitySyncState(recordingID: "/routes/activity.gpx", activityID: "activity-1", contentHash: "hash", version: 2, syncEnabled: true, status: .clean)

        try store.save(state, userID: "user-1")
        try store.markPendingDeletion(userID: "user-1", recordingID: state.recordingID)

        let pending = try #require(try store.state(userID: "user-1", recordingID: state.recordingID))
        #expect(pending.deletionPending)
        #expect(!pending.syncEnabled)
    }

    @Test @MainActor func pendingDeleteDoesNotReappearAsCloudOnly() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivitySyncStore(filesDirectoryURL: directory)
        try store.save(
            ActivitySyncState(recordingID: "/routes/activity.gpx", activityID: "activity-1", contentHash: "hash", version: 2, syncEnabled: false, status: .error, deletionPending: true),
            userID: "user-1"
        )
        let remote = ActivityCloudSummary(
            activityID: "activity-1",
            name: "Deleted activity",
            version: 2,
            sizeBytes: 1,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-01-01T00:00:00Z"
        )

        let coordinator = ActivitySyncCoordinator(store: store, cloud: ActivitySyncStoreCloudStub())
        #expect(try coordinator.cloudOnlyActivities(userID: "user-1", remoteActivities: [remote]).isEmpty)
    }

    @Test func removesUnsyncedStateOnLocalDelete() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivitySyncStore(filesDirectoryURL: directory)
        let state = ActivitySyncState(recordingID: "/routes/activity.gpx", activityID: "activity-1", contentHash: "hash", syncEnabled: true, status: .dirty)

        try store.save(state, userID: "user-1")
        try store.markPendingDeletion(userID: "user-1", recordingID: state.recordingID)

        #expect(try store.state(userID: "user-1", recordingID: state.recordingID) == nil)
    }
}

private struct ActivitySyncStoreCloudStub: ActivityCloudDataSource {
    func createActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse {
        fatalError("Not used")
    }

    func updateActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse {
        fatalError("Not used")
    }

    func deleteActivity(activityID: String) async throws {
        fatalError("Not used")
    }
}
