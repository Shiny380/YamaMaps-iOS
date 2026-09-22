import Foundation

protocol ActivityCloudDataSource {
    func listActivities() async throws -> ActivityCloudListResponse
    func downloadGPX(activityID: String) async throws -> Data
    func createActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse
    func updateActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse
    func deleteActivity(activityID: String) async throws
}

struct ActivitySyncReconcileResult: Equatable, Sendable {
    let remoteActivities: [ActivityCloudSummary]
    let syncedRecordingIDs: [String]
}

extension ActivityCloudDataSource {
    func listActivities() async throws -> ActivityCloudListResponse {
        throw ActivityHTTPError.unexpectedResponse(statusCode: 0, responseBody: Data())
    }

    func downloadGPX(activityID _: String) async throws -> Data {
        throw ActivityHTTPError.unexpectedResponse(statusCode: 0, responseBody: Data())
    }
}

extension ActivityCloudAPI: ActivityCloudDataSource {}

@MainActor
final class ActivitySyncCoordinator {
    private let store: ActivitySyncStore
    private let cloud: any ActivityCloudDataSource
    private let uuidProvider: () -> String

    init(
        store: ActivitySyncStore,
        cloud: any ActivityCloudDataSource,
        uuidProvider: @escaping () -> String = { UUID().uuidString }
    ) {
        self.store = store
        self.cloud = cloud
        self.uuidProvider = uuidProvider
    }

    func syncState(userID: String, recording: SavedRouteRecording) throws -> ActivitySyncState? {
        try store.state(userID: userID, recordingID: recording.id)
    }

    func cloudOnlyActivities(userID: String, remoteActivities: [ActivityCloudSummary]) throws -> [ActivityCloudSummary] {
        let localActivityIDs = Set(try store.allStates(userID: userID).map(\.activityID))
        return remoteActivities.filter { !localActivityIDs.contains($0.activityID) }
    }

    func linkedRecording(
        userID: String,
        activityID: String,
        recordings: [SavedRouteRecording]
    ) throws -> SavedRouteRecording? {
        let recordingIDs = Set(recordings.map(\.id))
        try store.removeStaleStates(userID: userID, activeRecordingIDs: recordingIDs)
        guard let state = try store.allStates(userID: userID).first(where: {
            $0.activityID == activityID && !$0.deletionPending && recordingIDs.contains($0.recordingID)
        }) else {
            return nil
        }
        return recordings.first { $0.id == state.recordingID }
    }

    func queueSync(userID: String, recording: SavedRouteRecording) async throws -> ActivitySyncState? {
        if try store.state(userID: userID, recordingID: recording.id) == nil {
            return try await enableSync(userID: userID, recording: recording)
        }
        return try await retrySync(userID: userID, recording: recording)
    }

    func enableSync(userID: String, recording: SavedRouteRecording) async throws -> ActivitySyncState {
        let data = try Data(contentsOf: recording.backingFileURL)
        let hash = store.contentHash(data)
        let existing = try store.state(userID: userID, recordingID: recording.id)
        let state = ActivitySyncState(
            recordingID: recording.id,
            activityID: existing?.activityID ?? uuidProvider(),
            contentHash: hash,
            version: existing?.version,
            syncEnabled: true,
            status: .dirty
        )
        try store.save(state, userID: userID)
        return try await sync(userID: userID, recording: recording, state: state, data: data)
    }

    func adoptRemoteActivity(userID: String, recording: SavedRouteRecording, activity: ActivityCloudSummary) throws {
        let data = try Data(contentsOf: recording.backingFileURL)
        try store.save(
            ActivitySyncState(
                recordingID: recording.id,
                activityID: activity.activityID,
                contentHash: store.contentHash(data),
                version: activity.version,
                syncEnabled: true,
                status: .clean
            ),
            userID: userID
        )
    }

    func retrySync(userID: String, recording: SavedRouteRecording) async throws -> ActivitySyncState? {
        guard let existing = try store.state(userID: userID, recordingID: recording.id) else { return nil }
        guard existing.syncEnabled, !existing.deletionPending else { return existing }
        let data = try Data(contentsOf: recording.backingFileURL)
        let hash = store.contentHash(data)
        if existing.status == .clean, existing.contentHash == hash { return existing }
        if let nextRetryAt = existing.nextRetryAtEpochMilliseconds,
           nextRetryAt > Self.currentEpochMilliseconds { return existing }
        if existing.retryCount == Self.maximumRetryAttempts,
           existing.nextRetryAtEpochMilliseconds == nil { return existing }
        let dirty = ActivitySyncState(recordingID: existing.recordingID, activityID: existing.activityID, contentHash: hash, version: existing.version, syncEnabled: true, status: .dirty)
        try store.save(dirty, userID: userID)
        return try await sync(userID: userID, recording: recording, state: dirty, data: data)
    }

