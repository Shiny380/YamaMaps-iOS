import Foundation
import Observation

struct HiddenDefaultOfflineRegionRequest: Equatable, Sendable {
    let sourceRegionID: String
    let sourceRegionName: String
    let styleURI: String
    let styleID: String?
    let bounds: RegionBounds
    let minimumZoom: Double
}

struct VisibleOfflineRegionCreateRequest: Equatable, Sendable {
    let selection: OfflineRegionSelection
    let sourceRegionID: String
    let sourceRegionName: String
    let styleID: String
    let onlineStyleURI: String
    let sourceRegionBounds: RegionBounds
    let defaultRegionMinimumZoom: Double
    let selectedSourceIDs: [String]
}

enum OfflineRegionsRepositoryError: Error, Equatable {
    case regionNotFound
    case nativePackIDNotFound
    case metadataRewriteFailed
    case missingSelectionBounds
    case invalidSelectionBounds
    case invalidFilteredStyleURL
    case metadataEncodingFailed
}

@MainActor
@Observable
final class OfflineRegionsRepository {
    static let shared = OfflineRegionsRepository(manager: MapLibreNativeOfflinePackManager())

    private static let hiddenDefaultRegionPrefix = "region-default-"
    private static let generatedLabelDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH:mm"
        return formatter
    }()

    private let manager: any NativeOfflinePackManaging
    private let bootstrapRepository: OfflineRegionBootstrapRepository
    private let endpoints: ServerEndpointBuilder
    private let uuidGenerator: () -> UUID
    private let nowProvider: () -> Date
    private var nativePackIDsByRegionID: [String: String] = [:]
    private var progressObservationTasks: [String: Task<Void, Never>] = [:]
    private var offlineRegionContinuations: [UUID: AsyncStream<[OfflineRegionListItem]>.Continuation] = [:]
    private(set) var allRegions: [OfflineRegionListItem] = []
    private(set) var offlineRegions: [OfflineRegionListItem] = []
    private(set) var initialized = false

    init(
        manager: (any NativeOfflinePackManaging)? = nil,
        endpoints: ServerEndpointBuilder? = nil,
        uuidGenerator: @escaping () -> UUID = UUID.init,
        nowProvider: @escaping () -> Date = Date.init
    ) {
        let resolvedManager = manager ?? NoopNativeOfflinePackManager()
        let resolvedEndpoints = endpoints ?? ServerEndpointBuilder()
        self.manager = resolvedManager
        self.bootstrapRepository = OfflineRegionBootstrapRepository(manager: resolvedManager)
        self.endpoints = resolvedEndpoints
        self.uuidGenerator = uuidGenerator
        self.nowProvider = nowProvider
    }

    var hiddenRegions: [OfflineRegionListItem] {
        allRegions.filter(\.isHidden)
    }

    var visibilitySplit: OfflineRegionVisibilitySplit {
        OfflineRegionVisibilitySplit(regions: allRegions)
    }

    func initializeIfNeeded() async {
        guard !initialized else {
            return
        }

        let result = await bootstrapRepository.initializeIfNeeded()
        nativePackIDsByRegionID = result.nativePackIDsByRegionID
        apply(result.split)
        startProgressObserversForKnownRegions()
        initialized = true
    }

    func currentBootstrapResult() async -> OfflineRegionBootstrapResult {
        bootstrapRepository.currentResult()
    }

    func offlineRegionUpdates() -> AsyncStream<[OfflineRegionListItem]> {
        AsyncStream { continuation in
            let id = UUID()
            offlineRegionContinuations[id] = continuation
            continuation.yield(offlineRegions)
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.offlineRegionContinuations.removeValue(forKey: id)
                }
            }
        }
    }

    func ensureHiddenDefaultRegionExists(
        request: HiddenDefaultOfflineRegionRequest
    ) async throws -> OfflineRegionListItem {
        await initializeIfNeeded()
        if let existing = allRegions.first(where: {
            $0.sourceRegionID == request.sourceRegionID && $0.isDefaultRegion
        }) {
            return existing
        }

        let normalizedMinimumZoom = max(0, request.minimumZoom)
        let nativePackID = hiddenDefaultRegionID(for: request.sourceRegionID)
        guard let metadataJSON = buildHiddenDefaultOfflineRegionMetadata(
            sourceRegionID: request.sourceRegionID,
            sourceRegionName: request.sourceRegionName,
            styleURI: request.styleURI,
            styleID: request.styleID,
            bounds: request.bounds
        ) else {
            throw NativeOfflinePackManagerError.unsupported
        }

        let createdPack = try await manager.createPack(
            NativeOfflinePackCreateRequest(
                nativePackID: nativePackID,
                styleURI: request.styleURI,
                bounds: request.bounds,
                minZoom: normalizedMinimumZoom,
                maxZoom: normalizedMinimumZoom,
                metadataJSON: metadataJSON
            )
        )
        await manager.activatePack(nativePackID: createdPack.nativePackID)

        let createdRegion = bootstrapOfflineRegionItem(
            from: createdPack,
            status: NativeOfflinePackStatus(completedResourceCount: 0, requiredResourceCount: 0)
        ) ?? OfflineRegionListItem(
            id: nativePackID,
            userLabel: nativePackID,
            bounds: request.bounds,
            sourceRegionID: request.sourceRegionID,
            isDefaultRegion: true,
            isHidden: true,
            downloadPercent: 0,
            metadataJSON: metadataJSON,
            styleURI: request.styleURI
        )

        registerCreatedRegion(createdRegion, nativePackID: createdPack.nativePackID)
        return createdRegion
    }

    func createVisibleRegion(
        request: VisibleOfflineRegionCreateRequest
    ) async throws -> OfflineRegionListItem {
        await initializeIfNeeded()

        guard let bounds = request.selection.bounds else {
            throw OfflineRegionsRepositoryError.missingSelectionBounds
        }
        guard bounds.isValidOfflineRegionBounds else {
            throw OfflineRegionsRepositoryError.invalidSelectionBounds
        }

        let userLabel = offlineRegionUserLabel(
            requestedUserLabel: request.selection.userLabel,
            sourceRegionID: request.sourceRegionID
        )
        let filteredStyleURI = try endpoints
            .filteredStyleURL(styleID: request.styleID, selectedSourceIDs: request.selectedSourceIDs)
            .absoluteString
        guard !filteredStyleURI.isEmpty else {
            throw OfflineRegionsRepositoryError.invalidFilteredStyleURL
        }

        _ = try await ensureHiddenDefaultRegionExists(
            request: HiddenDefaultOfflineRegionRequest(
                sourceRegionID: request.sourceRegionID,
                sourceRegionName: request.sourceRegionName,
                styleURI: request.onlineStyleURI,
                styleID: request.styleID,
                bounds: request.sourceRegionBounds,
                minimumZoom: request.defaultRegionMinimumZoom
            )
        )

        let regionID = uuidGenerator().uuidString.lowercased()
        guard let metadataJSON = buildVisibleOfflineRegionMetadata(
            regionID: regionID,
            sourceRegionID: request.sourceRegionID,
            sourceRegionName: request.sourceRegionName,
            userLabel: userLabel,
            styleURI: filteredStyleURI,
            styleID: request.styleID,
            selectedSourceIDs: request.selectedSourceIDs,
            bounds: bounds
        ) else {
            throw OfflineRegionsRepositoryError.metadataEncodingFailed
        }

        let createdPack = try await manager.createPack(
            NativeOfflinePackCreateRequest(
                nativePackID: regionID,
                styleURI: filteredStyleURI,
                bounds: bounds,
                minZoom: request.selection.minZoom,
                maxZoom: request.selection.maxZoom,
                metadataJSON: metadataJSON
            )
        )
        await manager.activatePack(nativePackID: createdPack.nativePackID)

        let createdRegion = bootstrapOfflineRegionItem(
            from: createdPack,
            status: NativeOfflinePackStatus(completedResourceCount: 0, requiredResourceCount: 0)
        ) ?? OfflineRegionListItem(
            id: regionID,
            userLabel: userLabel,
            bounds: bounds,
            sourceRegionID: request.sourceRegionID,
            isDefaultRegion: false,
            isHidden: false,
            downloadPercent: 0,
            metadataJSON: metadataJSON,
            styleURI: filteredStyleURI
        )

        registerCreatedRegion(createdRegion, nativePackID: createdPack.nativePackID)
        return createdRegion
    }

    func renameRegion(_ region: OfflineRegionListItem, requestedName: String) async throws {
        let trimmedName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return
        }
        guard allRegions.contains(where: { $0.id == region.id }) else {
            throw OfflineRegionsRepositoryError.regionNotFound
        }
        let nativePackID = try nativePackID(for: region.id)
        guard let metadataJSON = renameOfflineRegionMetadataUserLabel(
            metadataJSON: region.metadataJSON,
            userLabel: trimmedName
        ) else {
            throw OfflineRegionsRepositoryError.metadataRewriteFailed
        }

        try await manager.updateMetadata(nativePackID: nativePackID, metadataJSON: metadataJSON)
        replaceRegion(region.id) { $0.replacingUserLabel(trimmedName, metadataJSON: metadataJSON) }
    }

    func deleteRegion(_ region: OfflineRegionListItem) async throws {
        try await deleteRegion(regionID: region.id, allowCascade: true)
    }

    func apply(_ split: OfflineRegionVisibilitySplit) {
        allRegions = split.all
        offlineRegions = split.visible
        for continuation in offlineRegionContinuations.values {
            continuation.yield(offlineRegions)
        }
    }

    private func offlineRegionUserLabel(requestedUserLabel: String, sourceRegionID: String) -> String {
        let trimmedLabel = requestedUserLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedLabel.isEmpty else {
            return trimmedLabel
        }

        return "\(sourceRegionID)_\(Self.generatedLabelDateFormatter.string(from: nowProvider()))"
    }

    private func registerCreatedRegion(_ region: OfflineRegionListItem, nativePackID: String) {
        nativePackIDsByRegionID[region.id] = nativePackID
        apply(OfflineRegionVisibilitySplit(regions: allRegions + [region]))
        startProgressObservation(regionID: region.id, nativePackID: nativePackID)
    }

    private func startProgressObserversForKnownRegions() {
        for (regionID, nativePackID) in nativePackIDsByRegionID {
            startProgressObservation(regionID: regionID, nativePackID: nativePackID)
        }
    }

    private func startProgressObservation(regionID: String, nativePackID: String) {
        guard progressObservationTasks[regionID] == nil else {
            return
        }

        let updates = manager.progressUpdates(for: nativePackID)
        progressObservationTasks[regionID] = Task { [weak self] in
            for await status in updates {
                await MainActor.run {
                    self?.updateDownloadPercent(for: regionID, status: status)
                }
            }
        }
    }

    private func updateDownloadPercent(for regionID: String, status: NativeOfflinePackStatus) {
        let percent = calculateOfflineDownloadPercent(status)
        replaceRegion(regionID) { $0.replacingDownloadPercent(percent) }
    }

    private func deleteRegion(regionID: String, allowCascade: Bool) async throws {
        guard let region = allRegions.first(where: { $0.id == regionID }) else {
            throw OfflineRegionsRepositoryError.regionNotFound
        }
        let nativePackID = try nativePackID(for: regionID)

        progressObservationTasks.removeValue(forKey: regionID)?.cancel()
        try await manager.deletePack(nativePackID: nativePackID)
        nativePackIDsByRegionID.removeValue(forKey: regionID)
        removeRegion(regionID)

        guard allowCascade,
              !region.isDefaultRegion,
              let sourceRegionID = region.sourceRegionID else {
            return
        }

        let hasUserRegionsRemaining = allRegions.contains {
            $0.sourceRegionID == sourceRegionID && !$0.isDefaultRegion
        }
        guard !hasUserRegionsRemaining,
              let hiddenDefaultRegion = allRegions.first(where: {
                  $0.sourceRegionID == sourceRegionID && $0.isDefaultRegion
              }) else {
            return
        }

        try await deleteRegion(regionID: hiddenDefaultRegion.id, allowCascade: false)
    }

    private func hiddenDefaultRegionID(for sourceRegionID: String) -> String {
        "\(Self.hiddenDefaultRegionPrefix)\(sourceRegionID)"
    }

    private func nativePackID(for regionID: String) throws -> String {
        guard let nativePackID = nativePackIDsByRegionID[regionID] else {
            throw OfflineRegionsRepositoryError.nativePackIDNotFound
        }
        return nativePackID
    }

    private func replaceRegion(
        _ regionID: String,
        transform: (OfflineRegionListItem) -> OfflineRegionListItem
    ) {
        apply(
            OfflineRegionVisibilitySplit(
                regions: allRegions.map { region in
                    guard region.id == regionID else {
                        return region
                    }
                    return transform(region)
                }
            )
        )
    }

    private func removeRegion(_ regionID: String) {
        apply(OfflineRegionVisibilitySplit(regions: allRegions.filter { $0.id != regionID }))
    }
}

private extension RegionBounds {
    var isValidOfflineRegionBounds: Bool {
        north >= -90 && north <= 90 &&
        south >= -90 && south <= 90 &&
        east >= -180 && east <= 180 &&
        west >= -180 && west <= 180
    }
}
