import Foundation

struct NativeOfflinePackRecord: Equatable, Sendable {
    let nativePackID: String
    let metadataJSON: String?
    let styleURI: String?

    init(nativePackID: String, metadataJSON: String? = nil, styleURI: String? = nil) {
        self.nativePackID = nativePackID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.metadataJSON = metadataJSON?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.styleURI = styleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

struct NativeOfflinePackStatus: Equatable, Sendable {
    let completedResourceCount: Int
    let requiredResourceCount: Int
    let isComplete: Bool

    init(completedResourceCount: Int, requiredResourceCount: Int, isComplete: Bool? = nil) {
        self.completedResourceCount = completedResourceCount
        self.requiredResourceCount = requiredResourceCount
        self.isComplete = isComplete ?? (requiredResourceCount > 0 && completedResourceCount >= requiredResourceCount)
    }
}

struct NativeOfflinePackCreateRequest: Equatable, Sendable {
    let nativePackID: String
    let styleURI: String
    let bounds: RegionBounds
    let minZoom: Double
    let maxZoom: Double
    let metadataJSON: String
}

enum NativeOfflinePackManagerError: Error, Equatable {
    case unsupported
    case invalidStyleURI
    case metadataEncodingFailed
    case packNotFound
    case createFailed(String)
    case updateFailed(String)
    case deleteFailed(String)
}

protocol NativeOfflinePackManaging: Sendable {
    func listPacks() async throws -> [NativeOfflinePackRecord]
    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus?
    func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus>
    func activatePack(nativePackID: String) async
    func createPack(_ request: NativeOfflinePackCreateRequest) async throws -> NativeOfflinePackRecord
    func updateMetadata(nativePackID: String, metadataJSON: String) async throws
    func deletePack(nativePackID: String) async throws
}

struct NoopNativeOfflinePackManager: NativeOfflinePackManaging {
    init() {}

    func listPacks() async throws -> [NativeOfflinePackRecord] { [] }
    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus? { nil }
    func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus> { AsyncStream { $0.finish() } }
    func activatePack(nativePackID: String) async {}
    func createPack(_ request: NativeOfflinePackCreateRequest) async throws -> NativeOfflinePackRecord {
        throw NativeOfflinePackManagerError.unsupported
    }
    func updateMetadata(nativePackID: String, metadataJSON: String) async throws {
        throw NativeOfflinePackManagerError.unsupported
    }
    func deletePack(nativePackID: String) async throws {
        throw NativeOfflinePackManagerError.unsupported
    }
}

struct OfflineRegionBootstrapResult: Equatable, Sendable {
    let split: OfflineRegionVisibilitySplit
    let activatedNativePackIDs: [String]
    let skippedNativePackIDs: [String]
    let nativePackIDsByRegionID: [String: String]

    init(
        split: OfflineRegionVisibilitySplit,
        activatedNativePackIDs: [String],
        skippedNativePackIDs: [String],
        nativePackIDsByRegionID: [String: String]
    ) {
        self.split = split
        self.activatedNativePackIDs = activatedNativePackIDs
        self.skippedNativePackIDs = skippedNativePackIDs
        self.nativePackIDsByRegionID = nativePackIDsByRegionID
    }

    static let empty = OfflineRegionBootstrapResult(
        split: OfflineRegionVisibilitySplit.empty,
        activatedNativePackIDs: [],
        skippedNativePackIDs: [],
        nativePackIDsByRegionID: [:]
    )
}

private enum OfflineRegionBootstrapBuilder {
    static func result(
        regions: [OfflineRegionListItem],
        activatedNativePackIDs: [String],
        skippedNativePackIDs: [String],
        nativePackIDsByRegionID: [String: String]
    ) -> OfflineRegionBootstrapResult {
        OfflineRegionBootstrapResult(
            split: OfflineRegionVisibilitySplit(regions: regions),
            activatedNativePackIDs: activatedNativePackIDs,
            skippedNativePackIDs: skippedNativePackIDs,
            nativePackIDsByRegionID: nativePackIDsByRegionID
        )
    }

    static func item(
        from pack: NativeOfflinePackRecord,
        status: NativeOfflinePackStatus?
    ) -> OfflineRegionListItem? {
        guard let metadata = decodeOfflineRegionMetadata(pack.metadataJSON) else {
            return nil
        }

        return OfflineRegionListItem(
            id: metadata.regionID ?? pack.nativePackID,
            userLabel: metadata.userLabel ?? "Unnamed Region",
            bounds: metadata.bounds ?? RegionBounds(north: 0, east: 0, south: 0, west: 0),
            sourceRegionID: metadata.sourceRegionID,
            isDefaultRegion: metadata.isDefaultRegion,
            isHidden: metadata.isHidden,
            downloadPercent: status.flatMap(calculateOfflineDownloadPercent),
            metadataJSON: pack.metadataJSON,
            styleURI: metadata.url ?? pack.styleURI
        )
    }
}

@MainActor
final class OfflineRegionBootstrapRepository {
    private let manager: any NativeOfflinePackManaging
    private var cachedResult: OfflineRegionBootstrapResult
    private var initialized = false

    init(manager: (any NativeOfflinePackManaging)? = nil) {
        self.manager = manager ?? NoopNativeOfflinePackManager()
        self.cachedResult = .empty
    }

    func initializeIfNeeded() async -> OfflineRegionBootstrapResult {
        if initialized {
            return cachedResult
        }

        let packs = (try? await manager.listPacks()) ?? []
        var regions: [OfflineRegionListItem] = []
        var activated: [String] = []
        var skipped: [String] = []
        var nativePackIDsByRegionID: [String: String] = [:]

        for pack in packs {
            let status = try? await manager.status(for: pack.nativePackID)
            guard let region = OfflineRegionBootstrapBuilder.item(from: pack, status: status) else {
                skipped.append(pack.nativePackID)
                continue
            }
            regions.append(region)
            nativePackIDsByRegionID[region.id] = pack.nativePackID
            await manager.activatePack(nativePackID: pack.nativePackID)
            activated.append(pack.nativePackID)
        }

        cachedResult = OfflineRegionBootstrapBuilder.result(
            regions: regions,
            activatedNativePackIDs: activated,
            skippedNativePackIDs: skipped,
            nativePackIDsByRegionID: nativePackIDsByRegionID
        )
        initialized = true
        return cachedResult
    }

    func currentResult() -> OfflineRegionBootstrapResult {
        cachedResult
    }
}

func bootstrapOfflineRegionItem(
    from pack: NativeOfflinePackRecord,
    status: NativeOfflinePackStatus?
) -> OfflineRegionListItem? {
    OfflineRegionBootstrapBuilder.item(from: pack, status: status)
}

func calculateOfflineDownloadPercent(_ status: NativeOfflinePackStatus) -> Int? {
    guard status.requiredResourceCount > 0 else {
        return 0
    }

    let percent = max(
        0,
        min(100, (100 * status.completedResourceCount) / status.requiredResourceCount)
    )
    return status.isComplete || percent >= 100 ? nil : percent
}

func decodeOfflineRegionMetadata(_ metadataJSON: String?) -> OfflineRegionMetadata? {
    guard let metadataJSON,
          let data = metadataJSON.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return nil
    }
    return offlineRegionMetadata(from: json)
}

func parseOfflineRegionMetadata(_ metadataJSON: String?) -> OfflineRegionMetadata {
    guard let metadata = decodeOfflineRegionMetadata(metadataJSON) else {
        return OfflineRegionMetadata()
    }
    return metadata
}

func renameOfflineRegionMetadataUserLabel(
    metadataJSON: String?,
    userLabel: String
) -> String? {
    guard let metadataJSON,
          let data = metadataJSON.data(using: .utf8),
          var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        return nil
    }