    func reconcile(userID: String, recordings: [SavedRouteRecording]) async throws -> ActivitySyncReconcileResult {
        try store.removeStaleStates(userID: userID, activeRecordingIDs: Set(recordings.map(\.id)))
        _ = try await processPendingDeletes(userID: userID)
        let initialRemoteActivities = try await cloud.listActivities().activities
        let remoteActivitiesByID = Dictionary(uniqueKeysWithValues: initialRemoteActivities.map { ($0.activityID, $0) })
        // Successful cloud list is authoritative. Keep missing activities locally and require
        // explicit user action before recreating their cloud copies.
        for state in try store.allStates(userID: userID) where !state.deletionPending {
            if state.syncEnabled,
               state.version != nil,
               remoteActivitiesByID[state.activityID] == nil {
                try store.save(
                    ActivitySyncState(
                        recordingID: state.recordingID,
                        activityID: state.activityID,
                        contentHash: state.contentHash,
                        syncEnabled: true,
                        status: .remoteMissing,
                        lastError: "Cloud copy was deleted."
                    ),
                    userID: userID
                )
            } else if state.status == .remoteMissing,
                      let remote = remoteActivitiesByID[state.activityID] {
                try store.save(
                    ActivitySyncState(
                        recordingID: state.recordingID,
                        activityID: state.activityID,
                        contentHash: state.contentHash,
                        version: remote.version,
                        syncEnabled: true,
                        status: .clean
                    ),
                    userID: userID
                )
            }
        }

        return ActivitySyncReconcileResult(
            remoteActivities: initialRemoteActivities,
            syncedRecordingIDs: []
        )
    }

    func processPendingDeletes(userID: String) async throws -> [String] {
        var deletedActivityIDs: [String] = []
        for state in try store.allStates(userID: userID) where state.deletionPending {
            do {
                try await cloud.deleteActivity(activityID: state.activityID)
                try store.remove(userID: userID, recordingID: state.recordingID)
                deletedActivityIDs.append(state.activityID)
            } catch let error as ActivityHTTPError {
                if case .notFound = error {
                    try store.remove(userID: userID, recordingID: state.recordingID)
                    deletedActivityIDs.append(state.activityID)
                }
                continue
            }
        }
        return deletedActivityIDs
    }

    func disableSync(userID: String, recording: SavedRouteRecording) async throws -> String? {
        guard let state = try store.state(userID: userID, recordingID: recording.id) else { return nil }
        guard state.version != nil else {
            try store.remove(userID: userID, recordingID: recording.id)
            return nil
        }
        do {
            try await cloud.deleteActivity(activityID: state.activityID)
            try store.remove(userID: userID, recordingID: recording.id)
            return state.activityID
        } catch let error as ActivityHTTPError {
            guard case .notFound = error else { throw error }
            try store.remove(userID: userID, recordingID: recording.id)
            return state.activityID
        }
    }

    private func sync(userID: String, recording: SavedRouteRecording, state: ActivitySyncState, data: Data) async throws -> ActivitySyncState {
        let syncing = ActivitySyncState(recordingID: state.recordingID, activityID: state.activityID, contentHash: state.contentHash, version: state.version, syncEnabled: true, status: .syncing)
        try store.save(syncing, userID: userID)
        do {
            let response = try await (state.version == nil
                ? cloud.createActivity(activityID: state.activityID, gpx: data)
                : cloud.updateActivity(activityID: state.activityID, gpx: data))
            let saved = ActivitySyncState(recordingID: recording.id, activityID: response.activityID, contentHash: state.contentHash, version: response.version, syncEnabled: true, status: .clean)
            try store.save(saved, userID: userID)
            return saved
        } catch let error as ActivityHTTPError {
            let status: ActivitySyncStatus = {
                if case .entitlementRequired = error { return .paused }
                return .error
            }()
            let retryCount: Int? = {
                if isTransient(error) {
                    return min((state.retryCount ?? 0) + 1, Self.maximumRetryAttempts)
                }
                if case .entitlementRequired = error {
                    return nil
                }
                return Self.maximumRetryAttempts
            }()
            let retryAt = retryCount.flatMap { attempt in
                attempt < Self.maximumRetryAttempts
                    ? Self.currentEpochMilliseconds + retryDelayMilliseconds(attempt: attempt)
                    : nil
            }
            let failed = ActivitySyncState(recordingID: state.recordingID, activityID: state.activityID, contentHash: state.contentHash, version: state.version, syncEnabled: true, status: status, lastError: error.localizedDescription, retryCount: retryCount, nextRetryAtEpochMilliseconds: retryAt)
            try store.save(failed, userID: userID)
            throw error
        } catch {
            let failed = ActivitySyncState(recordingID: state.recordingID, activityID: state.activityID, contentHash: state.contentHash, version: state.version, syncEnabled: true, status: .error, lastError: error.localizedDescription)
            try store.save(failed, userID: userID)
            throw error
        }
    }

    private static let maximumRetryAttempts = 5

    private static var currentEpochMilliseconds: Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    private func isTransient(_ error: ActivityHTTPError) -> Bool {
        switch error {
        case .networkFailure, .serverFailure: true
        default: false
        }
    }

    private func retryDelayMilliseconds(attempt: Int) -> Int64 {
        Int64(5 * (1 << min(attempt - 1, 5))) * 1_000
    }
}
