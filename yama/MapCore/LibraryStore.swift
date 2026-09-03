import Foundation
import Observation

@MainActor
@Observable
final class LibraryStore {
    typealias LocalContentLoader = (
        _ userID: String,
        _ availableRegionsRoot: NavRegion?,
        _ offlineRegions: [OfflineRegionListItem]
    ) throws -> LibraryLocalLoadResult

    private let userID: String
    private let reconciler: (any LibraryCanvasReconciling)?
    private let localContentLoader: LocalContentLoader

    private(set) var content = LibraryLoadedContent.empty
    private(set) var isLoadingInitial = false
    private(set) var isReconciling = false
    private(set) var loadFailureMessage: String?

    private var hasLoadedLocalContent = false
    private var hasReconciledRemoteContent = false
    private var loadedContextKey: String?
    private var localLoadGeneration = 0
    private var regionLabelsByID: [String: String] = [:]
    private var loadedAvailableRegionsRoot: NavRegion?

    init(
        userID: String,
        canvasRepository: CanvasRepository,
        recordingRepository: RecordingGPXRepository? = nil,
        reconciler: (any LibraryCanvasReconciling)? = nil,
        localContentLoader: LocalContentLoader? = nil
    ) {
        self.userID = userID
        let resolvedRecordingRepository = recordingRepository ?? RecordingGPXRepository()
        self.reconciler = reconciler
        self.localContentLoader = localContentLoader ?? { userID, rootRegion, offlineRegions in
            try loadLocalLibraryContent(
                userID: userID,
                availableRegionsRoot: rootRegion,
                offlineRegions: offlineRegions,
                canvasRepository: canvasRepository,
                recordingRepository: resolvedRecordingRepository
            )
        }
    }

    func ensureLocalContent(
        availableRegionsRoot: NavRegion?,
        offlineRegions: [OfflineRegionListItem]
    ) async {
        let contextKey = makeContextKey(
            availableRegionsRoot: availableRegionsRoot,
            offlineRegions: offlineRegions
        )
        guard !hasLoadedLocalContent || loadedContextKey != contextKey else {
            return
        }
        await refreshLocalContent(
            availableRegionsRoot: availableRegionsRoot,
            offlineRegions: offlineRegions,
            contextKey: contextKey
        )
    }

    func refreshLocalContent(
        availableRegionsRoot: NavRegion?,
        offlineRegions: [OfflineRegionListItem]
    ) async {
        await refreshLocalContent(
            availableRegionsRoot: availableRegionsRoot,
            offlineRegions: offlineRegions,
            contextKey: makeContextKey(
                availableRegionsRoot: availableRegionsRoot,
                offlineRegions: offlineRegions
            )
        )
    }

    func reconcileLoadedRemoteContent() async {
        guard hasLoadedLocalContent else {
            return
        }
        await reconcileRemoteContentIfNeeded(force: true)
    }

    func reconcileRemoteContentIfNeeded(force: Bool = false) async {
        guard let reconciler, !isReconciling,
              force || !hasReconciledRemoteContent else {
            return
        }

        isReconciling = true
        let loadGeneration = localLoadGeneration
        let regionLabelsByID = regionLabelsByID
        let regionCandidates = geoJSONRegionBoundsCandidates(root: loadedAvailableRegionsRoot)
        defer { isReconciling = false }

        do {
            let update = try await reconcileLibraryContent(
                userID: userID,
                regionLabelsByID: regionLabelsByID,
                regionCandidates: regionCandidates,
                reconciler: reconciler
            )
            guard !Task.isCancelled else {
                return
            }
            hasReconciledRemoteContent = true
            guard loadGeneration == localLoadGeneration else {
                return
            }
            content = LibraryLoadedContent(
                canvasGroups: update.canvasGroups,
                cloudOnlyPlanRows: update.cloudOnlyPlanRows,
                recordingGroups: content.recordingGroups
            )
        } catch {
            return
        }
    }

    private func refreshLocalContent(
        availableRegionsRoot: NavRegion?,
        offlineRegions: [OfflineRegionListItem],
        contextKey: String
    ) async {
        localLoadGeneration += 1
        let loadGeneration = localLoadGeneration
        isLoadingInitial = !hasLoadedLocalContent
        loadFailureMessage = nil

        let userID = userID
        let localContentLoader = localContentLoader
        let result = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Result {
                    try localContentLoader(userID, availableRegionsRoot, offlineRegions)
                })
            }
        }

        guard !Task.isCancelled,
              loadGeneration == localLoadGeneration else {
            if loadGeneration == localLoadGeneration {
                isLoadingInitial = false
            }
            return
        }

        switch result {
        case .success(let localLoad):
            content = localLoad.content
            regionLabelsByID = localLoad.regionLabelsByID
            loadedAvailableRegionsRoot = availableRegionsRoot
            loadedContextKey = contextKey
            hasLoadedLocalContent = true
        case .failure:
            if !hasLoadedLocalContent {
                content = .empty
            }
            loadFailureMessage = "Couldn't load library right now."
        }

        isLoadingInitial = false
    }

    private func makeContextKey(
        availableRegionsRoot: NavRegion?,
        offlineRegions: [OfflineRegionListItem]
    ) -> String {
        let offlineIDs = offlineRegions.map(\.id).joined(separator: "|")
        let catalogFingerprint = geoJSONInferenceContextKey(
            candidates: geoJSONRegionBoundsCandidates(root: availableRegionsRoot)
        )
        return [catalogFingerprint, offlineIDs].joined(separator: "#")
    }
}
