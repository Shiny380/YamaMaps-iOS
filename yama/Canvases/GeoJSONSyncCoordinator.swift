import Foundation

enum GeoJSONSyncConflictAction: Sendable {
    case syncLocal
    case copyAndSync
    case overwriteLocal
    case overwriteCloud
}

struct GeoJSONSyncPromptAction: Equatable, Sendable {
    let action: GeoJSONSyncConflictAction
    let label: String
}

struct GeoJSONSyncConflictPrompt: Equatable, Sendable {
    let title: String
    let message: String
    let actions: [GeoJSONSyncPromptAction]
}

struct GeoJSONSyncReconcileResult: Equatable, Sendable {
    let canvases: [SavedCanvas]
    let downloadedDocumentCount: Int
    let remoteMissingCount: Int
    let outOfDateCount: Int
    let conflictCount: Int
    let revokedShareLinkCount: Int

    init(
        canvases: [SavedCanvas],
        downloadedDocumentCount: Int = 0,
        remoteMissingCount: Int = 0,
        outOfDateCount: Int = 0,
        conflictCount: Int = 0,
        revokedShareLinkCount: Int = 0
    ) {
        self.canvases = canvases
        self.downloadedDocumentCount = downloadedDocumentCount
        self.remoteMissingCount = remoteMissingCount
        self.outOfDateCount = outOfDateCount
        self.conflictCount = conflictCount
        self.revokedShareLinkCount = revokedShareLinkCount
    }

    var userMessage: String? {
        var parts: [String] = []
        if downloadedDocumentCount > 0 {
            parts.append(
                "Downloaded \(downloadedDocumentCount) cloud plan" +
                    (downloadedDocumentCount == 1 ? "" : "s")
            )
        }
        if remoteMissingCount > 0 {
            parts.append(
                "\(remoteMissingCount) missing cloud plan" +
                    (remoteMissingCount == 1 ? " was" : "s were") +
                    " kept locally"
            )
        }
        if revokedShareLinkCount == 1 {
            parts.append("This share link has expired or been revoked")
        } else if revokedShareLinkCount > 1 {
            parts.append("\(revokedShareLinkCount) shared plans are no longer accessible")
        }
        guard !parts.isEmpty else {
            return nil
        }
        return parts.joined(separator: ". ") + "."
    }
}

protocol SavedCanvasStoring {
    func loadAllCanvases(userID: String) throws -> [SavedCanvas]
    func loadCanvas(userID: String, regionID: String, canvasID: String) throws -> SavedCanvas?
    @discardableResult
    func saveCanvas(_ canvas: SavedCanvas, previousCanvasID: String?) throws -> SavedCanvas
    func deleteCanvas(userID: String, regionID: String, canvasID: String) throws
}

extension SavedCanvasStoring {
    func deleteCanvas(userID _: String, regionID _: String, canvasID _: String) throws {
        throw CocoaError(.featureUnsupported)
    }
}

