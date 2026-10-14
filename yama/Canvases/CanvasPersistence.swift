import CryptoKit
import Foundation

struct SavedCanvas: Equatable, Sendable, Codable {
    let id: String
    let userID: String
    let regionID: String
    let info: CanvasInfo
    let createdAtEpochMilliseconds: Int64
    let updatedAtEpochMilliseconds: Int64
    let drawings: [MapDrawing]
    let cloud: SavedCanvasCloudState
    let publish: SavedCanvasPublishState

    init(
        id: String,
        userID: String,
        regionID: String,
        info: CanvasInfo,
        createdAtEpochMilliseconds: Int64,
        updatedAtEpochMilliseconds: Int64,
        drawings: [MapDrawing],
        cloud: SavedCanvasCloudState = SavedCanvasCloudState(),
        publish: SavedCanvasPublishState = SavedCanvasPublishState()
    ) {
        self.id = id
        self.userID = userID
        self.regionID = regionID
        self.info = info
        self.createdAtEpochMilliseconds = createdAtEpochMilliseconds
        self.updatedAtEpochMilliseconds = updatedAtEpochMilliseconds
        self.drawings = drawings
        self.cloud = cloud
        self.publish = publish
    }

    var name: String {
        info.title ?? ""
    }

    var notes: String {
        info.notes
    }

    var syncEnabled: Bool {
        cloud.syncEnabled
    }

    var cloudSyncDirty: Bool {
        cloud.cloudSyncDirty
    }

    var cloudVersion: Int? {
        cloud.cloudVersion
    }

    func normalizingLegacyPublishedSyncDeletion() -> SavedCanvas {
        guard cloud.deleteState == .softDeletedPublished else {
            return self
        }
        return SavedCanvas(
            id: id,
            userID: userID,
            regionID: regionID,
            info: info,
            createdAtEpochMilliseconds: createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: updatedAtEpochMilliseconds,
            drawings: drawings,
            cloud: SavedCanvasCloudState(
                syncEnabled: false,
                syncStatus: .localOnly,
                lastSyncAttemptAtEpochMilliseconds: cloud.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: cloud.lastSyncSucceededAtEpochMilliseconds
            ),
            publish: SavedCanvasPublishState()
        )
    }
}

private struct StoredCanvasRecord: Codable {
    let id: String
    let userID: String
    let regionID: String
    let name: String?
    let notes: String?
    let info: CanvasInfo?
    let createdAtEpochMilliseconds: Int64
    let updatedAtEpochMilliseconds: Int64
    let drawings: [MapDrawing]
    let cloud: StoredCanvasCloudState?
    let publish: StoredCanvasPublishState?

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "userId"
        case regionID = "regionId"
        case name
        case notes
        case info
        case createdAtEpochMilliseconds = "createdAtEpochMs"
        case updatedAtEpochMilliseconds = "updatedAtEpochMs"
        case drawings
        case cloud
        case publish
    }

    func toSavedCanvas() -> SavedCanvas {
        SavedCanvas(
            id: id,
            userID: userID,
            regionID: regionID,
            info: info ?? CanvasInfo(title: name, notes: notes ?? ""),
            createdAtEpochMilliseconds: createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: updatedAtEpochMilliseconds,
            drawings: drawings,
            cloud: cloud?.toSavedCanvasCloudState() ?? SavedCanvasCloudState(),
            publish: publish?.toSavedCanvasPublishState() ?? SavedCanvasPublishState()
        )
    }
}

private struct StoredCanvasCloudState: Codable {
    let syncEnabled: Bool?
    let cloudDocumentID: String?
    let cloudVersion: Int?
    let cloudSizeBytes: Int64?
    let ownerUserID: String?
    let owner: GeoJSONDocumentMemberUser?
    let permission: GeoJSONDocumentPermission?
    let restrictions: Set<String>?
    let shareToken: String?
    let directPermission: GeoJSONDocumentPermission?
    let cloudSyncDirty: Bool?
    let syncStatus: SavedCanvasCloudSyncStatus?
    let syncErrorCode: SavedCanvasCloudErrorCode?
    let syncErrorMessage: String?
    let lastSyncAttemptAtEpochMilliseconds: Int64?
    let lastSyncSucceededAtEpochMilliseconds: Int64?
    let deleteState: SavedCanvasCloudDeleteState?
    let restorableCloudDocumentID: String?
    let deletedAtEpochMilliseconds: Int64?

