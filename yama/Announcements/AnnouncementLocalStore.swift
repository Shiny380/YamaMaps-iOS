import CryptoKit
import Foundation

/// Serialises local read/write operations and writes a complete snapshot atomically.
/// Data is scoped by the authenticated user, never shared between signed-in accounts.
actor AnnouncementLocalStore {
    // Both the popup and Settings history must serialize updates to the same
    // on-disk snapshot. Separate actor instances could lose acknowledgements.
    nonisolated static let shared = AnnouncementLocalStore()

    private let directory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("announcements", isDirectory: true)
    }

    func read(userID: String) throws -> AnnouncementCacheState {
        let file = try fileURL(for: userID)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return AnnouncementCacheState()
        }
        // Do not treat corrupted or inaccessible persisted state as "unread":
        // doing so could repeatedly show already acknowledged announcements.
        return try decoder.decode(AnnouncementCacheState.self, from: Data(contentsOf: file))
    }

    @discardableResult
    func update(
        userID: String,
        _ change: @Sendable (inout AnnouncementCacheState) -> Void
    ) throws -> AnnouncementCacheState {
        var state = try read(userID: userID)
        change(&state)
        state.revision = (state.revision ?? 0) + 1
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try encoder.encode(state)
        try data.write(to: fileURL(for: userID), options: .atomic)
        return state
    }

    private func fileURL(for userID: String) throws -> URL {
        guard !userID.isEmpty else { throw AnnouncementStoreError.missingUserID }
        let digest = SHA256.hash(data: Data(userID.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(name).json", isDirectory: false)
    }
}

enum AnnouncementStoreError: Error {
    case missingUserID
}
