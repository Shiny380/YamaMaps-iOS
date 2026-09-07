import Foundation

struct GeoJSONRemoteCacheEntry: Codable, Equatable, Sendable {
    let summary: GeoJSONPrivateDocumentListItem
    let geometryKey: String
    let inferredRegionID: String?
    let isRegionUnmatched: Bool
    let regionCatalogFingerprint: String?
    let inferredRegionBoundsFingerprint: String?

    init(
        summary: GeoJSONPrivateDocumentListItem,
        geometryKey: String,
        inferredRegionID: String?,
        isRegionUnmatched: Bool,
        regionCatalogFingerprint: String? = nil,
        inferredRegionBoundsFingerprint: String? = nil
    ) {
        self.summary = summary
        self.geometryKey = geometryKey
        self.inferredRegionID = inferredRegionID
        self.isRegionUnmatched = isRegionUnmatched
        self.regionCatalogFingerprint = regionCatalogFingerprint
        self.inferredRegionBoundsFingerprint = inferredRegionBoundsFingerprint
    }
}

struct GeoJSONRemoteCache: Codable, Equatable, Sendable {
    let inferenceContextKey: String
    let entries: [GeoJSONRemoteCacheEntry]

    static let empty = GeoJSONRemoteCache(inferenceContextKey: "", entries: [])
}

struct GeoJSONRemoteCacheStore: @unchecked Sendable {
    nonisolated static let standard = GeoJSONRemoteCacheStore()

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

    func load(userID: String) throws -> GeoJSONRemoteCache {
        let url = cacheURL(userID: userID)
        guard fileManager.fileExists(atPath: url.path) else { return .empty }
        return try JSONDecoder().decode(GeoJSONRemoteCache.self, from: Data(contentsOf: url))
    }

    func remove(userID: String, documentID: String) throws {
        let cache = try load(userID: userID)
        let entries = cache.entries.filter { $0.summary.documentID != documentID }
        guard entries.count != cache.entries.count else { return }
        try save(GeoJSONRemoteCache(inferenceContextKey: cache.inferenceContextKey, entries: entries), userID: userID)
    }

    func upsert(
        userID: String,
        summary: GeoJSONPrivateDocumentListItem,
        inferredRegionID: String?
    ) throws {
        let cache = try load(userID: userID)
        let entry = GeoJSONRemoteCacheEntry(
            summary: summary,
            geometryKey: geoJSONSummaryGeometryKey(summary),
            inferredRegionID: inferredRegionID,
            isRegionUnmatched: inferredRegionID == nil
        )
        let entries = cache.entries.filter { $0.summary.documentID != summary.documentID } + [entry]
        try save(GeoJSONRemoteCache(inferenceContextKey: cache.inferenceContextKey, entries: entries), userID: userID)
    }

    func save(_ cache: GeoJSONRemoteCache, userID: String) throws {
        let url = cacheURL(userID: userID)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(cache).write(to: url, options: .atomic)
    }

    private func cacheURL(userID: String) -> URL {
        let digest = ActivitySyncStore().contentHash(Data(userID.utf8))
        return filesDirectoryURL.appendingPathComponent("geojson-sync", isDirectory: true)
            .appendingPathComponent("remote-\(digest).json")
    }
}