    enum CodingKeys: String, CodingKey {
        case syncEnabled
        case cloudDocumentID = "cloudDocumentId"
        case cloudVersion
        case cloudSizeBytes
        case ownerUserID = "ownerUserId"
        case owner
        case permission
        case restrictions
        case shareToken
        case directPermission
        case cloudSyncDirty
        case syncStatus
        case syncErrorCode
        case syncErrorMessage
        case lastSyncAttemptAtEpochMilliseconds = "lastSyncAttemptAtEpochMs"
        case lastSyncSucceededAtEpochMilliseconds = "lastSyncSucceededAtEpochMs"
        case deleteState
        case restorableCloudDocumentID = "restorableCloudDocumentId"
        case deletedAtEpochMilliseconds = "deletedAtEpochMs"
    }

    func toSavedCanvasCloudState() -> SavedCanvasCloudState {
        SavedCanvasCloudState(
            syncEnabled: syncEnabled ?? false,
            cloudDocumentID: cloudDocumentID,
            cloudVersion: cloudVersion,
            cloudSizeBytes: cloudSizeBytes,
            ownerUserID: ownerUserID,
            owner: owner,
            permission: permission,
            restrictions: restrictions ?? [],
            shareToken: shareToken,
            directPermission: directPermission,
            cloudSyncDirty: cloudSyncDirty ?? false,
            syncStatus: syncStatus ?? .localOnly,
            syncErrorCode: syncErrorCode,
            syncErrorMessage: syncErrorMessage,
            lastSyncAttemptAtEpochMilliseconds: lastSyncAttemptAtEpochMilliseconds,
            lastSyncSucceededAtEpochMilliseconds: lastSyncSucceededAtEpochMilliseconds,
            deleteState: deleteState ?? .none,
            restorableCloudDocumentID: restorableCloudDocumentID,
            deletedAtEpochMilliseconds: deletedAtEpochMilliseconds
        )
    }
}

private struct StoredCanvasPublishState: Codable {
    let publishedDocumentID: String?
    let publishedSlug: String?
    let publishedTitle: String?
    let publishedDescription: String?
    let publishedVisibility: String?
    let publishedModerationStatus: String?
    let publishedSourceVersion: Int?
    let publishedSizeBytes: Int64?
    let publishedBbox: [Double]?
    let publishedCentroid: [Double]?
    let publishedReportCount: Int?
    let publishedCreatedAt: String?
    let publishedUpdatedAt: String?

    enum CodingKeys: String, CodingKey {
        case publishedDocumentID = "publishedDocumentId"
        case publishedSlug
        case publishedTitle
        case publishedDescription
        case publishedVisibility
        case publishedModerationStatus
        case publishedSourceVersion
        case publishedSizeBytes
        case publishedBbox
        case publishedCentroid
        case publishedReportCount
        case publishedCreatedAt
        case publishedUpdatedAt
    }

    func toSavedCanvasPublishState() -> SavedCanvasPublishState {
        SavedCanvasPublishState(
            publishedDocumentID: publishedDocumentID,
            publishedSlug: publishedSlug,
            publishedTitle: publishedTitle,
            publishedDescription: publishedDescription,
            publishedVisibility: publishedVisibility.flatMap(GeoJSONPublishedVisibility.init(rawValue:)),
            publishedModerationStatus: publishedModerationStatus,
            publishedSourceVersion: publishedSourceVersion,
            publishedSizeBytes: publishedSizeBytes,
            publishedBoundingBox: GeoJSONBoundingBox(jsonValue: publishedBbox ?? []),
            publishedCentroid: GeoJSONCoordinate(jsonValue: publishedCentroid ?? []),
            publishedReportCount: publishedReportCount,
            publishedCreatedAt: publishedCreatedAt,
            publishedUpdatedAt: publishedUpdatedAt
        )
    }
}

