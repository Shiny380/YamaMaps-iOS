import CryptoKit
import Foundation

enum ActivitySyncStatus: String, Codable, Equatable, Sendable {
    case localOnly
    case dirty
    case syncing
    case clean
    case paused
    case error
}

struct ActivitySyncState: Codable, Equatable, Sendable {
    let recordingID: String
    let activityID: String
    let contentHash: String
    let version: Int?
    let syncEnabled: Bool
    let status: ActivitySyncStatus
    let lastError: String?
    let retryCount: Int?
    let nextRetryAtEpochMilliseconds: Int64?
    let deletionPending: Bool

    init(recordingID: String, activityID: String, contentHash: String, version: Int? = nil, syncEnabled: Bool = false, status: ActivitySyncStatus = .localOnly, lastError: String? = nil, retryCount: Int? = nil, nextRetryAtEpochMilliseconds: Int64? = nil, deletionPending: Bool = false) {
        self.recordingID = recordingID
        self.activityID = activityID
        self.contentHash = contentHash
        self.version = version
        self.syncEnabled = syncEnabled
        self.status = status
        self.lastError = lastError
        self.retryCount = retryCount
        self.nextRetryAtEpochMilliseconds = nextRetryAtEpochMilliseconds
        self.deletionPending = deletionPending
    }

    private enum CodingKeys: String, CodingKey {
        case recordingID, activityID, contentHash, version, syncEnabled, status, lastError, retryCount, nextRetryAtEpochMilliseconds, deletionPending
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        recordingID = try values.decode(String.self, forKey: .recordingID)
        activityID = try values.decode(String.self, forKey: .activityID)
        contentHash = try values.decode(String.self, forKey: .contentHash)
        version = try values.decodeIfPresent(Int.self, forKey: .version)
        syncEnabled = try values.decode(Bool.self, forKey: .syncEnabled)
        status = try values.decode(ActivitySyncStatus.self, forKey: .status)
        lastError = try values.decodeIfPresent(String.self, forKey: .lastError)
        retryCount = try values.decodeIfPresent(Int.self, forKey: .retryCount)
        nextRetryAtEpochMilliseconds = try values.decodeIfPresent(Int64.self, forKey: .nextRetryAtEpochMilliseconds)
        deletionPending = try values.decodeIfPresent(Bool.self, forKey: .deletionPending) ?? false
    }

    func pendingDeletion() -> ActivitySyncState {
        ActivitySyncState(recordingID: recordingID, activityID: activityID, contentHash: contentHash, version: version, syncEnabled: false, status: .error, lastError: lastError, retryCount: retryCount, nextRetryAtEpochMilliseconds: nextRetryAtEpochMilliseconds, deletionPending: true)
    }
}

struct ActivitySyncStore {
    private let fileManager: FileManager
    private let filesDirectoryURL: URL

    init(
        filesDirectoryURL: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        fileManager: FileManager = .default
    ) {
        self.filesDirectoryURL = filesDirectoryURL
        self.fileManager = fileManager
    }

    func state(userID: String, recordingID: String) throws -> ActivitySyncState? {
        try states(userID: userID)[recordingID]
    }

    func allStates(userID: String) throws -> [ActivitySyncState] {
        try states(userID: userID).values.sorted { $0.recordingID < $1.recordingID }
    }

    func save(_ state: ActivitySyncState, userID: String) throws {
        var allStates = try states(userID: userID)
        allStates[state.recordingID] = state
        try write(allStates, userID: userID)
    }

    func remove(userID: String, recordingID: String) throws {
        var allStates = try states(userID: userID)
        allStates.removeValue(forKey: recordingID)
        try write(allStates, userID: userID)
    }

    func markPendingDeletion(userID: String, recordingID: String) throws {
        guard let existing = try state(userID: userID, recordingID: recordingID) else { return }
        guard existing.version != nil else {
            try remove(userID: userID, recordingID: recordingID)
            return
        }
        try save(existing.pendingDeletion(), userID: userID)
    }

    func move(userID: String, from oldRecordingID: String, to newRecordingID: String) throws {
        var allStates = try states(userID: userID)
        guard let existing = allStates.removeValue(forKey: oldRecordingID) else { return }
        allStates[newRecordingID] = ActivitySyncState(
            recordingID: newRecordingID,
            activityID: existing.activityID,
            contentHash: existing.contentHash,
            version: existing.version,
            syncEnabled: existing.syncEnabled,
            status: existing.status,
            lastError: existing.lastError,
            retryCount: existing.retryCount,
            nextRetryAtEpochMilliseconds: existing.nextRetryAtEpochMilliseconds,
            deletionPending: existing.deletionPending
        )
        try write(allStates, userID: userID)
    }

    func contentHash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func states(userID: String) throws -> [String: ActivitySyncState] {
        let url = stateURL(userID: userID)
        guard fileManager.fileExists(atPath: url.path) else { return [:] }
        return try JSONDecoder().decode([String: ActivitySyncState].self, from: Data(contentsOf: url))
    }

    private func write(_ states: [String: ActivitySyncState], userID: String) throws {
        let url = stateURL(userID: userID)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(states).write(to: url, options: .atomic)
    }

    private func stateURL(userID: String) -> URL {
        filesDirectoryURL
            .appendingPathComponent("activity-sync", isDirectory: true)
            .appendingPathComponent(contentHash(Data(userID.utf8)) + ".json")
    }
}
