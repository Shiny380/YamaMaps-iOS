import Foundation
import Testing
@testable import yama

@MainActor
struct ActivitySyncCoordinatorTests {
    @Test func reconcileMarksSyncStateRemoteMissingWhenCloudActivityWasDeletedElsewhere() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        let cloud = ActivityReconcileCloudStub(responses: [[], []])
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        _ = try await coordinator.reconcile(userID: fixture.userID, recordings: [fixture.recording])

        let state = try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id)
        #expect(state?.status == .remoteMissing)
        #expect(state?.version == nil)
        #expect(state?.syncEnabled == true)
        #expect(state?.lastError == "Cloud copy was deleted.")
        #expect(FileManager.default.fileExists(atPath: fixture.recording.backingFileURL.path))
        #expect(cloud.createdActivityIDs.isEmpty)
        #expect(cloud.updatedActivityIDs.isEmpty)
    }

    @Test func reconcileKeepsSyncStateWhenCloudActivityExists() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        let remote = activitySummary(id: fixture.state.activityID)
        let cloud = ActivityReconcileCloudStub(responses: [[remote], [remote]])
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        _ = try await coordinator.reconcile(userID: fixture.userID, recordings: [fixture.recording])

        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id) == fixture.state)
        #expect(cloud.updatedActivityIDs.isEmpty)
    }

    @Test func reconcileDoesNotUploadLocalChanges() async throws {
        let fixture = try makeFixture(content: "changed local route", stateContent: "original route")
        defer { fixture.cleanup() }
        let cloud = ActivityReconcileCloudStub(responses: [[activitySummary(id: fixture.state.activityID)]])
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        let result = try await coordinator.reconcile(userID: fixture.userID, recordings: [fixture.recording])

        #expect(result.syncedRecordingIDs.isEmpty)
        #expect(cloud.createdActivityIDs.isEmpty)
        #expect(cloud.updatedActivityIDs.isEmpty)
        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id) == fixture.state)
    }

    @Test func reconcileKeepsSyncStateWhenCloudListFails() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        let cloud = ActivityReconcileCloudStub(listError: ActivityHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet)))
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        await #expect(throws: ActivityHTTPError.self) {
            _ = try await coordinator.reconcile(userID: fixture.userID, recordings: [fixture.recording])
        }

        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id) == fixture.state)
    }

    @Test func reconcileDoesNotRecreateLocallyChangedActivityMissingFromCloud() async throws {
        let fixture = try makeFixture(content: "changed local route", stateContent: "original route")
        defer { fixture.cleanup() }
        let cloud = ActivityReconcileCloudStub(responses: [[], []])
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        _ = try await coordinator.reconcile(userID: fixture.userID, recordings: [fixture.recording])

        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id)?.status == .remoteMissing)
        #expect(cloud.createdActivityIDs.isEmpty)
        #expect(cloud.updatedActivityIDs.isEmpty)
    }

    @Test func reconcileRestoresRemoteMissingStateWhenCloudActivityReappears() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        try fixture.store.save(
            ActivitySyncState(
                recordingID: fixture.state.recordingID,
                activityID: fixture.state.activityID,
                contentHash: fixture.state.contentHash,
                syncEnabled: true,
                status: .remoteMissing,
                lastError: "Cloud copy was deleted."
            ),
            userID: fixture.userID
        )
        let remote = activitySummary(id: fixture.state.activityID)
        let cloud = ActivityReconcileCloudStub(responses: [[remote], [remote]])
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        _ = try await coordinator.reconcile(userID: fixture.userID, recordings: [fixture.recording])

        let state = try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id)
        #expect(state?.status == .clean)
        #expect(state?.version == remote.version)
        #expect(state?.lastError == nil)
        #expect(cloud.createdActivityIDs.isEmpty)
        #expect(cloud.updatedActivityIDs.isEmpty)
    }

    @Test func processPendingDeletesImmediatelyDeletesCloudCopy() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        try fixture.store.markPendingDeletion(userID: fixture.userID, recordingID: fixture.recording.id)
        let cloud = ActivityReconcileCloudStub()
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        let deletedActivityIDs = try await coordinator.processPendingDeletes(userID: fixture.userID)

        #expect(deletedActivityIDs == [fixture.state.activityID])
        #expect(cloud.deletedActivityIDs == [fixture.state.activityID])
        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id) == nil)
    }

    @Test func disableSyncReturnsDeletedActivityID() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        let cloud = ActivityReconcileCloudStub()
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        let deletedActivityID = try await coordinator.disableSync(userID: fixture.userID, recording: fixture.recording)

        #expect(deletedActivityID == fixture.state.activityID)
        #expect(cloud.deletedActivityIDs == [fixture.state.activityID])
        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id) == nil)
    }

    @Test func linkedRecordingFindsExistingRemoteActivityByActivityID() throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: ActivityReconcileCloudStub())

        let linked = try coordinator.linkedRecording(
            userID: fixture.userID,
            activityID: fixture.state.activityID,
            recordings: [fixture.recording]
        )

        #expect(linked == fixture.recording)
    }

    @Test func linkedRecordingRemovesStateForMissingLocalRecording() throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: ActivityReconcileCloudStub())

        let linked = try coordinator.linkedRecording(
            userID: fixture.userID,
            activityID: fixture.state.activityID,
            recordings: []
        )

        #expect(linked == nil)
        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id) == nil)
    }

    @Test func adoptedCloudActivityUpdatesOriginalRemoteActivityAfterLocalEdit() async throws {
        let fixture = try makeFixture(content: "original route")
        defer { fixture.cleanup() }
        try fixture.store.remove(userID: fixture.userID, recordingID: fixture.recording.id)
        let cloud = ActivityReconcileCloudStub()
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        try coordinator.adoptRemoteActivity(
            userID: fixture.userID,
            recording: fixture.recording,
            activity: activitySummary(id: "remote-activity")
        )
        try "edited route".write(to: fixture.recording.backingFileURL, atomically: true, encoding: .utf8)
        _ = try await coordinator.retrySync(userID: fixture.userID, recording: fixture.recording)

        #expect(cloud.createdActivityIDs.isEmpty)
        #expect(cloud.updatedActivityIDs == ["remote-activity"])
    }

    @Test func processPendingDeletesKeepsRetryStateAfterNetworkFailure() async throws {
        let fixture = try makeFixture(content: "local route")
        defer { fixture.cleanup() }
        try fixture.store.markPendingDeletion(userID: fixture.userID, recordingID: fixture.recording.id)
        let cloud = ActivityReconcileCloudStub(
            deleteError: ActivityHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        )
        let coordinator = ActivitySyncCoordinator(store: fixture.store, cloud: cloud)

        let deletedActivityIDs = try await coordinator.processPendingDeletes(userID: fixture.userID)

        #expect(deletedActivityIDs.isEmpty)
        #expect(cloud.deletedActivityIDs == [fixture.state.activityID])
        #expect(try fixture.store.state(userID: fixture.userID, recordingID: fixture.recording.id)?.deletionPending == true)
    }

    private func makeFixture(content: String, stateContent: String? = nil) throws -> ActivitySyncFixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("activity.gpx")
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        let store = ActivitySyncStore(filesDirectoryURL: directory)
        let recording = SavedRouteRecording(
            id: fileURL.path,
            name: "Activity",
            savedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            backingFileURL: fileURL,
            regionMetadata: RecordingRegionMetadata(
                regionID: "region-1",
                regionName: "Region",
                regionSlug: "region-1",
                source: "online"
            ),
            notes: ""
        )
        let state = ActivitySyncState(
            recordingID: recording.id,
            activityID: "activity-1",
            contentHash: store.contentHash(Data((stateContent ?? content).utf8)),
            version: 1,
            syncEnabled: true,
            status: .clean
        )
        try store.save(state, userID: "user-1")
        return ActivitySyncFixture(directory: directory, store: store, recording: recording, state: state)
    }
}