func encodeSavedCanvases(_ canvases: [SavedCanvas], encoder: JSONEncoder = canvasJSONEncoder()) throws -> String {
    let records = canvases.map { canvas in
        StoredCanvasRecord(
            id: canvas.id,
            userID: canvas.userID,
            regionID: canvas.regionID,
            name: nil,
            notes: nil,
            info: canvas.info,
            createdAtEpochMilliseconds: canvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: canvas.updatedAtEpochMilliseconds,
            drawings: canvas.drawings,
            cloud: StoredCanvasCloudState(
                syncEnabled: canvas.cloud.syncEnabled,
                cloudDocumentID: canvas.cloud.cloudDocumentID,
                cloudVersion: canvas.cloud.cloudVersion,
                cloudSizeBytes: canvas.cloud.cloudSizeBytes,
                ownerUserID: canvas.cloud.ownerUserID,
                owner: canvas.cloud.owner,
                permission: canvas.cloud.permission,
                restrictions: canvas.cloud.restrictions,
                shareToken: canvas.cloud.shareToken,
                directPermission: canvas.cloud.directPermission,
                cloudSyncDirty: canvas.cloud.cloudSyncDirty,
                syncStatus: canvas.cloud.syncStatus,
                syncErrorCode: canvas.cloud.syncErrorCode,
                syncErrorMessage: canvas.cloud.syncErrorMessage,
                lastSyncAttemptAtEpochMilliseconds: canvas.cloud.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: canvas.cloud.lastSyncSucceededAtEpochMilliseconds,
                deleteState: canvas.cloud.deleteState,
                restorableCloudDocumentID: canvas.cloud.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: canvas.cloud.deletedAtEpochMilliseconds
            ),
            publish: StoredCanvasPublishState(
                publishedDocumentID: canvas.publish.publishedDocumentID,
                publishedSlug: canvas.publish.publishedSlug,
                publishedTitle: canvas.publish.publishedTitle,
                publishedDescription: canvas.publish.publishedDescription,
                publishedVisibility: canvas.publish.publishedVisibility?.rawValue,
                publishedModerationStatus: canvas.publish.publishedModerationStatus,
                publishedSourceVersion: canvas.publish.publishedSourceVersion,
                publishedSizeBytes: canvas.publish.publishedSizeBytes,
                publishedBbox: canvas.publish.publishedBoundingBox?.toList(),
                publishedCentroid: canvas.publish.publishedCentroid?.toList(),
                publishedReportCount: canvas.publish.publishedReportCount,
                publishedCreatedAt: canvas.publish.publishedCreatedAt,
                publishedUpdatedAt: canvas.publish.publishedUpdatedAt
            )
        )
    }
    let data = try encoder.encode(records)
    guard let json = String(data: data, encoding: .utf8) else {
        throw CocoaError(.fileWriteInapplicableStringEncoding)
    }
    return json
}

func decodeSavedCanvases(_ rawJSON: String, decoder: JSONDecoder = canvasJSONDecoder()) throws -> [SavedCanvas] {
    let records = try decoder.decode([StoredCanvasRecord].self, from: Data(rawJSON.utf8))
    return records.map { $0.toSavedCanvas().normalizingLegacyPublishedSyncDeletion() }
}

func loadAllSavedCanvasesFromEntries(
    _ entries: [String: String],
    userID: String,
    decoder: JSONDecoder = canvasJSONDecoder()
) -> [SavedCanvas] {
    let canvases = entries.compactMap { key, rawJSON -> [SavedCanvas]? in
        guard key.hasPrefix(CanvasRepository.filePrefix) else {
            return nil
        }
        return try? decodeSavedCanvases(rawJSON, decoder: decoder)
    }
    .flatMap { $0 }
    .filter { $0.userID == userID }

    return Dictionary(grouping: canvases, by: \.id)
        .values
        .compactMap { $0.max(by: { $0.updatedAtEpochMilliseconds < $1.updatedAtEpochMilliseconds }) }
        .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
}

func canvasJSONEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
}

func canvasJSONDecoder() -> JSONDecoder {
    JSONDecoder()
}

struct CanvasRepository {
    static let directoryName = "saved-canvases-v3"
    static let filePrefix = "saved_canvas_"