protocol GeoJSONPrivateCloudDataSource {
    func listPrivateDocuments() async throws -> GeoJSONPrivateDocumentListResponse
    func downloadPrivateDocumentGeoJSON(documentID: String) async throws -> String
    func createPrivateDocument(geoJSON: String) async throws -> GeoJSONPrivateDocumentUpsertResponse
    func updatePrivateDocument(
        documentID: String,
        geoJSON: String,
        expectedVersion: Int?
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse
    func deletePrivateDocument(documentID: String, expectedVersion: Int?) async throws

    func getPrivateDocumentDetail(
        documentID: String,
        shareToken: String?
    ) async throws -> GeoJSONPrivateDocumentDetail

    func downloadPrivateDocumentGeoJSON(
        documentID: String,
        shareToken: String?
    ) async throws -> String

    func updatePrivateDocument(
        documentID: String,
        geoJSON: String,
        expectedVersion: Int?,
        shareToken: String?
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse
}

extension GeoJSONPrivateCloudDataSource {
    func getPrivateDocumentDetail(
        documentID _: String,
        shareToken _: String?
    ) async throws -> GeoJSONPrivateDocumentDetail {
        throw CocoaError(.featureUnsupported)
    }

    func downloadPrivateDocumentGeoJSON(
        documentID: String,
        shareToken: String?
    ) async throws -> String {
        guard shareToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false else {
            throw CocoaError(.featureUnsupported)
        }
        return try await downloadPrivateDocumentGeoJSON(documentID: documentID)
    }

    func updatePrivateDocument(
        documentID: String,
        geoJSON: String,
        expectedVersion: Int?,
        shareToken: String?
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        guard shareToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false else {
            throw CocoaError(.featureUnsupported)
        }
        return try await updatePrivateDocument(
            documentID: documentID,
            geoJSON: geoJSON,
            expectedVersion: expectedVersion
        )
    }
}

extension CanvasRepository: SavedCanvasStoring {}
extension GeoJSONCloudAPI: GeoJSONPrivateCloudDataSource {}

func toGeoJSONSyncConflictPrompt(savedCanvas: SavedCanvas) -> GeoJSONSyncConflictPrompt? {
    switch savedCanvas.cloud.syncStatus {
    case .outOfDate:
        GeoJSONSyncConflictPrompt(
            title: "Update available",
            message: "A newer cloud version is available for this plan. Sync to update this local copy.",
            actions: [
                GeoJSONSyncPromptAction(action: .syncLocal, label: "Sync")
            ]
        )
    case .conflict:
        GeoJSONSyncConflictPrompt(
            title: "Sync conflict",
            message: "This plan changed locally and in the cloud. Replace local changes, overwrite the cloud with this local version, or keep this local version as a separate plan before syncing the cloud version here.",
            actions: [
                GeoJSONSyncPromptAction(action: .overwriteLocal, label: "Overwrite local"),
                GeoJSONSyncPromptAction(action: .overwriteCloud, label: "Overwrite cloud"),
                GeoJSONSyncPromptAction(action: .copyAndSync, label: "Copy and sync")
            ].filter { $0.action != .copyAndSync || savedCanvas.canCopyOrExportCloudDocument }
        )
    default:
        nil
    }
}

@MainActor
final class GeoJSONSyncCoordinator {
    typealias NowProvider = @Sendable () -> Int64
    typealias UUIDProvider = @Sendable () -> String
    typealias TaskScheduler = @Sendable (_ operation: @escaping @Sendable () async -> Void) -> Void
    typealias ChangeTokenHandler = @MainActor @Sendable (_ value: Int64) -> Void
    typealias ShareLinkAccessLostHandler = @MainActor @Sendable (_ canvasID: String, _ documentID: String) -> Void

    private let canvasStore: any SavedCanvasStoring
    private let cloudDataSource: any GeoJSONPrivateCloudDataSource
    private let remoteCacheStore: GeoJSONRemoteCacheStore
    private let scheduleTask: TaskScheduler
    private let nowProvider: NowProvider
    private let uuidProvider: UUIDProvider
    private let onChangeToken: ChangeTokenHandler?
    private let onShareLinkAccessLost: ShareLinkAccessLostHandler?
    private var changeToken: Int64 = 0

    private struct RemoteAccessResolution {
        let canvas: SavedCanvas
        let remote: GeoJSONPrivateDocumentListItem?
    }

    init(
        canvasStore: any SavedCanvasStoring,
        cloudDataSource: any GeoJSONPrivateCloudDataSource,
        remoteCacheStore: GeoJSONRemoteCacheStore = .standard,
        scheduleTask: @escaping TaskScheduler = { operation in
            Task {
                await operation()
            }
        },
        nowProvider: @escaping NowProvider = { Int64(Date().timeIntervalSince1970 * 1_000) },
        uuidProvider: @escaping UUIDProvider = { UUID().uuidString },
        onChangeToken: ChangeTokenHandler? = nil,
        onShareLinkAccessLost: ShareLinkAccessLostHandler? = nil
    ) {
        self.canvasStore = canvasStore
        self.cloudDataSource = cloudDataSource
        self.remoteCacheStore = remoteCacheStore
        self.scheduleTask = scheduleTask
        self.nowProvider = nowProvider
        self.uuidProvider = uuidProvider
        self.onChangeToken = onChangeToken
        self.onShareLinkAccessLost = onShareLinkAccessLost
    }

    func changeTokenValue() -> Int64 {
        changeToken
    }

    func reconcileLibraryCanvases(
        userID: String,
        regionCandidates: [MapRegionBoundsCandidate] = []
    ) async throws -> GeoJSONSyncReconcileResult {
        let remoteDocumentsResponse = try await cloudDataSource.listPrivateDocuments()
        let remoteDocuments = remoteDocumentsResponse.documents
        let remoteByID = Dictionary(uniqueKeysWithValues: remoteDocuments.map { ($0.documentID, $0) })
        let localCanvases = try canvasStore.loadAllCanvases(userID: userID)

        var remoteMissingCount = 0
        var outOfDateCount = 0
        var conflictCount = 0
        var revokedShareLinkCount = 0
        var changed = false

        for canvas in localCanvases {
            guard canvas.cloud.syncEnabled else {
                let normalized = normalizeLocalOnlyCanvas(canvas)
                if normalized != canvas {
                    try persistCanvas(normalized)
                    changed = true
                }
                continue
            }

            guard let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
                let normalized = normalizePendingSyncCanvas(canvas)
                if normalized != canvas {
                    try persistCanvas(normalized)
                    changed = true
                }
                continue
            }

            let shareToken = canvas.cloud.shareToken?.trimmedNonEmpty
            var reconciled: SavedCanvas?

            if shareToken == nil {
                if let remote = remoteByID[documentID] {
                    reconciled = reconcileCanvasAgainstRemote(canvas, remote: remote)
                } else {
                    remoteMissingCount += 1
                    reconciled = convertToRemoteMissingLocalCanvas(canvas)
                }
            } else if let directRemote = remoteByID[documentID] {
                do {
                    let tokenDetail = try await cloudDataSource.getPrivateDocumentDetail(
                        documentID: documentID,
                        shareToken: shareToken
                    )
                    let tokenRemote = tokenDetail.toPrivateDocumentListItem()
                    if tokenRemote.permission.accessRank > directRemote.permission.accessRank {
                        let accessCanvas = canvas.withCloudState {
                            SavedCanvasCloudState(
                                syncEnabled: $0.syncEnabled,
                                cloudDocumentID: $0.cloudDocumentID,
                                cloudVersion: $0.cloudVersion,
                                cloudSizeBytes: $0.cloudSizeBytes,
                                ownerUserID: tokenDetail.ownerUserID,
                                owner: tokenDetail.owner,
                                permission: tokenRemote.permission,
                                restrictions: tokenRemote.restrictions,
                                shareToken: shareToken,
                                directPermission: directRemote.permission,
                                cloudSyncDirty: $0.cloudSyncDirty,
                                syncStatus: $0.syncStatus,
                                syncErrorCode: $0.syncErrorCode,
                                syncErrorMessage: $0.syncErrorMessage,
                                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                                deleteState: $0.deleteState,
                                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
                            )
                        }
                        reconciled = reconcileCanvasAgainstRemote(accessCanvas, remote: tokenRemote)
                    } else {
                        let directCanvas = canvas.clearingShareLinkAccess(
                        permission: directRemote.permission,
                        restrictions: directRemote.restrictions
                    )
                        reconciled = reconcileCanvasAgainstRemote(directCanvas, remote: directRemote)
                    }
                } catch let error as GeoJSONHTTPError where error.isDefinitiveShareLinkAccessFailure {
                    let directCanvas = canvas.clearingShareLinkAccess(
                        permission: directRemote.permission,
                        restrictions: directRemote.restrictions
                    )
                    reconciled = reconcileCanvasAgainstRemote(directCanvas, remote: directRemote)
                } catch let error as GeoJSONHTTPError where error.isNetworkFailure {
                    let effectivePermission = canvas.effectiveCloudPermission.accessRank > directRemote.permission.accessRank
                        ? canvas.effectiveCloudPermission
                        : directRemote.permission
                    let accessCanvas = canvas.withCloudState {
                        SavedCanvasCloudState(
                            syncEnabled: $0.syncEnabled,
                            cloudDocumentID: $0.cloudDocumentID,
                            cloudVersion: $0.cloudVersion,
                            cloudSizeBytes: $0.cloudSizeBytes,
                            ownerUserID: $0.ownerUserID,
                            owner: $0.owner,
                            permission: effectivePermission,
                            restrictions: $0.restrictions,
                            shareToken: shareToken,
                            directPermission: directRemote.permission,
                            cloudSyncDirty: $0.cloudSyncDirty,
                            syncStatus: $0.syncStatus,
                            syncErrorCode: $0.syncErrorCode,
                            syncErrorMessage: $0.syncErrorMessage,
                            lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                            lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                            deleteState: $0.deleteState,
                            restorableCloudDocumentID: $0.restorableCloudDocumentID,
                            deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
                        )
                    }
                    reconciled = reconcileCanvasAgainstRemote(
                        accessCanvas,
                        remote: directRemote.withPermission(effectivePermission)
                    )
                }
            } else {
                do {
                    let detail = try await cloudDataSource.getPrivateDocumentDetail(
                        documentID: documentID,
                        shareToken: shareToken
                    )
                    let tokenRemote = detail.toPrivateDocumentListItem()
                    let accessCanvas = canvas.withCloudState {
                        SavedCanvasCloudState(
                            syncEnabled: $0.syncEnabled,
                            cloudDocumentID: $0.cloudDocumentID,
                            cloudVersion: $0.cloudVersion,
                            cloudSizeBytes: $0.cloudSizeBytes,
                            ownerUserID: detail.ownerUserID,
                            owner: detail.owner,
                            permission: tokenRemote.permission,
                            restrictions: tokenRemote.restrictions,
                            shareToken: shareToken,
                            directPermission: nil,
                            cloudSyncDirty: $0.cloudSyncDirty,
                            syncStatus: $0.syncStatus,
                            syncErrorCode: $0.syncErrorCode,
                            syncErrorMessage: $0.syncErrorMessage,
                            lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                            lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                            deleteState: $0.deleteState,
                            restorableCloudDocumentID: $0.restorableCloudDocumentID,
                            deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
                        )
                    }
                    reconciled = reconcileCanvasAgainstRemote(accessCanvas, remote: tokenRemote)
                } catch let error as GeoJSONHTTPError where error.isNetworkFailure {
                    reconciled = canvas
                } catch let error as GeoJSONHTTPError where error.isDefinitiveShareLinkAccessFailure {
                    try removeRevokedShareLinkCanvas(canvas, bumpToken: false)
                    revokedShareLinkCount += 1
                    changed = true
                }
            }

            if let reconciled {
                if reconciled.cloud.syncStatus == .outOfDate {
                    outOfDateCount += 1
                } else if reconciled.cloud.syncStatus == .conflict {
                    conflictCount += 1
                }
                if reconciled != canvas {
                    try persistCanvas(reconciled)
                    changed = true
                }
            }
        }

        let existingRemoteCache = (try? remoteCacheStore.load(userID: userID)) ?? .empty
        let updatedRemoteCache = updatedGeoJSONRemoteCache(
            existing: existingRemoteCache,
            summaries: remoteDocuments,
            candidates: regionCandidates
        )
        if updatedRemoteCache != existingRemoteCache {
            try remoteCacheStore.save(updatedRemoteCache, userID: userID)
        }

        if changed {
            bumpChangeToken()
        }

        return GeoJSONSyncReconcileResult(
            canvases: try canvasStore.loadAllCanvases(userID: userID),
            downloadedDocumentCount: 0,
            remoteMissingCount: remoteMissingCount,
            outOfDateCount: outOfDateCount,
            conflictCount: conflictCount,
            revokedShareLinkCount: revokedShareLinkCount
        )
    }

    private func reconcileCanvasAgainstRemote(
        _ canvas: SavedCanvas,
        remote: GeoJSONPrivateDocumentListItem
    ) -> SavedCanvas {
        let reconciled: SavedCanvas
        if canvas.cloud.cloudVersion == nil {
            reconciled = markDirtyPendingSync(canvas, remote: remote)
        } else if let localVersion = canvas.cloud.cloudVersion, remote.version > localVersion {
            reconciled = canvas.cloud.cloudSyncDirty
                ? markConflict(canvas, remote: remote)
                : markOutOfDate(canvas, remote: remote)
        } else if remote.version == canvas.cloud.cloudVersion, canvas.cloud.cloudSyncDirty {
            reconciled = markDirtyPendingSync(canvas, remote: remote)
        } else {
            reconciled = markClean(canvas, remote: remote)
        }
        return reconciled.withPublishedSlug(remote.publishedSlug)
    }

    func cloudOnlyPlans(userID: String) throws -> [GeoJSONRemoteCacheEntry] {
        let localDocumentIDs = Set(try canvasStore.loadAllCanvases(userID: userID).compactMap {
            $0.cloud.cloudDocumentID?.trimmedNonEmpty
        })
        return try remoteCacheStore.load(userID: userID).entries.filter {
            !localDocumentIDs.contains($0.summary.documentID)
        }
    }

    func openShareLink(
        userID: String,
        link: PendingGeoJSONShareLink
    ) async throws -> SavedCanvas {
        let existingCanvases = try canvasStore.loadAllCanvases(userID: userID)
        let matchingCanvases = existingCanvases.filter {
            $0.cloud.cloudDocumentID?.trimmedNonEmpty == link.documentID || $0.id == link.documentID
        }
        let existing = matchingCanvases.max {
            $0.updatedAtEpochMilliseconds < $1.updatedAtEpochMilliseconds
        }

        let detail: GeoJSONPrivateDocumentDetail
        var confirmedDirectRemote: GeoJSONPrivateDocumentListItem? = nil
        do {
            detail = try await cloudDataSource.getPrivateDocumentDetail(
                documentID: link.documentID,
                shareToken: link.token
            )
        } catch let error as GeoJSONHTTPError where error.isNetworkFailure {
            if let existing {
                let alreadyUsesThisToken = existing.cloud.shareToken?.trimmedNonEmpty == link.token
                let directPermission = existing.cloud.directPermission ??
                    (existing.cloud.shareToken == nil ? existing.effectiveCloudPermission : nil)
                let directAccessAlreadySufficient = (directPermission?.accessRank ?? 0) >= GeoJSONDocumentPermission.editor.accessRank
                if alreadyUsesThisToken || directAccessAlreadySufficient {
                    return existing
                }
            }
            throw error
        } catch let error as GeoJSONHTTPError where error.isDefinitiveShareLinkAccessFailure {
            let directLookup = try? await cloudDataSource.listPrivateDocuments()
            confirmedDirectRemote = directLookup?.documents.first {
                $0.documentID == link.documentID
            }
            if confirmedDirectRemote != nil {
                detail = try await cloudDataSource.getPrivateDocumentDetail(
                    documentID: link.documentID,
                    shareToken: nil
                )
            } else {
                if let existing,
                   existing.cloud.shareToken?.trimmedNonEmpty == link.token,
                   directLookup != nil {
                    try removeRevokedShareLinkCanvas(existing)
                }
                throw error
            }
        }

        let listedDirectResponse: GeoJSONPrivateDocumentListResponse?
        if confirmedDirectRemote == nil {
            listedDirectResponse = try? await cloudDataSource.listPrivateDocuments()
        } else {
            listedDirectResponse = nil
        }
        let listedDirectRemote = confirmedDirectRemote ?? listedDirectResponse?.documents.first {
            $0.documentID == link.documentID
        }
        let directPermission: GeoJSONDocumentPermission?
        if detail.ownerUserID == userID || detail.permission == .manager {
            directPermission = .manager
        } else {
            directPermission = listedDirectRemote?.permission
        }

        let keepToken = directPermission == nil || detail.permission.accessRank > (directPermission?.accessRank ?? 0)
        let effectivePermission = keepToken ? detail.permission : (directPermission ?? detail.permission)
        let remoteSummary = detail.toPrivateDocumentListItem().withPermission(effectivePermission)
        let now = nowProvider()

        let baseCloud = existing?.cloud ?? SavedCanvasCloudState()
        let accessCloud = SavedCanvasCloudState(
            syncEnabled: true,
            cloudDocumentID: detail.documentID,
            cloudVersion: baseCloud.cloudVersion,
            cloudSizeBytes: detail.sizeBytes,
            ownerUserID: detail.ownerUserID,
            owner: detail.owner,
            permission: effectivePermission,
            restrictions: detail.restrictions,
            shareToken: keepToken ? link.token : nil,
            directPermission: keepToken ? directPermission : nil,
            cloudSyncDirty: baseCloud.cloudSyncDirty,
            syncStatus: baseCloud.syncStatus,
            syncErrorCode: baseCloud.syncErrorCode,
            syncErrorMessage: baseCloud.syncErrorMessage,
            lastSyncAttemptAtEpochMilliseconds: baseCloud.lastSyncAttemptAtEpochMilliseconds,
            lastSyncSucceededAtEpochMilliseconds: baseCloud.lastSyncSucceededAtEpochMilliseconds,
            deleteState: .none,
            restorableCloudDocumentID: nil,
            deletedAtEpochMilliseconds: nil
        )

        let opened: SavedCanvas
        if let existing, existing.cloud.cloudSyncDirty {
            opened = reconcileCanvasAgainstRemote(
                existing.withCloudState { _ in accessCloud },
                remote: remoteSummary
            )
        } else {
            let payload = try DrawingGeoJSONBridge.importRemotePrivateGeoJSON(
                detail.geoJSON,
                fallbackRegionID: existing?.regionID
            )
            opened = SavedCanvas(
                id: existing?.id ?? detail.documentID,
                userID: userID,
                regionID: payload.regionID,
                info: payload.info,
                createdAtEpochMilliseconds: existing?.createdAtEpochMilliseconds ?? now,
                updatedAtEpochMilliseconds: now,
                drawings: payload.drawings,
                cloud: SavedCanvasCloudState(
                    syncEnabled: true,
                    cloudDocumentID: detail.documentID,
                    cloudVersion: detail.version,
                    cloudSizeBytes: detail.sizeBytes,
                    ownerUserID: detail.ownerUserID,
                    owner: detail.owner,
                    permission: effectivePermission,
                    restrictions: detail.restrictions,
                    shareToken: keepToken ? link.token : nil,
                    directPermission: keepToken ? directPermission : nil,
                    cloudSyncDirty: false,
                    syncStatus: .clean,
                    syncErrorCode: nil,
                    syncErrorMessage: nil,
                    lastSyncAttemptAtEpochMilliseconds: baseCloud.lastSyncAttemptAtEpochMilliseconds,
                    lastSyncSucceededAtEpochMilliseconds: now,
                    deleteState: .none,
                    restorableCloudDocumentID: nil,
                    deletedAtEpochMilliseconds: nil
                ),
                publish: existing?.publish ?? SavedCanvasPublishState()
            ).withPublishedSlug(detail.publishedSlug)
        }

        for duplicate in matchingCanvases where duplicate.id != opened.id || duplicate.regionID != opened.regionID {
            try canvasStore.deleteCanvas(
                userID: userID,
                regionID: duplicate.regionID,
                canvasID: duplicate.id
            )
        }
        if let existing, existing.regionID != opened.regionID {
            try canvasStore.deleteCanvas(
                userID: userID,
                regionID: existing.regionID,
                canvasID: existing.id
            )
        }

        try persistCanvas(opened)
        return opened
    }

    func loadCloudOnlyPlanPayload(
        summary: GeoJSONPrivateDocumentListItem,
        fallbackRegionID: String?,
        shareToken: String? = nil
    ) async throws -> ImportedCanvasPayload {
        let geoJSON = try await cloudDataSource.downloadPrivateDocumentGeoJSON(
            documentID: summary.documentID,
            shareToken: shareToken
        )
        return try DrawingGeoJSONBridge.importRemotePrivateGeoJSON(
            geoJSON,
            fallbackRegionID: fallbackRegionID
        )
    }

    func restoreCloudOnlyPlan(
        userID: String,
        summary: GeoJSONPrivateDocumentListItem
    ) async throws -> SavedCanvas {
        if let existing = try canvasStore.loadAllCanvases(userID: userID).first(where: {
            $0.cloud.cloudDocumentID?.trimmedNonEmpty == summary.documentID
        }) {
            return existing
        }
        let restored = try await downloadMissingRemoteDocument(userID: userID, remote: summary)
        try persistCanvas(restored)
        return restored
    }

    func createCanvasCopyAndScheduleSync(
        userID: String,
        source: SavedCanvas,
        name: String,
        enableSync: Bool
    ) throws -> SavedCanvas {
        guard source.canCopyOrExportCloudDocument else {
            throw GeoJSONSharedPlanError.copyRestricted
        }
        let now = nowProvider()
        let copied = SavedCanvas(
            id: uuidProvider(),
            userID: userID,
            regionID: source.regionID,
            info: CanvasInfo(title: name, notes: source.notes),
            createdAtEpochMilliseconds: now,
            updatedAtEpochMilliseconds: now,
            drawings: source.drawings,
            cloud: enableSync
                ? SavedCanvasCloudState(
                    syncEnabled: true,
                    cloudSyncDirty: true,
                    syncStatus: .dirty
                )
                : SavedCanvasCloudState(),
            publish: SavedCanvasPublishState()
        )
        try persistCanvas(copied)
        if copied.cloud.syncEnabled {
            scheduleSync(userID: userID, regionID: copied.regionID, canvasID: copied.id)
        }
        return copied
    }

    func saveCanvasAndScheduleSync(
        userID: String,
        regionID: String,
        canvasID: String?,
        name: String,
        notes: String = "",
        drawings: [MapDrawing],
        syncNewCanvas: Bool = false
    ) async throws -> SavedCanvas {
        let existingCanvas = try canvasID.flatMap {
            try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: $0)
        }
        let now = nowProvider()
        let savedCanvas: SavedCanvas
        if let existingCanvas {
            if existingCanvas.canEditCloudDocument {
                savedCanvas = SavedCanvas(
                    id: existingCanvas.id,
                    userID: existingCanvas.userID,
                    regionID: existingCanvas.regionID,
                    info: CanvasInfo(title: name, notes: notes),
                    createdAtEpochMilliseconds: existingCanvas.createdAtEpochMilliseconds,
                    updatedAtEpochMilliseconds: now,
                    drawings: drawings,
                    cloud: existingCanvas.cloud.markLocalSave(),
                    publish: existingCanvas.publish
                )
            } else {
                guard existingCanvas.canCopyOrExportCloudDocument else {
                    throw GeoJSONSharedPlanError.copyRestricted
                }
                savedCanvas = SavedCanvas(
                    id: uuidProvider(),
                    userID: userID,
                    regionID: regionID,
                    info: CanvasInfo(title: name, notes: notes),
                    createdAtEpochMilliseconds: now,
                    updatedAtEpochMilliseconds: now,
                    drawings: drawings,
                    cloud: syncNewCanvas
                        ? SavedCanvasCloudState(
                            syncEnabled: true,
                            cloudSyncDirty: true,
                            syncStatus: .dirty
                        )
                        : SavedCanvasCloudState()
                )
            }
        } else {
            savedCanvas = SavedCanvas(
                id: uuidProvider(),
                userID: userID,
                regionID: regionID,
                info: CanvasInfo(title: name, notes: notes),
                createdAtEpochMilliseconds: now,
                updatedAtEpochMilliseconds: now,
                drawings: drawings,
                cloud: syncNewCanvas
                    ? SavedCanvasCloudState(
                        syncEnabled: true,
                        cloudSyncDirty: true,
                        syncStatus: .dirty
                    )
                    : SavedCanvasCloudState()
            )
        }
        try persistCanvas(savedCanvas)
        if savedCanvas.cloud.syncEnabled {
            scheduleSync(userID: userID, regionID: regionID, canvasID: savedCanvas.id)
        }
        return savedCanvas
    }