private struct ActivitySyncFixture {
    let directory: URL
    let store: ActivitySyncStore
    let recording: SavedRouteRecording
    let state: ActivitySyncState
    let userID = "user-1"

    func cleanup() {
        try? FileManager.default.removeItem(at: directory)
    }
}

private final class ActivityReconcileCloudStub: ActivityCloudDataSource {
    private var responses: [[ActivityCloudSummary]]
    private let listError: Error?
    private let deleteError: Error?
    private(set) var createdActivityIDs: [String] = []
    private(set) var updatedActivityIDs: [String] = []
    private(set) var deletedActivityIDs: [String] = []

    init(responses: [[ActivityCloudSummary]] = [], listError: Error? = nil, deleteError: Error? = nil) {
        self.responses = responses
        self.listError = listError
        self.deleteError = deleteError
    }

    func listActivities() async throws -> ActivityCloudListResponse {
        if let listError { throw listError }
        return ActivityCloudListResponse(activities: responses.isEmpty ? [] : responses.removeFirst())
    }

    func createActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse {
        createdActivityIDs.append(activityID)
        return ActivityCloudUpsertResponse(activityID: activityID, version: 1, created: true)
    }

    func updateActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse {
        updatedActivityIDs.append(activityID)
        return ActivityCloudUpsertResponse(activityID: activityID, version: 2, created: false)
    }

    func deleteActivity(activityID: String) async throws {
        deletedActivityIDs.append(activityID)
        if let deleteError { throw deleteError }
    }
}

private func activitySummary(id: String) -> ActivityCloudSummary {
    ActivityCloudSummary(
        activityID: id,
        name: "Activity",
        version: 1,
        sizeBytes: 1,
        createdAt: "2026-01-01T00:00:00Z",
        updatedAt: "2026-01-01T00:00:00Z"
    )
}
