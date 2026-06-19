import Foundation

protocol RecordingSessionSnapshotStoring {
    func loadSnapshot() throws -> RecordingSessionSnapshot?
    func saveSnapshot(_ snapshot: RecordingSessionSnapshot?) throws
}

protocol RecordingSessionSnapshotKeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

extension UserDefaults: RecordingSessionSnapshotKeyValueStoring {}

struct RecordingSessionSnapshotStore: RecordingSessionSnapshotStoring {
    private enum Keys {
        static let snapshotJSON = "recording_session_snapshot_json"
    }

    private let storage: any RecordingSessionSnapshotKeyValueStoring
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        storage: any RecordingSessionSnapshotKeyValueStoring = UserDefaults.standard,
        encoder: JSONEncoder = JSONEncoder(),
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.storage = storage
        self.encoder = encoder
        self.decoder = decoder
    }

    func loadSnapshot() throws -> RecordingSessionSnapshot? {
        guard let rawSnapshot = storage.string(forKey: Keys.snapshotJSON),
              !rawSnapshot.isEmpty,
              let data = rawSnapshot.data(using: .utf8) else {
            return nil
        }

        return try? decoder.decode(RecordingSessionSnapshot.self, from: data)
    }

    func saveSnapshot(_ snapshot: RecordingSessionSnapshot?) throws {
        guard let snapshot, snapshot.hasDraft || snapshot.hasStartedRecording else {
            storage.set(nil, forKey: Keys.snapshotJSON)
            return
        }

        let data = try encoder.encode(snapshot)
        storage.set(String(decoding: data, as: UTF8.self), forKey: Keys.snapshotJSON)
    }
}

func recoverRecordingSessionSnapshotForCurrentProcess(
    _ snapshot: RecordingSessionSnapshot,
    nowElapsedRealtimeMilliseconds: Int64
) -> RecordingSessionSnapshot {
    guard snapshot.status == .recording else {
        return snapshot
    }

    return RecordingSessionSnapshot(
        status: snapshot.status,
        points: snapshot.points,
        accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
        activeRecordingStartedElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
        hasStartedRecording: snapshot.hasStartedRecording,
        regionMetadata: snapshot.regionMetadata,
        recordingWarningMessage: snapshot.recordingWarningMessage,
        interruptionReason: snapshot.interruptionReason,
        interruptionMessage: snapshot.interruptionMessage
    )
}