    json["user_label"] = userLabel
    guard let encoded = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else {
        return nil
    }
    return String(decoding: encoded, as: UTF8.self)
}

func buildHiddenDefaultOfflineRegionMetadata(
    sourceRegionID: String,
    sourceRegionName: String,
    styleURI: String,
    styleID: String?,
    bounds: RegionBounds
) -> String? {
    let regionID = "region-default-\(sourceRegionID)"
    return encodeOfflineRegionMetadata(
        OfflineRegionMetadata(
            regionID: regionID,
            sourceRegionID: sourceRegionID,
            sourceRegionName: sourceRegionName,
            userLabel: regionID,
            url: styleURI,
            styleID: styleID,
            selectedSourceIDs: [],
            isDefaultRegion: true,
            isHidden: true,
            bounds: bounds
        )
    )
}

func buildVisibleOfflineRegionMetadata(
    regionID: String,
    sourceRegionID: String,
    sourceRegionName: String,
    userLabel: String,
    styleURI: String,
    styleID: String?,
    selectedSourceIDs: [String],
    bounds: RegionBounds
) -> String? {
    encodeOfflineRegionMetadata(
        OfflineRegionMetadata(
            regionID: regionID,
            sourceRegionID: sourceRegionID,
            sourceRegionName: sourceRegionName,
            userLabel: userLabel,
            url: styleURI,
            styleID: styleID,
            selectedSourceIDs: selectedSourceIDs,
            isDefaultRegion: false,
            isHidden: false,
            bounds: bounds
        )
    )
}