    func saveCloudOnlyCanvasAndScheduleSync(
        userID: String,
        regionID: String,
        source: CloudOnlyPlanSource,
        name: String,
        notes: String,
        drawings: [MapDrawing]
    ) throws -> SavedCanvas {
        let now = nowProvider()
        guard source.summary.permission.canEditDocument else {
            throw GeoJSONSharedPlanError.readOnly
        }
        let savedCanvas = SavedCanvas(
            id: uuidProvider(),
            userID: userID,
            regionID: regionID,
            info: CanvasInfo(title: name, notes: notes),
            createdAtEpochMilliseconds: now,
            updatedAtEpochMilliseconds: now,
            drawings: drawings,
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: source.summary.documentID,
                cloudVersion: source.summary.version,
                cloudSizeBytes: source.summary.sizeBytes,
                ownerUserID: source.summary.ownerUserID,
                owner: source.summary.owner,
                permission: source.summary.permission,
                restrictions: source.summary.restrictions,
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        )
        try persistCanvas(savedCanvas)
        scheduleSync(userID: userID, regionID: regionID, canvasID: savedCanvas.id)
        return savedCanvas
    }

    func enableSync(userID: String, regionID: String, canvasID: String) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        if canvas.cloud.syncEnabled && canvas.cloud.syncStatus == .clean {
            return canvas
        }
        let updated = canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: $0.syncEnabled ? $0.cloudDocumentID : nil,
                cloudVersion: $0.syncEnabled ? $0.cloudVersion : nil,
                cloudSizeBytes: $0.syncEnabled ? $0.cloudSizeBytes : nil,
                ownerUserID: $0.syncEnabled ? $0.ownerUserID : nil,
                owner: $0.syncEnabled ? $0.owner : nil,
                permission: $0.syncEnabled ? $0.permission : nil,
                restrictions: $0.syncEnabled ? $0.restrictions : [],
                shareToken: $0.syncEnabled ? $0.shareToken : nil,
                directPermission: $0.syncEnabled ? $0.directPermission : nil,
                cloudSyncDirty: true,
                syncStatus: .dirty,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.syncEnabled ? $0.deleteState : .none,
                restorableCloudDocumentID: nil,
                deletedAtEpochMilliseconds: $0.syncEnabled ? $0.deletedAtEpochMilliseconds : nil
            )
        }
        try persistCanvas(updated)
        scheduleSync(userID: userID, regionID: regionID, canvasID: updated.id)
        return updated
    }

    func disableSync(userID: String, regionID: String, canvasID: String) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        guard let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
            return try persistAndReturn(normalizeLocalOnlyCanvas(canvas))
        }
        guard !canvas.isSharedPlan else {
            throw GeoJSONSharedPlanError.useLeavePlan
        }

        do {
            try await cloudDataSource.deletePrivateDocument(
                documentID: documentID,
                expectedVersion: canvas.cloud.cloudVersion
            )
            try remoteCacheStore.remove(userID: userID, documentID: documentID)
            let updated = normalizeLocalOnlyCanvas(
                canvas.copying(publish: SavedCanvasPublishState())
            )
            return try persistAndReturn(updated)
        } catch {
            try persistCanvas(
                canvas.withCloudState {
                    SavedCanvasCloudState(
                        syncEnabled: $0.syncEnabled,
                        cloudDocumentID: $0.cloudDocumentID,
                        cloudVersion: $0.cloudVersion,
                        cloudSizeBytes: $0.cloudSizeBytes,
                ownerUserID: $0.ownerUserID,
                owner: $0.owner,
                permission: $0.permission,
                        restrictions: $0.restrictions,
                        shareToken: $0.shareToken,
                        directPermission: $0.directPermission,
                        cloudSyncDirty: $0.cloudSyncDirty,
                        syncStatus: .error,
                        syncErrorCode: error.toSavedCanvasCloudErrorCode(),
                        syncErrorMessage: error.localizedDescription,
                        lastSyncAttemptAtEpochMilliseconds: nowProvider(),
                        lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                        deleteState: $0.deleteState,
                        restorableCloudDocumentID: $0.restorableCloudDocumentID,
                        deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
                    )
                }
            )
            throw error
        }
    }

    func retrySync(userID: String, regionID: String, canvasID: String) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        guard canvas.cloud.syncEnabled else {
            return canvas
        }
        return try await syncCanvas(userID: userID, regionID: regionID, canvasID: canvasID)
    }

    func applyAvailableUpdate(
        userID: String,
        regionID: String,
        canvasID: String
    ) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(
            userID: userID,
            regionID: regionID,
            canvasID: canvasID
        ) else {
            return nil
        }
        return try await applyAvailableUpdate(canvas)
    }

    private func applyAvailableUpdate(_ canvas: SavedCanvas) async throws -> SavedCanvas {
        guard canvas.cloud.syncEnabled,
              canvas.cloud.syncStatus == .outOfDate else {
            return canvas
        }
        guard canvas.cloud.cloudDocumentID?.trimmedNonEmpty != nil else {
            return canvas
        }

        let access = try await resolveCurrentRemoteAccess(canvas)
        guard let remote = access.remote else {
            if canvas.cloud.shareToken?.trimmedNonEmpty != nil {
                try removeRevokedShareLinkCanvas(canvas)
                throw GeoJSONShareLinkUnavailableError()
            }
            return try persistAndReturn(convertToRemoteMissingLocalCanvas(canvas))
        }
        let accessCanvas = access.canvas

        if accessCanvas.cloud.cloudSyncDirty {
            return try persistAndReturn(markConflict(accessCanvas, remote: remote))
        }

        if let localVersion = accessCanvas.cloud.cloudVersion,
           remote.version <= localVersion {
            return try persistAndReturn(markClean(accessCanvas, remote: remote))
        }

        return try await overwriteLocalWithRemote(canvas: accessCanvas, remote: remote)
    }

    func resolveConflict(
        userID: String,
        regionID: String,
        canvasID: String,
        action: GeoJSONSyncConflictAction
    ) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        if action == .syncLocal {
            return try await applyAvailableUpdate(canvas)
        }
        guard canvas.cloud.cloudDocumentID?.trimmedNonEmpty != nil else {
            return canvas
        }

        let access = try await resolveCurrentRemoteAccess(canvas)
        guard let remote = access.remote else {
            if canvas.cloud.shareToken?.trimmedNonEmpty != nil {
                try removeRevokedShareLinkCanvas(canvas)
                throw GeoJSONShareLinkUnavailableError()
            }
            return try persistAndReturn(convertToRemoteMissingLocalCanvas(canvas))
        }
        let accessCanvas = access.canvas

        switch action {
        case .syncLocal:
            return accessCanvas
        case .overwriteLocal:
            return try await overwriteLocalWithRemote(canvas: accessCanvas, remote: remote)
        case .copyAndSync:
            guard remote.canCopyOrExport else {
                throw GeoJSONSharedPlanError.copyRestricted
            }
            try saveLocalConflictCopy(accessCanvas)
            return try await overwriteLocalWithRemote(canvas: accessCanvas, remote: remote)
        case .overwriteCloud:
            let updated = accessCanvas.withCloudState {
                SavedCanvasCloudState(
                    syncEnabled: $0.syncEnabled,
                    cloudDocumentID: $0.cloudDocumentID,
                    cloudVersion: $0.cloudVersion,
                    cloudSizeBytes: $0.cloudSizeBytes,
                    ownerUserID: $0.ownerUserID,
                    owner: $0.owner,
                    permission: $0.permission,
                    restrictions: $0.restrictions,
                    shareToken: $0.shareToken,
                    directPermission: $0.directPermission,
                    cloudSyncDirty: true,
                    syncStatus: .dirty,
                    syncErrorCode: nil,
                    syncErrorMessage: nil,
                    lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                    lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                    deleteState: $0.deleteState,
                    restorableCloudDocumentID: $0.restorableCloudDocumentID,
                    deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
                )
            }
            try persistCanvas(updated)
            return try await syncExistingCanvas(
                canvas: updated,
                ignoreRemoteVersionConflict: true
            )
        }
    }

    private func scheduleSync(userID: String, regionID: String, canvasID: String) {
        scheduleTask { [weak self] in
            guard let self else {
                return
            }
            _ = try? await self.syncCanvas(userID: userID, regionID: regionID, canvasID: canvasID)
        }
    }

    private func syncCanvas(
        userID: String,
        regionID: String,
        canvasID: String,
        ignoreRemoteVersionConflict: Bool = false
    ) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        guard canvas.cloud.syncEnabled else {
            return canvas
        }
        if canvas.cloud.cloudDocumentID?.trimmedNonEmpty == nil {
            return try await syncNewCanvas(canvas)
        }
        return try await syncExistingCanvas(
            canvas: canvas,
            ignoreRemoteVersionConflict: ignoreRemoteVersionConflict
        )
    }

    private func syncNewCanvas(_ canvas: SavedCanvas) async throws -> SavedCanvas {
        try await performCloudUpsert(
            canvas: canvas,
            executeRequest: { [cloudDataSource] payload in
                try await cloudDataSource.createPrivateDocument(geoJSON: payload)
            },
            bumpBeforeReschedule: true
        )
    }

    private func syncExistingCanvas(
        canvas: SavedCanvas,
        ignoreRemoteVersionConflict: Bool
    ) async throws -> SavedCanvas {
        guard let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
            return canvas
        }

        let access = try await resolveCurrentRemoteAccess(canvas)
        guard let remote = access.remote else {
            if canvas.cloud.shareToken?.trimmedNonEmpty != nil {
                try removeRevokedShareLinkCanvas(canvas)
                throw GeoJSONShareLinkUnavailableError()
            }
            return try persistAndReturn(convertToRemoteMissingLocalCanvas(canvas))
        }
        let accessCanvas = access.canvas

        if let localVersion = accessCanvas.cloud.cloudVersion,
           !ignoreRemoteVersionConflict,
           remote.version > localVersion {
            let conflicted = accessCanvas.cloud.cloudSyncDirty
                ? markConflict(accessCanvas, remote: remote)
                : markOutOfDate(accessCanvas, remote: remote)
            return try persistAndReturn(conflicted)
        }

        if !accessCanvas.cloud.cloudSyncDirty,
           accessCanvas.cloud.cloudVersion == remote.version {
            return try persistAndReturn(markClean(accessCanvas, remote: remote))
        }

        if !remote.permission.canEditDocument {
            return try await overwriteLocalWithRemote(canvas: accessCanvas, remote: remote)
        }

        do {
            return try await performCloudUpsert(
                canvas: accessCanvas,
                executeRequest: { [cloudDataSource] payload in
                    try await cloudDataSource.updatePrivateDocument(
                        documentID: documentID,
                        geoJSON: payload,
                        expectedVersion: remote.version,
                        shareToken: accessCanvas.cloud.shareToken
                    )
                },
                bumpBeforeReschedule: true,
                propagateConflict: true,
                propagateNotFound: accessCanvas.cloud.shareToken?.trimmedNonEmpty != nil
            )
        } catch let error as GeoJSONHTTPError where error.isDefinitiveShareLinkAccessFailure {
            let refreshedAccess = try await resolveCurrentRemoteAccess(accessCanvas)
            guard refreshedAccess.remote != nil else {
                try removeRevokedShareLinkCanvas(accessCanvas)
                throw GeoJSONShareLinkUnavailableError()
            }
            return try await syncExistingCanvas(
                canvas: refreshedAccess.canvas,
                ignoreRemoteVersionConflict: ignoreRemoteVersionConflict
            )
        } catch let error as GeoJSONHTTPError {
            guard case .conflict = error else {
                throw error
            }
            let refreshedAccess = try await resolveCurrentRemoteAccess(accessCanvas)
            guard let refreshedRemote = refreshedAccess.remote else {
                if accessCanvas.cloud.shareToken?.trimmedNonEmpty != nil {
                    try removeRevokedShareLinkCanvas(accessCanvas)
                    throw GeoJSONShareLinkUnavailableError()
                }
                return try persistAndReturn(convertToRemoteMissingLocalCanvas(accessCanvas))
            }
            return try persistAndReturn(markConflict(refreshedAccess.canvas, remote: refreshedRemote))
        }
    }

    private func performCloudUpsert(
        canvas: SavedCanvas,
        executeRequest: @escaping @Sendable (_ payload: String) async throws -> GeoJSONPrivateDocumentUpsertResponse,
        bumpBeforeReschedule: Bool,
        propagateConflict: Bool = false,
        propagateNotFound: Bool = false
    ) async throws -> SavedCanvas {
        let syncingCanvas = markSyncing(canvas)
        try persistCanvas(syncingCanvas)
        let payload = try DrawingGeoJSONBridge.buildPrivateCloudGeoJSON(
            from: syncingCanvas,
            exportedAt: iso8601Timestamp()
        )

        do {
            let response = try await executeRequest(payload)
            let latestLocal = try loadCanvasByEitherID(
                userID: syncingCanvas.userID,
                regionID: syncingCanvas.regionID,
                canvasID: syncingCanvas.id,
                alternateCanvasID: response.documentID
            ) ?? syncingCanvas
            let changedDuringUpload = latestLocal.updatedAtEpochMilliseconds != syncingCanvas.updatedAtEpochMilliseconds
            let merged = buildSuccessfulUpsertCanvas(
                syncingCanvas: syncingCanvas,
                latestLocal: latestLocal,
                response: response,
                changedDuringUpload: changedDuringUpload
            )
            try persistCanvasWithoutBump(merged)
            if bumpBeforeReschedule {
                bumpChangeToken()
                maybeScheduleFollowUpSync(canvas: merged, changedDuringUpload: changedDuringUpload)
                return merged
            }
            maybeScheduleFollowUpSync(canvas: merged, changedDuringUpload: changedDuringUpload)
            bumpChangeToken()
            return merged
        } catch let error as GeoJSONHTTPError {
            if case .conflict = error, propagateConflict {
                throw error
            }
            if error.isDefinitiveShareLinkAccessFailure, propagateNotFound {
                throw error
            }
            return try handleSyncFailure(canvas: syncingCanvas, error: error)
        } catch {
            return try handleSyncFailure(canvas: syncingCanvas, error: error)
        }
    }

    private func buildSuccessfulUpsertCanvas(
        syncingCanvas: SavedCanvas,
        latestLocal: SavedCanvas,
        response: GeoJSONPrivateDocumentUpsertResponse,
        changedDuringUpload: Bool
    ) -> SavedCanvas {
        latestLocal.copying(
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: response.documentID,
                cloudVersion: response.version,
                cloudSizeBytes: latestLocal.cloud.cloudSizeBytes,
                ownerUserID: latestLocal.cloud.ownerUserID ?? latestLocal.userID,
                owner: latestLocal.cloud.owner,
                permission: latestLocal.cloud.permission ?? .manager,
                restrictions: latestLocal.cloud.restrictions,
                shareToken: latestLocal.cloud.shareToken,
                directPermission: latestLocal.cloud.directPermission,
                cloudSyncDirty: changedDuringUpload,
                syncStatus: changedDuringUpload ? .dirty : .clean,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: latestLocal.cloud.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: nowProvider(),
                deleteState: .none,
                restorableCloudDocumentID: nil,
                deletedAtEpochMilliseconds: nil
            )
        )
    }

    private func maybeScheduleFollowUpSync(canvas: SavedCanvas, changedDuringUpload: Bool) {
        guard changedDuringUpload else {
            return
        }
        scheduleSync(userID: canvas.userID, regionID: canvas.regionID, canvasID: canvas.id)
    }

    private func overwriteLocalWithRemote(
        canvas: SavedCanvas,
        remote: GeoJSONPrivateDocumentListItem
    ) async throws -> SavedCanvas {
        let downloaded = try await downloadRemoteDocument(
            userID: canvas.userID,
            regionIDFallback: canvas.regionID,
            remote: remote,
            existingCanvas: canvas
        )
        return try persistAndReturn(downloaded)
    }

    private func saveLocalConflictCopy(_ canvas: SavedCanvas) throws {
        let localCopy = SavedCanvas(
            id: uuidProvider(),
            userID: canvas.userID,
            regionID: canvas.regionID,
            info: canvas.info,
            createdAtEpochMilliseconds: canvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: nowProvider(),
            drawings: canvas.drawings,
            cloud: SavedCanvasCloudState(),
            publish: SavedCanvasPublishState()
        )
        try persistCanvas(localCopy)
    }

    private func downloadMissingRemoteDocument(
        userID: String,
        remote: GeoJSONPrivateDocumentListItem
    ) async throws -> SavedCanvas {
        try await downloadRemoteDocument(
            userID: userID,
            regionIDFallback: nil,
            remote: remote,
            existingCanvas: nil
        )
    }

    private func downloadRemoteDocument(
        userID: String,
        regionIDFallback: String?,
        remote: GeoJSONPrivateDocumentListItem,
        existingCanvas: SavedCanvas?
    ) async throws -> SavedCanvas {
        let payload = try await loadCloudOnlyPlanPayload(
            summary: remote,
            fallbackRegionID: regionIDFallback,
            shareToken: existingCanvas?.cloud.shareToken
        )
        let now = nowProvider()
        return SavedCanvas(
            id: remote.documentID,
            userID: userID,
            regionID: payload.regionID,
            info: payload.info,
            createdAtEpochMilliseconds: existingCanvas?.createdAtEpochMilliseconds ?? now,
            updatedAtEpochMilliseconds: now,
            drawings: payload.drawings,
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: remote.documentID,
                cloudVersion: remote.version,
                cloudSizeBytes: remote.sizeBytes,
                ownerUserID: remote.ownerUserID,
                owner: remote.owner ?? existingCanvas?.cloud.owner,
                permission: remote.permission,
                restrictions: remote.restrictions,
                shareToken: existingCanvas?.cloud.shareToken,
                directPermission: existingCanvas?.cloud.directPermission,
                cloudSyncDirty: false,
                syncStatus: .clean,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: existingCanvas?.cloud.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: now,
                deleteState: .none,
                restorableCloudDocumentID: nil,
                deletedAtEpochMilliseconds: nil
            ),
            publish: existingCanvas?.publish ?? SavedCanvasPublishState()
        ).withPublishedSlug(remote.publishedSlug)
    }

    private func resolveCurrentRemoteAccess(
        _ canvas: SavedCanvas
    ) async throws -> RemoteAccessResolution {
        guard let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
            return RemoteAccessResolution(canvas: canvas, remote: nil)
        }

        guard let shareToken = canvas.cloud.shareToken?.trimmedNonEmpty else {
            let directResponse = try await cloudDataSource.listPrivateDocuments()
            let directRemote = directResponse.documents.first {
                $0.documentID == documentID
            }
            return RemoteAccessResolution(canvas: canvas, remote: directRemote)
        }

        var directRemote: GeoJSONPrivateDocumentListItem?
        var directLookupError: Error?
        do {
            let directResponse = try await cloudDataSource.listPrivateDocuments()
            directRemote = directResponse.documents.first {
                $0.documentID == documentID
            }
        } catch {
            directLookupError = error
        }

        do {
            let detail = try await cloudDataSource.getPrivateDocumentDetail(
                documentID: documentID,
                shareToken: shareToken
            )
            let tokenRemote = detail.toPrivateDocumentListItem()
            let keepToken = directRemote == nil ||
                tokenRemote.permission.accessRank > (directRemote?.permission.accessRank ?? 0)
            if keepToken {
                let accessCanvas = canvas.withCloudState {
                    SavedCanvasCloudState(
                        syncEnabled: $0.syncEnabled,
                        cloudDocumentID: $0.cloudDocumentID,
                        cloudVersion: $0.cloudVersion,
                        cloudSizeBytes: $0.cloudSizeBytes,
                        ownerUserID: detail.ownerUserID,
                        owner: detail.owner,
                        permission: tokenRemote.permission,
                        restrictions: tokenRemote.restrictions,
                        shareToken: shareToken,
                        directPermission: directRemote?.permission,
                        cloudSyncDirty: $0.cloudSyncDirty,
                        syncStatus: $0.syncStatus,
                        syncErrorCode: $0.syncErrorCode,
                        syncErrorMessage: $0.syncErrorMessage,
                        lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                        lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                        deleteState: $0.deleteState,
                        restorableCloudDocumentID: $0.restorableCloudDocumentID,
                        deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
                    )
                }
                return RemoteAccessResolution(canvas: accessCanvas, remote: tokenRemote)
            }

            let resolvedDirectRemote = directRemote ?? tokenRemote
            let directCanvas = canvas.clearingShareLinkAccess(
                permission: resolvedDirectRemote.permission,
                restrictions: resolvedDirectRemote.restrictions
            )
            return RemoteAccessResolution(
                canvas: directCanvas,
                remote: resolvedDirectRemote
            )
        } catch let error as GeoJSONHTTPError where error.isDefinitiveShareLinkAccessFailure {
            if let directRemote {
                return RemoteAccessResolution(
                    canvas: canvas.clearingShareLinkAccess(
                        permission: directRemote.permission,
                        restrictions: directRemote.restrictions
                    ),
                    remote: directRemote
                )
            }
            if let directLookupError {
                throw directLookupError
            }
            return RemoteAccessResolution(canvas: canvas, remote: nil)
        } catch let error as GeoJSONHTTPError where error.isNetworkFailure {
            if let directRemote,
               directRemote.permission.accessRank >= canvas.effectiveCloudPermission.accessRank {
                return RemoteAccessResolution(
                    canvas: canvas.clearingShareLinkAccess(
                        permission: directRemote.permission,
                        restrictions: directRemote.restrictions
                    ),
                    remote: directRemote
                )
            }
            throw error
        }
    }

    private func removeRevokedShareLinkCanvas(
        _ canvas: SavedCanvas,
        bumpToken: Bool = true
    ) throws {
        try canvasStore.deleteCanvas(
            userID: canvas.userID,
            regionID: canvas.regionID,
            canvasID: canvas.id
        )
        if let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty {
            try? remoteCacheStore.remove(userID: canvas.userID, documentID: documentID)
            onShareLinkAccessLost?(canvas.id, documentID)
        }
        if bumpToken {
            bumpChangeToken()
        }
    }

    private func loadCanvasByEitherID(
        userID: String,
        regionID: String,
        canvasID: String,
        alternateCanvasID: String?
    ) throws -> SavedCanvas? {
        if let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) {
            return canvas
        }
        guard let alternateCanvasID,
              alternateCanvasID != canvasID else {
            return nil
        }
        return try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: alternateCanvasID)
    }

    private func handleSyncFailure(canvas: SavedCanvas, error: Error) throws -> SavedCanvas {
        let updated = canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: $0.cloudSizeBytes,
                ownerUserID: $0.ownerUserID,
                owner: $0.owner,
                permission: $0.permission,
                restrictions: $0.restrictions,
                shareToken: $0.shareToken,
                directPermission: $0.directPermission,
                cloudSyncDirty: true,
                syncStatus: .error,
                syncErrorCode: error.toSavedCanvasCloudErrorCode(),
                syncErrorMessage: error.localizedDescription,
                lastSyncAttemptAtEpochMilliseconds: nowProvider(),
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
        try persistCanvas(updated)
        throw error
    }

    private func markSyncing(_ canvas: SavedCanvas) -> SavedCanvas {
        canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: $0.cloudSizeBytes,
                ownerUserID: $0.ownerUserID,
                owner: $0.owner,
                permission: $0.permission,
                restrictions: $0.restrictions,
                shareToken: $0.shareToken,
                directPermission: $0.directPermission,
                cloudSyncDirty: $0.cloudSyncDirty,
                syncStatus: .syncing,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: nowProvider(),
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
    }

    private func normalizePendingSyncCanvas(_ canvas: SavedCanvas) -> SavedCanvas {
        canvas.cloud.syncEnabled ? markDirtyPendingSync(canvas) : normalizeLocalOnlyCanvas(canvas)
    }

    private func normalizeLocalOnlyCanvas(_ canvas: SavedCanvas) -> SavedCanvas {
        let clearsStalePublishedState = canvas.cloud.deleteState == .softDeletedPublished
        let normalized = canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: false,
                cloudDocumentID: nil,
                cloudVersion: nil,
                cloudSizeBytes: nil,
                ownerUserID: nil,
                owner: nil,
                permission: nil,
                restrictions: [],
                cloudSyncDirty: false,
                syncStatus: .localOnly,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: clearsStalePublishedState ? .none : $0.deleteState,
                restorableCloudDocumentID: nil,
                deletedAtEpochMilliseconds: clearsStalePublishedState ? nil : $0.deletedAtEpochMilliseconds
            )
        }
        return clearsStalePublishedState
            ? normalized.copying(publish: SavedCanvasPublishState())
            : normalized
    }

    private func convertToRemoteMissingLocalCanvas(_ canvas: SavedCanvas) -> SavedCanvas {
        canvas.copying(cloud: buildRemoteMissingCloudState(canvas: canvas))
    }

    private func markClean(_ canvas: SavedCanvas, remote: GeoJSONPrivateDocumentListItem? = nil) -> SavedCanvas {
        canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: remote?.sizeBytes ?? $0.cloudSizeBytes,
                ownerUserID: remote?.ownerUserID ?? $0.ownerUserID,
                owner: remote?.owner ?? $0.owner,
                permission: remote?.permission ?? $0.permission,
                restrictions: remote?.restrictions ?? $0.restrictions,
                shareToken: $0.shareToken,
                directPermission: $0.directPermission,
                cloudSyncDirty: false,
                syncStatus: .clean,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: .none,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
    }

    private func markDirtyPendingSync(_ canvas: SavedCanvas, remote: GeoJSONPrivateDocumentListItem? = nil) -> SavedCanvas {
        canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: remote?.sizeBytes ?? $0.cloudSizeBytes,
                ownerUserID: remote?.ownerUserID ?? $0.ownerUserID,
                owner: remote?.owner ?? $0.owner,
                permission: remote?.permission ?? $0.permission,
                restrictions: remote?.restrictions ?? $0.restrictions,
                shareToken: $0.shareToken,
                directPermission: $0.directPermission,
                cloudSyncDirty: true,
                syncStatus: .dirty,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
    }

    private func markOutOfDate(_ canvas: SavedCanvas, remote: GeoJSONPrivateDocumentListItem) -> SavedCanvas {
        canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: remote.sizeBytes,
                ownerUserID: remote.ownerUserID,
                owner: remote.owner ?? $0.owner,
                permission: remote.permission,
                restrictions: remote.restrictions,
                shareToken: $0.shareToken,
                directPermission: $0.directPermission,
                cloudSyncDirty: false,
                syncStatus: .outOfDate,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
    }

    private func markConflict(_ canvas: SavedCanvas, remote: GeoJSONPrivateDocumentListItem) -> SavedCanvas {
        canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: remote.sizeBytes,
                ownerUserID: remote.ownerUserID,
                owner: remote.owner ?? $0.owner,
                permission: remote.permission,
                restrictions: remote.restrictions,
                shareToken: $0.shareToken,
                directPermission: $0.directPermission,
                cloudSyncDirty: true,
                syncStatus: .conflict,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
    }

    private func buildRemoteMissingCloudState(canvas: SavedCanvas) -> SavedCanvasCloudState {
        SavedCanvasCloudState(
            syncEnabled: false,
            cloudDocumentID: nil,
            cloudVersion: nil,
            cloudSizeBytes: nil,
            ownerUserID: nil,
            owner: nil,
            permission: nil,
            cloudSyncDirty: false,
            syncStatus: .localOnly,
            syncErrorCode: nil,
            syncErrorMessage: "Cloud copy disappeared. Kept this plan locally only.",
            lastSyncAttemptAtEpochMilliseconds: canvas.cloud.lastSyncAttemptAtEpochMilliseconds,
            lastSyncSucceededAtEpochMilliseconds: canvas.cloud.lastSyncSucceededAtEpochMilliseconds,
            deleteState: .remoteMissing,
            restorableCloudDocumentID: nil,
            deletedAtEpochMilliseconds: nowProvider()
        )
    }

    private func persistAndReturn(_ canvas: SavedCanvas, previousCanvasID: String? = nil) throws -> SavedCanvas {
        try persistCanvas(canvas, previousCanvasID: previousCanvasID)
        return canvas
    }

    private func persistCanvasWithoutBump(_ canvas: SavedCanvas, previousCanvasID: String? = nil) throws {
        _ = try canvasStore.saveCanvas(canvas, previousCanvasID: previousCanvasID)
    }

    private func persistCanvas(_ canvas: SavedCanvas, previousCanvasID: String? = nil) throws {
        try persistCanvasWithoutBump(canvas, previousCanvasID: previousCanvasID)
        bumpChangeToken()
    }

    private func bumpChangeToken() {
        changeToken += 1
        onChangeToken?(changeToken)
    }


    private func iso8601Timestamp() -> String {
        ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(nowProvider()) / 1_000))
    }
}

