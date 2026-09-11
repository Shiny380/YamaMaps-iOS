import Foundation

struct ActivityRemoteCacheEntry: Codable, Equatable, Sendable {
    let summary: ActivityCloudSummary
    let geometryKey: String
    let inferredRegionID: String?
}

struct ActivityRemoteCache: Codable, Equatable, Sendable {
    let inferenceContextKey: String
    let entries: [ActivityRemoteCacheEntry]

    static let empty = ActivityRemoteCache(inferenceContextKey: "", entries: [])
}

struct ActivityRemoteCacheStore {
    private let fileManager: FileManager
    private let filesDirectoryURL: URL

    init(
        filesDirectoryURL: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        fileManager: FileManager = .default
    ) {
        self.filesDirectoryURL = filesDirectoryURL
        self.fileManager = fileManager
    }

    func load(userID: String) throws -> ActivityRemoteCache {
        let url = cacheURL(userID: userID)
        guard fileManager.fileExists(atPath: url.path) else { return .empty }
        let data = try Data(contentsOf: url)
        if let cache = try? JSONDecoder().decode(ActivityRemoteCache.self, from: data) {
            return cache
        }
        let summaries = try JSONDecoder().decode([ActivityCloudSummary].self, from: data)
        return ActivityRemoteCache(
            inferenceContextKey: "",
            entries: summaries.map {
                ActivityRemoteCacheEntry(summary: $0, geometryKey: activitySummaryGeometryKey($0), inferredRegionID: nil)
            }
        )
    }

    func save(_ cache: ActivityRemoteCache, userID: String) throws {
        let url = cacheURL(userID: userID)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(cache).write(to: url, options: .atomic)
    }

    private func cacheURL(userID: String) -> URL {
        let digest = ActivitySyncStore().contentHash(Data(userID.utf8))
        return filesDirectoryURL.appendingPathComponent("activity-sync", isDirectory: true)
            .appendingPathComponent("remote-\(digest).json")
    }
}