    private let fileManager: FileManager
    private let rootDirectoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        rootDirectoryURL: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        fileManager: FileManager = .default,
        encoder: JSONEncoder = canvasJSONEncoder(),
        decoder: JSONDecoder = canvasJSONDecoder()
    ) {
        self.rootDirectoryURL = rootDirectoryURL
        self.fileManager = fileManager
        self.encoder = encoder
        self.decoder = decoder
    }

    func loadCanvases(userID: String, regionID: String) throws -> [SavedCanvas] {
        let fileURL = fileURLForUserRegion(userID: userID, regionID: regionID)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }
        let rawJSON = try String(contentsOf: fileURL, encoding: .utf8)
        return try decodeSavedCanvases(rawJSON, decoder: decoder)
            .filter { $0.userID == userID && $0.regionID == regionID }
            .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
    }

    func loadAllCanvases(userID: String) throws -> [SavedCanvas] {
        let directoryURL = canvasesDirectoryURL()
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            return []
        }

        let fileURLs = try fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(Self.filePrefix) && $0.pathExtension == "json" }

        let keyValuePairs: [(String, String)] = fileURLs.compactMap { fileURL in
            guard let rawJSON = try? String(contentsOf: fileURL, encoding: .utf8) else {
                return nil
            }
            return (fileURL.lastPathComponent, rawJSON)
        }
        let entries = Dictionary(uniqueKeysWithValues: keyValuePairs)
        return loadAllSavedCanvasesFromEntries(entries, userID: userID, decoder: decoder)
    }

    func loadCanvas(userID: String, regionID: String, canvasID: String) throws -> SavedCanvas? {
        try loadCanvases(userID: userID, regionID: regionID)
            .first(where: { $0.id == canvasID })
    }

    func saveCanvas(
        _ canvas: SavedCanvas,
        previousCanvasID: String? = nil
    ) throws -> SavedCanvas {
        let canvases = try loadCanvases(userID: canvas.userID, regionID: canvas.regionID)
        let merged = mergeSavedCanvas(canvases, savedCanvas: canvas, previousCanvasID: previousCanvasID)
        try writeCanvases(merged, userID: canvas.userID, regionID: canvas.regionID)
        return canvas
    }

    func saveCanvas(
        userID: String,
        regionID: String,
        canvasID: String?,
        name: String,
        notes: String = "",
        drawings: [MapDrawing],
        now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) throws -> SavedCanvas {
        let existingCanvas: SavedCanvas?
        if let canvasID {
            existingCanvas = try loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID)
        } else {
            existingCanvas = nil
        }

        let savedCanvas: SavedCanvas
        if let existingCanvas {
            savedCanvas = SavedCanvas(
                id: existingCanvas.id,
                userID: existingCanvas.userID,
                regionID: existingCanvas.regionID,
                info: CanvasInfo(title: name, notes: notes),
                createdAtEpochMilliseconds: existingCanvas.createdAtEpochMilliseconds,
                updatedAtEpochMilliseconds: now,
                drawings: drawings,
                cloud: existingCanvas.cloud,
                publish: existingCanvas.publish
            )
        } else {
            savedCanvas = SavedCanvas(
                id: UUID().uuidString,
                userID: userID,
                regionID: regionID,
                info: CanvasInfo(title: name, notes: notes),
                createdAtEpochMilliseconds: now,
                updatedAtEpochMilliseconds: now,
                drawings: drawings
            )
        }

        return try saveCanvas(savedCanvas)
    }

    func deleteCanvas(userID: String, regionID: String, canvasID: String) throws {
        let remaining = try loadCanvases(userID: userID, regionID: regionID)
            .filter { $0.id != canvasID }
        try writeCanvases(remaining, userID: userID, regionID: regionID)
    }

    func deleteAllCanvases(userID: String) throws {
        let directoryURL = canvasesDirectoryURL()
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            return
        }
        let userFilePrefix = "\(Self.filePrefix)\(stableKeyPart(userID))_"
        let fileURLs = try fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
        for fileURL in fileURLs where fileURL.lastPathComponent.hasPrefix(userFilePrefix) {
            try fileManager.removeItem(at: fileURL)
        }
    }

    private func writeCanvases(_ canvases: [SavedCanvas], userID: String, regionID: String) throws {
        let fileURL = fileURLForUserRegion(userID: userID, regionID: regionID)
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let json = try encodeSavedCanvases(
            canvases.sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds },
            encoder: encoder
        )
        try json.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private func mergeSavedCanvas(
        _ canvases: [SavedCanvas],
        savedCanvas: SavedCanvas,
        previousCanvasID: String? = nil
    ) -> [SavedCanvas] {
        var candidateIDsToReplace = Set([savedCanvas.id])
        if let previousCanvasID = previousCanvasID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !previousCanvasID.isEmpty {
            candidateIDsToReplace.insert(previousCanvasID)
        }

        return (canvases
            .filter { !candidateIDsToReplace.contains($0.id) } + [savedCanvas])
            .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
    }

    private func canvasesDirectoryURL() -> URL {
        rootDirectoryURL.appendingPathComponent(Self.directoryName, isDirectory: true)
    }

    private func fileURLForUserRegion(userID: String, regionID: String) -> URL {
        canvasesDirectoryURL().appendingPathComponent(
            "\(Self.filePrefix)\(stableKeyPart(userID))_\(stableKeyPart(regionID)).json",
            isDirectory: false
        )
    }

    private func stableKeyPart(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