private extension SavedCanvas {
    func withCloudState(_ transform: (SavedCanvasCloudState) -> SavedCanvasCloudState) -> SavedCanvas {
        copying(cloud: transform(cloud))
    }

    func withPublishedSlug(_ publishedSlug: String?) -> SavedCanvas {
        guard let publishedSlug = publishedSlug?.trimmedNonEmpty else {
            return copying(publish: SavedCanvasPublishState())
        }
        if publish.publishedSlug == publishedSlug {
            return self
        }
        return copying(
            publish: SavedCanvasPublishState(
                publishedDocumentID: publish.publishedDocumentID,
                publishedSlug: publishedSlug,
                publishedTitle: publish.publishedTitle,
                publishedDescription: publish.publishedDescription,
                publishedVisibility: publish.publishedVisibility,
                publishedModerationStatus: publish.publishedModerationStatus,
                publishedSourceVersion: publish.publishedSourceVersion,
                publishedSizeBytes: publish.publishedSizeBytes,
                publishedBoundingBox: publish.publishedBoundingBox,
                publishedCentroid: publish.publishedCentroid,
                publishedReportCount: publish.publishedReportCount,
                publishedCreatedAt: publish.publishedCreatedAt,
                publishedUpdatedAt: publish.publishedUpdatedAt
            )
        )
    }

