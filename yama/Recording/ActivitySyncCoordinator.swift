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
        try await processPendingDeletes(userID: userID)
        let initialRemoteActivities = try await cloud.listActivities().activities
        let remoteActivityIDs = Set(initialRemoteActivities.map(\.activityID))
        // Successful cloud list is authoritative. Keep missing activities as local-only GPX files.
        for state in try store.allStates(userID: userID) where
            state.syncEnabled &&
            !state.deletionPending &&
            state.version != nil &&
            !remoteActivityIDs.contains(state.activityID) {
            try store.remove(userID: userID, recordingID: state.recordingID)
        }

        let recordingsByID = Dictionary(uniqueKeysWithValues: recordings.map { ($0.id, $0) })
        var syncedRecordingIDs: [String] = []
        for state in try store.allStates(userID: userID) where state.syncEnabled {
            guard let recording = recordingsByID[state.recordingID] else { continue }
            do {
                if let synced = try await retrySync(userID: userID, recording: recording), synced.status == .clean {
                    syncedRecordingIDs.append(recording.id)
                }
            } catch is ActivityHTTPError {
                continue
            }
        }
        let remoteActivities = try await cloud.listActivities().activities
        return ActivitySyncReconcileResult(remoteActivities: remoteActivities, syncedRecordingIDs: syncedRecordingIDs)
    }

    func processPendingDeletes(userID: String) async throws {
        for state in try store.allStates(userID: userID) where state.deletionPending {
            do {
                try await cloud.deleteActivity(activityID: state.activityID)
                try store.remove(userID: userID, recordingID: state.recordingID)
            } catch let error as ActivityHTTPError {
                if case .notFound = error {
                    try store.remove(userID: userID, recordingID: state.recordingID)
                }
                continue
            }
        }
    }

    func disableSync(userID: String, recording: SavedRouteRecording) async throws {
        guard let state = try store.state(userID: userID, recordingID: recording.id) else { return }
        do {
            if state.version != nil { try await cloud.deleteActivity(activityID: state.activityID) }
            try store.remove(userID: userID, recordingID: recording.id)
        } catch let error as ActivityHTTPError {
            guard case .notFound = error else { throw error }
            try store.remove(userID: userID, recordingID: recording.id)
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

    private static let maximumRetryAttempts = 8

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
        Int64(min(60, 1 << min(attempt, 6))) * 1_000
    }
}
