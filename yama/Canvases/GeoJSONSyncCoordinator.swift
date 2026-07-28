import Foundation

actor GeoJSONSyncMutex {
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func lock() async {
        if !isLocked {
            isLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func unlock() {
        if waiters.isEmpty {
            isLocked = false
            return
        }
        let continuation = waiters.removeFirst()
        continuation.resume()
    }
}

actor GeoJSONSyncMutexStore {
    private var mutexes: [String: GeoJSONSyncMutex] = [:]

    func mutex(for key: String) -> GeoJSONSyncMutex {
        if let mutex = mutexes[key] {
            return mutex
        }
        let mutex = GeoJSONSyncMutex()
        mutexes[key] = mutex
        return mutex
    }
}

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

    init(
        canvases: [SavedCanvas],
        downloadedDocumentCount: Int = 0,
        remoteMissingCount: Int = 0,
        outOfDateCount: Int = 0,
        conflictCount: Int = 0
    ) {
        self.canvases = canvases
        self.downloadedDocumentCount = downloadedDocumentCount
        self.remoteMissingCount = remoteMissingCount
        self.outOfDateCount = outOfDateCount
        self.conflictCount = conflictCount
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
}

protocol GeoJSONPrivateCloudDataSource {
    func listPrivateDocuments() async throws -> GeoJSONPrivateDocumentListResponse
    func downloadPrivateDocumentGeoJSON(documentID: String) async throws -> String
    func createPrivateDocument(geoJSON: String) async throws -> GeoJSONPrivateDocumentUpsertResponse
    func updateOrRestorePrivateDocument(documentID: String, geoJSON: String) async throws -> GeoJSONPrivateDocumentUpsertResponse
    func deletePrivateDocument(documentID: String) async throws
}

extension CanvasRepository: SavedCanvasStoring {}
extension GeoJSONCloudAPI: GeoJSONPrivateCloudDataSource {}

func toGeoJSONSyncConflictPrompt(savedCanvas: SavedCanvas) -> GeoJSONSyncConflictPrompt? {
    switch savedCanvas.cloud.syncStatus {
    case .outOfDate:
        GeoJSONSyncConflictPrompt(
            title: "Cloud version changed",
            message: "A newer cloud version is available for this plan. Replace this local copy, or keep this version as a separate local plan before syncing the cloud version here.",
            actions: [
                GeoJSONSyncPromptAction(action: .syncLocal, label: "Sync local"),
                GeoJSONSyncPromptAction(action: .copyAndSync, label: "Copy and sync")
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
            ]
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
    typealias SourceIDReplacer = @Sendable (_ oldCanvasID: String, _ newCanvasID: String) async -> Void
    typealias ChangeTokenHandler = @MainActor @Sendable (_ value: Int64) -> Void

    private let canvasStore: any SavedCanvasStoring
    private let cloudDataSource: any GeoJSONPrivateCloudDataSource
    private let scheduleTask: TaskScheduler
    private let sourceIDReplacer: SourceIDReplacer
    private let nowProvider: NowProvider
    private let uuidProvider: UUIDProvider
    private let onChangeToken: ChangeTokenHandler?
    private let documentMutexStore = GeoJSONSyncMutexStore()
    private var changeToken: Int64 = 0

    init(
        canvasStore: any SavedCanvasStoring,
        cloudDataSource: any GeoJSONPrivateCloudDataSource,
        scheduleTask: @escaping TaskScheduler = { operation in
            Task {
                await operation()
            }
        },
        sourceIDReplacer: @escaping SourceIDReplacer = { _, _ in },
        nowProvider: @escaping NowProvider = { Int64(Date().timeIntervalSince1970 * 1_000) },
        uuidProvider: @escaping UUIDProvider = { UUID().uuidString },
        onChangeToken: ChangeTokenHandler? = nil
    ) {
        self.canvasStore = canvasStore
        self.cloudDataSource = cloudDataSource
        self.scheduleTask = scheduleTask
        self.sourceIDReplacer = sourceIDReplacer
        self.nowProvider = nowProvider
        self.uuidProvider = uuidProvider
        self.onChangeToken = onChangeToken
    }

    func changeTokenValue() -> Int64 {
        changeToken
    }

    func reconcileLibraryCanvases(userID: String) async throws -> GeoJSONSyncReconcileResult {
        let remoteDocumentsResponse = try await cloudDataSource.listPrivateDocuments()
        let remoteDocuments = remoteDocumentsResponse.documents
        let remoteByID = Dictionary(uniqueKeysWithValues: remoteDocuments.map { ($0.documentID, $0) })
        let localCanvases = try canvasStore.loadAllCanvases(userID: userID)
        let localDocumentPairs: [(String, SavedCanvas)] = localCanvases.compactMap { canvas in
            guard let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
                return nil
            }
            return (documentID, canvas)
        }
        let localByActiveDocumentID = Dictionary(uniqueKeysWithValues: localDocumentPairs)

        var downloadedDocumentCount = 0
        var remoteMissingCount = 0
        var outOfDateCount = 0
        var conflictCount = 0
        var changed = false

        for canvas in localCanvases {
            let reconciled: SavedCanvas
            if !canvas.cloud.syncEnabled {
                reconciled = normalizeLocalOnlyCanvas(canvas)
            } else if canvas.cloud.cloudDocumentID?.trimmedNonEmpty == nil {
                reconciled = normalizePendingSyncCanvas(canvas)
            } else if let documentID = canvas.cloud.cloudDocumentID,
                      let remote = remoteByID[documentID] {
                if canvas.cloud.cloudVersion == nil {
                    reconciled = markDirtyPendingSync(canvas, remote: remote).withPublishedSlug(remote.publishedSlug)
                } else if let localVersion = canvas.cloud.cloudVersion, remote.version > localVersion {
                    if canvas.cloud.cloudSyncDirty {
                        conflictCount += 1
                        reconciled = markConflict(canvas, remote: remote).withPublishedSlug(remote.publishedSlug)
                    } else {
                        outOfDateCount += 1
                        reconciled = markOutOfDate(canvas, remote: remote).withPublishedSlug(remote.publishedSlug)
                    }
                } else if remote.version == canvas.cloud.cloudVersion, canvas.cloud.cloudSyncDirty {
                    reconciled = markDirtyPendingSync(canvas, remote: remote).withPublishedSlug(remote.publishedSlug)
                } else {
                    reconciled = markClean(canvas, remote: remote).withPublishedSlug(remote.publishedSlug)
                }
            } else {
                remoteMissingCount += 1
                reconciled = convertToRemoteMissingLocalCanvas(canvas)
            }

            if reconciled != canvas {
                try persistCanvas(reconciled)
                changed = true
            }
        }

        for remote in remoteDocuments where localByActiveDocumentID[remote.documentID] == nil {
            let downloaded: SavedCanvas
            do {
                downloaded = try await downloadMissingRemoteDocument(userID: userID, remote: remote)
            } catch {
                continue
            }
            try persistCanvas(downloaded)
            downloadedDocumentCount += 1
            changed = true
        }

        if changed {
            bumpChangeToken()
        }

        return GeoJSONSyncReconcileResult(
            canvases: try canvasStore.loadAllCanvases(userID: userID),
            downloadedDocumentCount: downloadedDocumentCount,
            remoteMissingCount: remoteMissingCount,
            outOfDateCount: outOfDateCount,
            conflictCount: conflictCount
        )
    }

    func saveCanvasAndScheduleSync(
        userID: String,
        regionID: String,
        canvasID: String?,
        name: String,
        notes: String = "",
        drawings: [MapDrawing]
    ) async throws -> SavedCanvas {
        let existingCanvas = try canvasID.flatMap {
            try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: $0)
        }
        let now = nowProvider()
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
                cloud: existingCanvas.cloud.markLocalSave(),
                publish: existingCanvas.publish
            )
        } else {
            savedCanvas = SavedCanvas(
                id: uuidProvider(),
                userID: userID,
                regionID: regionID,
                info: CanvasInfo(title: name, notes: notes),
                createdAtEpochMilliseconds: now,
                updatedAtEpochMilliseconds: now,
                drawings: drawings
            )
        }
        try persistCanvas(savedCanvas)
        if savedCanvas.cloud.syncEnabled {
            scheduleSync(userID: userID, regionID: regionID, canvasID: savedCanvas.id)
        }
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
                cloudDocumentID: $0.cloudDocumentID,
                cloudVersion: $0.cloudVersion,
                cloudSizeBytes: $0.cloudSizeBytes,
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
        scheduleSync(userID: userID, regionID: regionID, canvasID: updated.id)
        return updated
    }

    func disableSync(userID: String, regionID: String, canvasID: String) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        let lockKey = documentLockKey(for: canvas)

        return try await withDocumentLock(key: lockKey) { [self] in
            guard let latest = try self.canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
                return nil
            }
            let latestDocumentID = latest.cloud.cloudDocumentID?.trimmedNonEmpty ?? latest.cloud.restorableCloudDocumentID?.trimmedNonEmpty
            guard let latestDocumentID else {
                return try self.persistAndReturn(self.normalizeLocalOnlyCanvas(latest))
            }

            do {
                try await self.cloudDataSource.deletePrivateDocument(documentID: latestDocumentID)
                let deleteResolution = resolveGeoJSONPrivateDeleteResolution(
                    documentID: latestDocumentID,
                    hasPublishedSnapshot: latest.publish.isPublished
                )
                let updated: SavedCanvas
                switch deleteResolution.mode {
                case .fullDelete:
                    updated = self.normalizeLocalOnlyCanvas(
                        latest.withCloudState {
                            SavedCanvasCloudState(
                                syncEnabled: $0.syncEnabled,
                                cloudDocumentID: $0.cloudDocumentID,
                                cloudVersion: $0.cloudVersion,
                                cloudSizeBytes: $0.cloudSizeBytes,
                                cloudSyncDirty: $0.cloudSyncDirty,
                                syncStatus: $0.syncStatus,
                                syncErrorCode: $0.syncErrorCode,
                                syncErrorMessage: $0.syncErrorMessage,
                                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                                deleteState: $0.deleteState,
                                restorableCloudDocumentID: $0.restorableCloudDocumentID,
                                deletedAtEpochMilliseconds: self.nowProvider()
                            )
                        }
                    )
                case .softDeletePublished:
                    updated = latest.copying(
                        cloud: self.buildSoftDeletedPublishedCloudState(latest: latest, restorableDocumentID: latestDocumentID)
                    )
                }
                return try self.persistAndReturn(updated)
            } catch {
                try self.persistCanvas(
                    latest.withCloudState {
                        SavedCanvasCloudState(
                            syncEnabled: $0.syncEnabled,
                            cloudDocumentID: $0.cloudDocumentID,
                            cloudVersion: $0.cloudVersion,
                            cloudSizeBytes: $0.cloudSizeBytes,
                            cloudSyncDirty: $0.cloudSyncDirty,
                            syncStatus: .error,
                            syncErrorCode: error.toSavedCanvasCloudErrorCode(),
                            syncErrorMessage: error.localizedDescription,
                            lastSyncAttemptAtEpochMilliseconds: self.nowProvider(),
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

    func resolveConflict(
        userID: String,
        regionID: String,
        canvasID: String,
        action: GeoJSONSyncConflictAction
    ) async throws -> SavedCanvas? {
        guard let canvas = try canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
            return nil
        }
        guard let documentID = canvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
            return canvas
        }

        return try await withDocumentLock(key: documentID) { [self] in
            guard let latestCanvas = try self.canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
                return nil
            }
            guard let latestDocumentID = latestCanvas.cloud.cloudDocumentID?.trimmedNonEmpty else {
                return latestCanvas
            }
            guard let remote = try await self.findRemoteDocument(documentID: latestDocumentID) else {
                return try self.persistAndReturn(self.convertToRemoteMissingLocalCanvas(latestCanvas))
            }

            switch action {
            case .syncLocal, .overwriteLocal:
                return try await self.overwriteLocalWithRemote(canvas: latestCanvas, remote: remote)
            case .copyAndSync:
                try self.saveLocalConflictCopy(latestCanvas)
                return try await self.overwriteLocalWithRemote(canvas: latestCanvas, remote: remote)
            case .overwriteCloud:
                let updated = latestCanvas.withCloudState {
                    SavedCanvasCloudState(
                        syncEnabled: $0.syncEnabled,
                        cloudDocumentID: $0.cloudDocumentID,
                        cloudVersion: $0.cloudVersion,
                        cloudSizeBytes: $0.cloudSizeBytes,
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
                try self.persistCanvas(updated)
                return try await self.syncExistingCanvas(
                    canvas: updated,
                    ignoreRemoteVersionConflict: true
                )
            }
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
        let lockKey = documentLockKey(for: canvas)
        return try await withDocumentLock(key: lockKey) { [self] in
            guard let latestCanvas = try self.canvasStore.loadCanvas(userID: userID, regionID: regionID, canvasID: canvasID) else {
                return nil
            }
            guard latestCanvas.cloud.syncEnabled else {
                return latestCanvas
            }

            if latestCanvas.cloud.cloudDocumentID?.trimmedNonEmpty == nil,
               latestCanvas.cloud.canRestoreDeletedCloudDocument {
                return try await self.syncRestoredCanvas(latestCanvas)
            }
            if latestCanvas.cloud.cloudDocumentID?.trimmedNonEmpty == nil {
                return try await self.syncNewCanvas(latestCanvas)
            }
            return try await self.syncExistingCanvas(
                canvas: latestCanvas,
                ignoreRemoteVersionConflict: ignoreRemoteVersionConflict
            )
        }
    }

    private func syncNewCanvas(_ canvas: SavedCanvas) async throws -> SavedCanvas {
        try await performCloudUpsert(
            canvas: canvas,
            executeRequest: { [cloudDataSource] payload in
                try await cloudDataSource.createPrivateDocument(geoJSON: payload)
            },
            updateCanvasID: true,
            persistWithPreviousCanvasID: true,
            replaceCanvasSourceID: true,
            bumpBeforeReschedule: true
        )
    }

    private func syncRestoredCanvas(_ canvas: SavedCanvas) async throws -> SavedCanvas {
        let documentID = canvas.cloud.restorableCloudDocumentID ?? ""
        return try await performCloudUpsert(
            canvas: canvas,
            executeRequest: { [cloudDataSource] payload in
                try await cloudDataSource.updateOrRestorePrivateDocument(documentID: documentID, geoJSON: payload)
            },
            updateCanvasID: true,
            persistWithPreviousCanvasID: true,
            replaceCanvasSourceID: false,
            bumpBeforeReschedule: false
        )
    }

    private func syncExistingCanvas(
        canvas: SavedCanvas,
        ignoreRemoteVersionConflict: Bool
    ) async throws -> SavedCanvas {
        let documentID = canvas.cloud.cloudDocumentID ?? ""
        guard let remote = try await findRemoteDocument(documentID: documentID) else {
            return try persistAndReturn(convertToRemoteMissingLocalCanvas(canvas))
        }

        if let localVersion = canvas.cloud.cloudVersion,
           !ignoreRemoteVersionConflict,
           remote.version > localVersion {
            let conflicted = canvas.cloud.cloudSyncDirty
                ? markConflict(canvas, remote: remote)
                : markOutOfDate(canvas, remote: remote)
            return try persistAndReturn(conflicted)
        }

        if !canvas.cloud.cloudSyncDirty,
           canvas.cloud.cloudVersion == remote.version {
            return try persistAndReturn(markClean(canvas, remote: remote))
        }

        return try await performCloudUpsert(
            canvas: canvas,
            executeRequest: { [cloudDataSource] payload in
                try await cloudDataSource.updateOrRestorePrivateDocument(documentID: documentID, geoJSON: payload)
            },
            updateCanvasID: false,
            persistWithPreviousCanvasID: false,
            replaceCanvasSourceID: false,
            bumpBeforeReschedule: true
        )
    }

    private func performCloudUpsert(
        canvas: SavedCanvas,
        executeRequest: @escaping @Sendable (_ payload: String) async throws -> GeoJSONPrivateDocumentUpsertResponse,
        updateCanvasID: Bool,
        persistWithPreviousCanvasID: Bool,
        replaceCanvasSourceID: Bool,
        bumpBeforeReschedule: Bool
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
                changedDuringUpload: changedDuringUpload,
                updateCanvasID: updateCanvasID
            )
            let previousCanvasID = persistWithPreviousCanvasID ? syncingCanvas.id : nil
            try persistCanvasWithoutBump(merged, previousCanvasID: previousCanvasID)
            if replaceCanvasSourceID, merged.id != syncingCanvas.id {
                await sourceIDReplacer(syncingCanvas.id, merged.id)
            }
            if bumpBeforeReschedule {
                bumpChangeToken()
                maybeScheduleFollowUpSync(canvas: merged, changedDuringUpload: changedDuringUpload)
                return merged
            }
            maybeScheduleFollowUpSync(canvas: merged, changedDuringUpload: changedDuringUpload)
            bumpChangeToken()
            return merged
        } catch {
            return try handleSyncFailure(canvas: syncingCanvas, error: error)
        }
    }

    private func buildSuccessfulUpsertCanvas(
        syncingCanvas: SavedCanvas,
        latestLocal: SavedCanvas,
        response: GeoJSONPrivateDocumentUpsertResponse,
        changedDuringUpload: Bool,
        updateCanvasID: Bool
    ) -> SavedCanvas {
        latestLocal.copying(
            id: updateCanvasID ? response.documentID : latestLocal.id,
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: response.documentID,
                cloudVersion: response.version,
                cloudSizeBytes: latestLocal.cloud.cloudSizeBytes,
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
        let geoJSON = try await cloudDataSource.downloadPrivateDocumentGeoJSON(documentID: remote.documentID)
        let payload = try DrawingGeoJSONBridge.importRemotePrivateGeoJSON(
            geoJSON,
            fallbackRegionID: regionIDFallback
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

    private func findRemoteDocument(documentID: String) async throws -> GeoJSONPrivateDocumentListItem? {
        try await cloudDataSource.listPrivateDocuments().documents.first(where: { $0.documentID == documentID })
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
        canvas.withCloudState {
            SavedCanvasCloudState(
                syncEnabled: false,
                cloudDocumentID: nil,
                cloudVersion: nil,
                cloudSizeBytes: nil,
                cloudSyncDirty: false,
                syncStatus: .localOnly,
                syncErrorCode: nil,
                syncErrorMessage: nil,
                lastSyncAttemptAtEpochMilliseconds: $0.lastSyncAttemptAtEpochMilliseconds,
                lastSyncSucceededAtEpochMilliseconds: $0.lastSyncSucceededAtEpochMilliseconds,
                deleteState: $0.deleteState,
                restorableCloudDocumentID: $0.deleteState == .softDeletedPublished ? $0.restorableCloudDocumentID : nil,
                deletedAtEpochMilliseconds: $0.deletedAtEpochMilliseconds
            )
        }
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

    private func buildSoftDeletedPublishedCloudState(
        latest: SavedCanvas,
        restorableDocumentID: String
    ) -> SavedCanvasCloudState {
        SavedCanvasCloudState(
            syncEnabled: false,
            cloudDocumentID: nil,
            cloudVersion: nil,
            cloudSizeBytes: nil,
            cloudSyncDirty: false,
            syncStatus: .localOnly,
            syncErrorCode: nil,
            syncErrorMessage: nil,
            lastSyncAttemptAtEpochMilliseconds: latest.cloud.lastSyncAttemptAtEpochMilliseconds,
            lastSyncSucceededAtEpochMilliseconds: latest.cloud.lastSyncSucceededAtEpochMilliseconds,
            deleteState: .softDeletedPublished,
            restorableCloudDocumentID: restorableDocumentID,
            deletedAtEpochMilliseconds: nowProvider()
        )
    }

    private func buildRemoteMissingCloudState(canvas: SavedCanvas) -> SavedCanvasCloudState {
        SavedCanvasCloudState(
            syncEnabled: false,
            cloudDocumentID: nil,
            cloudVersion: nil,
            cloudSizeBytes: nil,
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

    private func documentLockKey(for canvas: SavedCanvas) -> String {
        canvas.cloud.cloudDocumentID?.trimmedNonEmpty ??
            canvas.cloud.restorableCloudDocumentID?.trimmedNonEmpty ??
            canvas.id
    }

    private func withDocumentLock<T>(
        key: String,
        operation: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        let mutex = await documentMutexStore.mutex(for: key)
        await mutex.lock()
        do {
            let result = try await operation()
            await mutex.unlock()
            return result
        } catch {
            await mutex.unlock()
            throw error
        }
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
