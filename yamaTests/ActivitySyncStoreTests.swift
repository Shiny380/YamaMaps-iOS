import Foundation
import Testing
@testable import yama

struct ActivitySyncStoreTests {
    @Test func movesPersistedStateWhenRecordingIsRenamed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivitySyncStore(filesDirectoryURL: directory)
        let state = ActivitySyncState(recordingID: "/routes/old.gpx", activityID: "activity-1", contentHash: "hash", version: 2, syncEnabled: true, status: .clean)

        try store.save(state, userID: "user-1")
        try store.move(userID: "user-1", from: "/routes/old.gpx", to: "/routes/new.gpx")

        #expect(try store.state(userID: "user-1", recordingID: "/routes/old.gpx") == nil)
        let moved = try #require(try store.state(userID: "user-1", recordingID: "/routes/new.gpx"))
        #expect(moved.activityID == "activity-1")
        #expect(moved.version == 2)
        #expect(moved.status == .clean)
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
