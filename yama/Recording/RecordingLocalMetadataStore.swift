import CryptoKit
import Foundation

struct RecordingLocalMetadata: Codable, Equatable, Sendable {
    let recordingID: String
    let name: String
    let savedAtEpochMilliseconds: Int64
    let regionMetadata: RecordingRegionMetadata
    let notes: String
}

struct RecordingLocalMetadataStore {
    private let fileManager: FileManager
    private let filesDirectoryURL: URL

    init(filesDirectoryURL: URL, fileManager: FileManager = .default) {
        self.filesDirectoryURL = filesDirectoryURL
        self.fileManager = fileManager
    }

    func metadata(userID: String, recordingID: String) throws -> RecordingLocalMetadata? {
        try allMetadata(userID: userID)[recordingID]
    }

    func save(_ metadata: RecordingLocalMetadata, userID: String) throws {
        var values = try allMetadata(userID: userID)
        values[metadata.recordingID] = metadata
        try write(values, userID: userID)
    }

    func remove(userID: String, recordingID: String) throws {
        var values = try allMetadata(userID: userID)
        values.removeValue(forKey: recordingID)
        try write(values, userID: userID)
    }

    func move(userID: String, from oldRecordingID: String, to newRecordingID: String, name: String, notes: String) throws {
        var values = try allMetadata(userID: userID)
        guard let metadata = values.removeValue(forKey: oldRecordingID) else { return }
        values[newRecordingID] = RecordingLocalMetadata(recordingID: newRecordingID, name: name, savedAtEpochMilliseconds: metadata.savedAtEpochMilliseconds, regionMetadata: metadata.regionMetadata, notes: notes)
        try write(values, userID: userID)
    }

    private func allMetadata(userID: String) throws -> [String: RecordingLocalMetadata] {
        let url = url(userID: userID)
        guard fileManager.fileExists(atPath: url.path) else { return [:] }
        return try JSONDecoder().decode([String: RecordingLocalMetadata].self, from: Data(contentsOf: url))
    }

    private func write(_ values: [String: RecordingLocalMetadata], userID: String) throws {
        let target = url(userID: userID)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(values).write(to: target, options: .atomic)
    }

    private func url(userID: String) -> URL {
        let hash = SHA256.hash(data: Data(userID.utf8)).map { String(format: "%02x", $0) }.joined()
        return filesDirectoryURL.appendingPathComponent("recording-metadata", isDirectory: true).appendingPathComponent(hash + ".json")
    }
}
