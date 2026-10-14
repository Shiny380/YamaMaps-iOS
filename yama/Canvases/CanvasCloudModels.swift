import Foundation

enum CloudOnlyPlanSaveChoice: String, CaseIterable, Identifiable, Sendable {
    case updateCloud
    case createCopy

    var id: String { rawValue }

    var label: String {
        switch self {
        case .updateCloud: "Update cloud plan"
        case .createCopy: "Create local copy"
        }
    }
}

enum CanvasSaveIntent: Equatable, Sendable {
    case standard
    case updateCloudOnly(CloudOnlyPlanSource)
    case createCopy(syncToCloud: Bool)
}

enum CanvasSaveMode: Equatable, Sendable {
    case standard
    case cloudPlan
    case copyOnly

    var showsCloudOptions: Bool { self != .standard }
    var requiresCopy: Bool { self == .copyOnly }
}

func resolveCanvasSaveMode(
    savedCanvas: SavedCanvas?,
    cloudOnlyPlanSource: CloudOnlyPlanSource?
) -> CanvasSaveMode {
    if savedCanvas?.canEditCloudDocument == false ||
        cloudOnlyPlanSource?.summary.permission.canEditDocument == false {
        return .copyOnly
    }
    return cloudOnlyPlanSource == nil ? .standard : .cloudPlan
}

func resolveCanvasSaveIntent(
    savedCanvas: SavedCanvas? = nil,
    cloudOnlyPlanSource: CloudOnlyPlanSource?,
    choice: CloudOnlyPlanSaveChoice,
    syncCopyToCloud: Bool
) -> CanvasSaveIntent {
    let mode = resolveCanvasSaveMode(
        savedCanvas: savedCanvas,
        cloudOnlyPlanSource: cloudOnlyPlanSource
    )
    if mode.requiresCopy {
        return .createCopy(syncToCloud: syncCopyToCloud)
    }
    guard let cloudOnlyPlanSource else {
        return .standard
    }
    return switch choice {
    case .updateCloud: .updateCloudOnly(cloudOnlyPlanSource)
    case .createCopy: .createCopy(syncToCloud: syncCopyToCloud)
    }
}

enum SavedCanvasCloudSyncStatus: String, Equatable, Sendable, Codable {
    case localOnly = "LOCAL_ONLY"
    case clean = "CLEAN"
    case dirty = "DIRTY"
    case syncing = "SYNCING"
    case error = "ERROR"
    case outOfDate = "OUT_OF_DATE"
    case conflict = "CONFLICT"
}

enum SavedCanvasCloudErrorCode: String, Equatable, Sendable, Codable {
    case unauthorized = "UNAUTHORIZED"
    case invalidRequest = "INVALID_REQUEST"
    case notFound = "NOT_FOUND"
    case tooLarge = "TOO_LARGE"
    case serverError = "SERVER_ERROR"
    case networkError = "NETWORK_ERROR"
    case unknown = "UNKNOWN"
}

enum SavedCanvasCloudDeleteState: String, Equatable, Sendable, Codable {
    case none = "NONE"
    case softDeletedPublished = "SOFT_DELETED_PUBLISHED"
    case remoteMissing = "REMOTE_MISSING"
}

struct SavedCanvasCloudState: Equatable, Sendable, Codable {
    let syncEnabled: Bool
    let cloudDocumentID: String?
    let cloudVersion: Int?
    let cloudSizeBytes: Int64?
    let ownerUserID: String?
    let owner: GeoJSONDocumentMemberUser?
    /// Effective permission after combining direct ownership/membership and any share token.
    let permission: GeoJSONDocumentPermission?
    /// Effective capability restrictions for the current access path.
    let restrictions: Set<String>
    /// Remembered bearer token when this local plan still relies on link access.
    let shareToken: String?
    /// Direct owner/member permission retained only while a token provides stronger access.
    let directPermission: GeoJSONDocumentPermission?
    let cloudSyncDirty: Bool
    let syncStatus: SavedCanvasCloudSyncStatus
    let syncErrorCode: SavedCanvasCloudErrorCode?
    let syncErrorMessage: String?
    let lastSyncAttemptAtEpochMilliseconds: Int64?
    let lastSyncSucceededAtEpochMilliseconds: Int64?
    let deleteState: SavedCanvasCloudDeleteState
    let restorableCloudDocumentID: String?
    let deletedAtEpochMilliseconds: Int64?