func encodeOfflineRegionMetadata(_ metadata: OfflineRegionMetadata) -> String? {
    var json: [String: Any] = [
        "region_id": metadata.regionID ?? NSNull(),
        "source_region_id": metadata.sourceRegionID ?? NSNull(),
        "source_region_name": metadata.sourceRegionName ?? NSNull(),
        "user_label": metadata.userLabel ?? NSNull(),
        "url": metadata.url ?? NSNull(),
        "style_id": metadata.styleID ?? NSNull(),
        "selected_source_ids": metadata.selectedSourceIDs,
        "is_default_region": metadata.isDefaultRegion,
        "is_hidden": metadata.isHidden,
    ]
    if let bounds = metadata.bounds {
        json["bounds"] = [
            "latN": bounds.north,
            "lonE": bounds.east,
            "latS": bounds.south,
            "lonW": bounds.west,
        ]
    }

    guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else {
        return nil
    }
    return String(decoding: data, as: UTF8.self)
}

private func offlineRegionMetadata(from json: [String: Any]) -> OfflineRegionMetadata {
    func stringValue(for key: String) -> String? {
        (json[key] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
    }

    let selectedSourceIDs = (json["selected_source_ids"] as? [Any])?
        .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        ?? []
    let bounds: RegionBounds? = {
        guard let boundsJSON = json["bounds"] as? [String: Any],
              let north = boundsJSON["latN"] as? Double,
              let east = boundsJSON["lonE"] as? Double,
              let south = boundsJSON["latS"] as? Double,
              let west = boundsJSON["lonW"] as? Double else {
            return nil
        }
        return RegionBounds(north: north, east: east, south: south, west: west)
    }()

    return OfflineRegionMetadata(
        regionID: stringValue(for: "region_id"),
        sourceRegionID: stringValue(for: "source_region_id"),
        sourceRegionName: stringValue(for: "source_region_name"),
        userLabel: stringValue(for: "user_label"),
        url: stringValue(for: "url"),
        styleID: stringValue(for: "style_id"),
        selectedSourceIDs: selectedSourceIDs,
        isDefaultRegion: (json["is_default_region"] as? Bool) ?? false,
        isHidden: (json["is_hidden"] as? Bool) ?? false,
        bounds: bounds
    )
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