    func copying(
        id: String? = nil,
        cloud: SavedCanvasCloudState? = nil,
        publish: SavedCanvasPublishState? = nil
    ) -> SavedCanvas {
        SavedCanvas(
            id: id ?? self.id,
            userID: userID,
            regionID: regionID,
            info: info,
            createdAtEpochMilliseconds: createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: updatedAtEpochMilliseconds,
            drawings: drawings,
            cloud: cloud ?? self.cloud,
            publish: publish ?? self.publish
        )
    }

    func clearingShareLinkAccess(
        permission: GeoJSONDocumentPermission,
        restrictions: Set<String>
    ) -> SavedCanvas {
        withCloudState {
            SavedCanvasCloudState(
                syncEnabled: $0.syncEnabled,
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: $0.cloudSizeBytes,
                ownerUserID: $0.ownerUserID,
                owner: $0.owner,
                permission: permission,
                restrictions: restrictions,
                shareToken: nil,
                directPermission: nil,
                cloudSyncDirty: $0.cloudSyncDirty,
                syncStatus: $0.syncStatus,
                syncErrorCode: $0.syncErrorCode,
                syncErrorMessage: $0.syncErrorMessage,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
    }
}

private extension SavedCanvasCloudState {
    func markLocalSave() -> SavedCanvasCloudState {
        guard syncEnabled else {
            return self
        }
        return SavedCanvasCloudState(
            syncEnabled: syncEnabled,
            cloudDocumentID: cloudDocumentID,
            cloudVersion: cloudVersion,
            cloudSizeBytes: cloudSizeBytes,
            ownerUserID: ownerUserID,
            owner: owner,
            permission: permission,
            restrictions: restrictions,
            shareToken: shareToken,
            directPermission: directPermission,
            cloudSyncDirty: true,
            syncStatus: .dirty,
            syncErrorCode: nil,
            syncErrorMessage: nil,
            lastSyncAttemptAtEpochMilliseconds: lastSyncAttemptAtEpochMilliseconds,
            lastSyncSucceededAtEpochMilliseconds: lastSyncSucceededAtEpochMilliseconds,
            deleteState: deleteState,
            restorableCloudDocumentID: restorableCloudDocumentID,
            deletedAtEpochMilliseconds: deletedAtEpochMilliseconds
        )
    }
}

private extension GeoJSONPrivateDocumentDetail {
    func toPrivateDocumentListItem() -> GeoJSONPrivateDocumentListItem {
        GeoJSONPrivateDocumentListItem(
            documentID: documentID,
            ownerUserID: ownerUserID,
            owner: owner,
            name: name,
            version: version,
            permission: permission,
            restrictions: restrictions,
            sizeBytes: sizeBytes,
            createdAt: createdAt,
            updatedAt: updatedAt,
            publishedSlug: publishedSlug,
            bbox: bbox,
            centroid: centroid
        )
    }
}

private extension GeoJSONPrivateDocumentListItem {
    func withPermission(_ permission: GeoJSONDocumentPermission) -> GeoJSONPrivateDocumentListItem {
        GeoJSONPrivateDocumentListItem(
            documentID: documentID,
            ownerUserID: ownerUserID,
            owner: owner,
            name: name,
            version: version,
            permission: permission,
            restrictions: restrictions,
            sizeBytes: sizeBytes,
            createdAt: createdAt,
            updatedAt: updatedAt,
            publishedSlug: publishedSlug,
            bbox: bbox,
            centroid: centroid
        )
    }
}

private extension GeoJSONHTTPError {
    var isNetworkFailure: Bool {
        if case .networkFailure = self {
            return true
        }
        return false
    }

    var isDefinitiveShareLinkAccessFailure: Bool {
        switch self {
        case .notFound, .invalidRequest:
            true
        default:
            false
        }
    }
}

private extension Error {
    func toSavedCanvasCloudErrorCode() -> SavedCanvasCloudErrorCode {
        guard let error = self as? GeoJSONHTTPError else {
            return .unknown
        }
        switch error {
        case .unauthorized:
            return .unauthorized
        case .invalidRequest:
            return .invalidRequest
        case .notFound:
            return .notFound
        case .conflict:
            return .unknown
        case .documentTooLarge:
            return .tooLarge
        case .serverFailure, .unexpectedResponse:
            return .serverError
        case .networkFailure:
            return .networkError
        case .parsingFailure:
            return .unknown
        }
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}


struct GeoJSONShareLinkUnavailableError: LocalizedError, Equatable {
    var errorDescription: String? {
        "This share link has expired or been revoked."
    }
}

enum GeoJSONSharedPlanError: LocalizedError {
    case readOnly
    case copyRestricted
    case useLeavePlan

    var errorDescription: String? {
        switch self {
        case .readOnly:
            "This shared plan is view-only. Save a copy to edit it."
        case .copyRestricted:
            "Copying and exporting are disabled for this shared plan."
        case .useLeavePlan:
            "Use Leave plan to remove a shared plan."
        }
    }
}