    init(
        syncEnabled: Bool = false,
        cloudDocumentID: String? = nil,
        cloudVersion: Int? = nil,
        cloudSizeBytes: Int64? = nil,
        ownerUserID: String? = nil,
        owner: GeoJSONDocumentMemberUser? = nil,
        permission: GeoJSONDocumentPermission? = nil,
        restrictions: Set<String> = [],
        shareToken: String? = nil,
        directPermission: GeoJSONDocumentPermission? = nil,
        cloudSyncDirty: Bool = false,
        syncStatus: SavedCanvasCloudSyncStatus = .localOnly,
        syncErrorCode: SavedCanvasCloudErrorCode? = nil,
        syncErrorMessage: String? = nil,
        lastSyncAttemptAtEpochMilliseconds: Int64? = nil,
        lastSyncSucceededAtEpochMilliseconds: Int64? = nil,
        deleteState: SavedCanvasCloudDeleteState = .none,
        restorableCloudDocumentID: String? = nil,
        deletedAtEpochMilliseconds: Int64? = nil
    ) {
        self.syncEnabled = syncEnabled
        self.cloudDocumentID = cloudDocumentID
        self.cloudVersion = cloudVersion
        self.cloudSizeBytes = cloudSizeBytes
        self.ownerUserID = ownerUserID
        self.owner = owner
        self.permission = permission
        self.restrictions = restrictions
        self.shareToken = shareToken
        self.directPermission = directPermission
        self.cloudSyncDirty = cloudSyncDirty
        self.syncStatus = syncStatus
        self.syncErrorCode = syncErrorCode
        self.syncErrorMessage = syncErrorMessage
        self.lastSyncAttemptAtEpochMilliseconds = lastSyncAttemptAtEpochMilliseconds
        self.lastSyncSucceededAtEpochMilliseconds = lastSyncSucceededAtEpochMilliseconds
        self.deleteState = deleteState
        self.restorableCloudDocumentID = restorableCloudDocumentID
        self.deletedAtEpochMilliseconds = deletedAtEpochMilliseconds
    }
}

struct SavedCanvasPublishState: Equatable, Sendable, Codable {
    let publishedDocumentID: String?
    let publishedSlug: String?
    let publishedTitle: String?
    let publishedDescription: String?
    let publishedVisibility: GeoJSONPublishedVisibility?
    let publishedModerationStatus: String?
    let publishedSourceVersion: Int?
    let publishedSizeBytes: Int64?
    let publishedBoundingBox: GeoJSONBoundingBox?
    let publishedCentroid: GeoJSONCoordinate?
    let publishedReportCount: Int?
    let publishedCreatedAt: String?
    let publishedUpdatedAt: String?

    init(
        publishedDocumentID: String? = nil,
        publishedSlug: String? = nil,
        publishedTitle: String? = nil,
        publishedDescription: String? = nil,
        publishedVisibility: GeoJSONPublishedVisibility? = nil,
        publishedModerationStatus: String? = nil,
        publishedSourceVersion: Int? = nil,
        publishedSizeBytes: Int64? = nil,
        publishedBoundingBox: GeoJSONBoundingBox? = nil,
        publishedCentroid: GeoJSONCoordinate? = nil,
        publishedReportCount: Int? = nil,
        publishedCreatedAt: String? = nil,
        publishedUpdatedAt: String? = nil
    ) {
        self.publishedDocumentID = publishedDocumentID
        self.publishedSlug = publishedSlug
        self.publishedTitle = publishedTitle
        self.publishedDescription = publishedDescription
        self.publishedVisibility = publishedVisibility
        self.publishedModerationStatus = publishedModerationStatus
        self.publishedSourceVersion = publishedSourceVersion
        self.publishedSizeBytes = publishedSizeBytes
        self.publishedBoundingBox = publishedBoundingBox
        self.publishedCentroid = publishedCentroid
        self.publishedReportCount = publishedReportCount
        self.publishedCreatedAt = publishedCreatedAt
        self.publishedUpdatedAt = publishedUpdatedAt
    }

    var isPublished: Bool {
        publishedDocumentID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ||
            publishedSlug?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}
