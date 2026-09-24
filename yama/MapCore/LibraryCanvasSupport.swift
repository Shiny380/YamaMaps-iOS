import Foundation

struct LibraryOfflineRegionSource: Equatable, Sendable {
    let regionID: String?
    let sourceRegionID: String?
    let sourceRegionName: String?

    init(
        regionID: String? = nil,
        sourceRegionID: String? = nil,
        sourceRegionName: String? = nil
    ) {
        self.regionID = regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionID = sourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionName = sourceRegionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

enum LibraryCanvasSyncBadge: Equatable {
    case localOnly
    case remoteMissing
    case clean
    case dirty
    case syncing
    case outOfDate
    case conflict
    case error
}

struct LibraryCanvasSyncUIState: Equatable {
    let badge: LibraryCanvasSyncBadge
    let label: String
    let retryAvailable: Bool
    let conflictPrompt: GeoJSONSyncConflictPrompt?
}

extension LibraryCanvasSyncUIState {
    var chip: LibrarySyncStatusChip {
        let kind: LibrarySyncStatusChipKind = switch badge {
        case .localOnly: .localOnly
        case .remoteMissing: .failed
        case .clean: .synced
        case .dirty: .pending
        case .syncing: .syncing
        case .outOfDate, .conflict, .error: .warning
        }
        return LibrarySyncStatusChip(kind: kind, label: label)
    }
}

struct LibraryCanvasRow: Equatable {
    let regionID: String
    let regionDisplayLabel: String
    let updatedAtEpochMilliseconds: Int64
    let canvas: SavedCanvas
    let sync: LibraryCanvasSyncUIState

    init(
        regionID: String,
        regionDisplayLabel: String,
        updatedAtEpochMilliseconds: Int64,
        canvas: SavedCanvas,
        sync: LibraryCanvasSyncUIState? = nil
    ) {
        self.regionID = regionID
        self.regionDisplayLabel = regionDisplayLabel
        self.updatedAtEpochMilliseconds = updatedAtEpochMilliseconds
        self.canvas = canvas
        self.sync = sync ?? buildLibraryCanvasSyncUIState(canvas: canvas)
    }

    var showsPublishedBadge: Bool {
        canvas.publish.isPublished
    }
}

struct CloudOnlyPlanRow: Equatable, Identifiable {
    let summary: GeoJSONPrivateDocumentListItem
    let inferredRegionID: String?
    let regionDisplayLabel: String

    var id: String { summary.documentID }
}

func cloudOnlyPlans(forRegionID regionID: String?, from rows: [CloudOnlyPlanRow]) -> [CloudOnlyPlanRow] {
    let normalizedRegionID = normalizedLibraryRegionID(regionID)
    return rows.filter { normalizedLibraryRegionID($0.inferredRegionID) == normalizedRegionID }
}

func filteredCloudOnlyActivities(forRegionID regionID: String?, from rows: [CloudOnlyActivityRow]) -> [CloudOnlyActivityRow] {
    let normalizedRegionID = normalizedLibraryRegionID(regionID)
    return rows.filter { normalizedLibraryRegionID($0.inferredRegionID) == normalizedRegionID }
}

func normalizedLibraryRegionID(_ regionID: String?) -> String? {
    regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
}

enum LibraryPlanRow: Equatable {
    case local(LibraryCanvasRow)
    case cloud(CloudOnlyPlanRow)

    var id: String {
        switch self {
        case .local(let row): "local:\(row.canvas.id)"
        case .cloud(let row): "cloud:\(row.id)"
        }
    }
}

struct LibraryRecordingRow: Equatable {
    let regionID: String
    let regionDisplayLabel: String
    let createdAtEpochMilliseconds: Int64
    let recording: SavedRouteRecording
    let activitySyncState: ActivitySyncState?

    var sync: LibraryActivitySyncUIState {
        buildLibraryActivitySyncUIState(state: activitySyncState)
    }
}

struct LibraryRegionGroup<Item: Equatable>: Equatable {
    let regionID: String
    let regionDisplayLabel: String
    let items: [Item]
}

struct PendingLibraryCanvasNavigation: Equatable {
    let request: LibraryCanvasOpenPayload
    let currentRegionID: String
    let currentSavedCanvases: [SavedCanvas]
}

enum LibraryMessages {
    static let unavailableRegion = "Region for library item not available in app."
    static let failedToSavePlan = "Failed to save plan"
}

enum LibraryCanvasOpenDecision: Equatable {
    case navigate(LibraryCanvasOpenPayload)
    case promptToSave(PendingLibraryCanvasNavigation, saveName: String)
    case showError(String)
}

func buildLibraryOfflineRegionSources(
    offlineRegions: [OfflineRegionListItem]
) -> [LibraryOfflineRegionSource] {
    offlineRegions.map { region in
        let metadata = parseOfflineRegionMetadata(region.metadataJSON)
        return LibraryOfflineRegionSource(
            regionID: metadata.regionID,
            sourceRegionID: metadata.sourceRegionID ?? region.sourceRegionID,
            sourceRegionName: metadata.sourceRegionName
        )
    }
}

func buildLibraryRegionLabels(
    availableRegionsRoot: NavRegion?,
    offlineSources: [LibraryOfflineRegionSource]
) -> [String: String] {
    var labelsByID: [String: String] = [:]

    flattenNavRegions(availableRegionsRoot).forEach { region in
        let normalizedRegionID = region.id.normalizedOrNil
        guard let normalizedRegionID else {
            return
        }
        labelsByID[normalizedRegionID] = labelsByID[normalizedRegionID] ?? region.name.normalizedOrNil ?? normalizedRegionID
    }

    offlineSources.forEach { source in
        let regionID = source.regionID?.normalizedOrNil
        let sourceRegionID = source.sourceRegionID?.normalizedOrNil
        let displayLabel = source.sourceRegionName?.normalizedOrNil ?? sourceRegionID ?? regionID
        guard let displayLabel else {
            return
        }
        if let sourceRegionID {
            labelsByID[sourceRegionID] = labelsByID[sourceRegionID] ?? displayLabel
        }
        if let regionID {
            labelsByID[regionID] = labelsByID[regionID] ?? displayLabel
        }
    }

    return labelsByID
}

func resolveLibraryRegionDisplayLabel(
    regionID: String,
    regionLabelsByID: [String: String]
) -> String {
    guard let normalizedRegionID = regionID.normalizedOrNil else {
        return "Unknown region"
    }
    return regionLabelsByID[normalizedRegionID]?.normalizedOrNil ?? normalizedRegionID
}

func buildCanvasLibraryGroups(
    canvases: [SavedCanvas],
    regionLabelsByID: [String: String]
) -> [LibraryRegionGroup<LibraryCanvasRow>] {
    buildLibraryRegionGroups(
        items: canvases,
        regionIDSelector: \SavedCanvas.regionID,
        timestampSelector: \SavedCanvas.updatedAtEpochMilliseconds,
        regionLabelsByID: regionLabelsByID
    ) { canvas, regionID, regionDisplayLabel in
        LibraryCanvasRow(
            regionID: regionID,
            regionDisplayLabel: regionDisplayLabel,
            updatedAtEpochMilliseconds: canvas.updatedAtEpochMilliseconds,
            canvas: canvas
        )
    }
}

func buildCloudOnlyPlanRows(
    cacheEntries: [GeoJSONRemoteCacheEntry],
    localCanvases: [SavedCanvas],
    regionLabelsByID: [String: String]
) -> [CloudOnlyPlanRow] {
    let localDocumentIDs = Set(localCanvases.compactMap { $0.cloud.cloudDocumentID?.normalizedOrNil })
    return cacheEntries
        .filter { !localDocumentIDs.contains($0.summary.documentID) }
        .map { entry in
            let regionID = entry.inferredRegionID?.normalizedOrNil
            return CloudOnlyPlanRow(
                summary: entry.summary,
                inferredRegionID: regionID,
                regionDisplayLabel: regionID.map {
                    resolveLibraryRegionDisplayLabel(regionID: $0, regionLabelsByID: regionLabelsByID)
                } ?? "Cloud plans"
            )
        }
}

func buildPlanLibraryGroups(
    localGroups: [LibraryRegionGroup<LibraryCanvasRow>],
    cloudOnlyRows: [CloudOnlyPlanRow]
) -> [LibraryRegionGroup<LibraryPlanRow>] {
    var rowsByRegion = Dictionary(uniqueKeysWithValues: localGroups.map {
        ($0.regionID, ($0.regionDisplayLabel, $0.items.map(LibraryPlanRow.local)))
    })
    for row in cloudOnlyRows {
        let regionID = row.inferredRegionID ?? "cloud-plans"
        var group = rowsByRegion[regionID] ?? (row.regionDisplayLabel, [])
        group.1.append(.cloud(row))
        rowsByRegion[regionID] = group
    }
    return rowsByRegion.map { regionID, group in
        LibraryRegionGroup(
            regionID: regionID,
            regionDisplayLabel: group.0,
            items: group.1.sorted(by: libraryPlanRowTimestampDescending)
        )
    }
    .sorted {
        let comparison = $0.regionDisplayLabel.localizedCaseInsensitiveCompare($1.regionDisplayLabel)
        return comparison == .orderedSame ? $0.regionID < $1.regionID : comparison == .orderedAscending
    }
}

func buildRecordingLibraryGroups(
    recordings: [SavedRouteRecording],
    regionLabelsByID: [String: String],
    activitySyncStates: [String: ActivitySyncState] = [:]
) -> [LibraryRegionGroup<LibraryRecordingRow>] {
    buildLibraryRegionGroups(
        items: recordings,
        regionIDSelector: { $0.regionMetadata.regionID ?? "" },
        timestampSelector: \SavedRouteRecording.savedAtEpochMilliseconds,
        regionLabelsByID: regionLabelsByID
    ) { recording, regionID, regionDisplayLabel in
        LibraryRecordingRow(
            regionID: regionID,
            regionDisplayLabel: regionDisplayLabel,
            createdAtEpochMilliseconds: recording.savedAtEpochMilliseconds,
            recording: recording,
            activitySyncState: activitySyncStates[recording.id]
        )
    }
}

enum LibrarySyncStatusChipKind: Equatable, Sendable {
    case localOnly
    case pending
    case syncing
    case synced
    case syncOff
    case paused
    case failed
    case removing
    case cloud
    case warning
}

struct LibrarySyncStatusChip: Equatable, Sendable {
    let kind: LibrarySyncStatusChipKind
    let label: String
}

enum LibraryActivitySyncAction: Equatable, Sendable {
    case enable
    case retry
    case disable

    var label: String {
        switch self {
        case .enable: "Enable sync"
        case .retry: "Retry sync"
        case .disable: "Disable sync"
        }
    }
}

struct LibraryActivitySyncUIState: Equatable, Sendable {
    let chip: LibrarySyncStatusChip
    let action: LibraryActivitySyncAction?

    static let cloudOnly = LibraryActivitySyncUIState(
        chip: LibrarySyncStatusChip(kind: .cloud, label: "Cloud"),
        action: nil
    )
}

enum ActivitySyncPresentationSource: Equatable, Sendable {
    case cloudOnly
    case local(ActivitySyncState?)
}

func buildLibraryActivitySyncUIState(source: ActivitySyncPresentationSource) -> LibraryActivitySyncUIState {
    switch source {
    case .cloudOnly:
        LibraryActivitySyncUIState.cloudOnly
    case let .local(state):
        buildLibraryActivitySyncUIState(state: state)
    }
}

func buildLibraryActivitySyncUIState(state: ActivitySyncState?) -> LibraryActivitySyncUIState {
    guard let state else {
        return LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .localOnly, label: "Local only"), action: .enable)
    }
    if state.deletionPending {
        return LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .removing, label: "Removing"), action: nil)
    }
    if !state.syncEnabled {
        return LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .syncOff, label: "Sync off"), action: .enable)
    }
    return switch state.status {
    case .localOnly:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .localOnly, label: "Local only"), action: .enable)
    case .remoteMissing:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .failed, label: "Cloud copy removed"), action: .enable)
    case .dirty:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .pending, label: "Sync pending"), action: .disable)
    case .syncing:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .syncing, label: "Syncing"), action: nil)
    case .clean:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .synced, label: "Synced"), action: .disable)
    case .paused:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .paused, label: "Sync paused"), action: nil)
    case .error:
        LibraryActivitySyncUIState(chip: LibrarySyncStatusChip(kind: .failed, label: "Sync failed"), action: .retry)
    }
}

func buildLibraryCanvasSyncUIState(canvas: SavedCanvas) -> LibraryCanvasSyncUIState {
    switch canvas.cloud.syncStatus {
    case .localOnly:
        if canvas.cloud.deleteState == .remoteMissing {
            return LibraryCanvasSyncUIState(
                badge: .remoteMissing,
                label: "Cloud copy removed",
                retryAvailable: false,
                conflictPrompt: nil
            )
        }
        return LibraryCanvasSyncUIState(
            badge: .localOnly,
            label: "Local only",
            retryAvailable: false,
            conflictPrompt: nil
        )
    case .clean:
        return LibraryCanvasSyncUIState(
            badge: .clean,
            label: "Synced",
            retryAvailable: false,
            conflictPrompt: nil
        )
    case .dirty:
        return LibraryCanvasSyncUIState(
            badge: .dirty,
            label: "Sync pending",
            retryAvailable: true,
            conflictPrompt: nil
        )
    case .syncing:
        return LibraryCanvasSyncUIState(
            badge: .syncing,
            label: "Syncing",
            retryAvailable: false,
            conflictPrompt: nil
        )
    case .outOfDate:
        return LibraryCanvasSyncUIState(
            badge: .outOfDate,
            label: "Cloud newer",
            retryAvailable: false,
            conflictPrompt: toGeoJSONSyncConflictPrompt(savedCanvas: canvas)
        )
    case .conflict:
        return LibraryCanvasSyncUIState(
            badge: .conflict,
            label: "Conflict",
            retryAvailable: false,
            conflictPrompt: toGeoJSONSyncConflictPrompt(savedCanvas: canvas)
        )
    case .error:
        return LibraryCanvasSyncUIState(
            badge: .error,
            label: "Sync error",
            retryAvailable: true,
            conflictPrompt: nil
        )
    }
}

func buildLibraryCanvasSyncDetailMessage(canvas: SavedCanvas) -> String {
    switch canvas.cloud.syncStatus {
    case .localOnly:
        if canvas.cloud.deleteState == .remoteMissing {
            return canvas.cloud.syncErrorMessage?.trimmedNonEmpty ?? "Cloud copy disappeared. This plan was kept locally only."
        }
        return "This plan only exists on this device until you enable sync."
    case .clean:
        return "Cloud is up to date."
    case .dirty:
        return "Local changes are waiting to sync."
    case .syncing:
        return "Syncing..."
    case .outOfDate:
        return "Newer private cloud version is available. Review sync options before editing further."
    case .conflict:
        return "This plan changed both locally and in cloud. Choose how to resolve conflict."
    case .error:
        return canvas.cloud.syncErrorMessage?.trimmedNonEmpty ?? defaultLibraryCanvasSyncErrorMessage(canvas.cloud.syncErrorCode)
    }
}

func buildLibraryCanvasSyncMetaLine(canvas: SavedCanvas) -> String? {
    var parts: [String] = []
    if let version = canvas.cloud.cloudVersion {
        parts.append("Cloud v\(version)")
    }
    if let sizeLabel = libraryDocumentSizeString(canvas.cloud.cloudSizeBytes) {
        parts.append(sizeLabel)
    }
    if let syncedAt = canvas.cloud.lastSyncSucceededAtEpochMilliseconds {
        parts.append("Last synced \(formatLibraryDateTime(epochMilliseconds: syncedAt))")
    } else if let attemptedAt = canvas.cloud.lastSyncAttemptAtEpochMilliseconds {
        parts.append("Last tried \(formatLibraryDateTime(epochMilliseconds: attemptedAt))")
    }
    return parts.isEmpty ? nil : parts.joined(separator: " • ")
}

func buildLibraryEnableSyncSuccessMessage(canvas: SavedCanvas) -> String {
    "Sync enabled. Uploading latest plan."
}

func buildLibraryDisableSyncSuccessMessage(canvas: SavedCanvas) -> String {
    canvas.publish.isPublished
        ? "Private sync disabled. Published copy deleted."
        : "Sync disabled. Plan kept local only."
}

func buildLibraryDeleteCanvasSuccessMessage(deleteCloudCopy: Bool) -> String {
    deleteCloudCopy ? "Plan deleted from device and cloud." : "Plan deleted from this device."
}

func buildLibraryConflictResolutionSuccessMessage(action: GeoJSONSyncConflictAction) -> String {
    switch action {
    case .syncLocal:
        "Local plan replaced with cloud version."
    case .copyAndSync:
        "Created local copy, then synced cloud version."
    case .overwriteLocal:
        "Local changes discarded in favor of cloud version."
    case .overwriteCloud:
        "Cloud version overwritten with local plan."
    }
}

func buildLibraryRetrySyncSuccessMessage() -> String {
    "Plan sync finished."
}

func resolveLibraryCanvasOpenDecision(
    savedCanvas: SavedCanvas,
    requestToken: Int,
    currentRegionID: String?,
    drawingCanvasSession: DrawingCanvasSessionState,
    currentSavedCanvases: [SavedCanvas],
    targetRegionID: String?
) -> LibraryCanvasOpenDecision {
    guard let targetRegionID else {
        return .showError(LibraryMessages.unavailableRegion)
    }

    let request = LibraryCanvasOpenPayload(
        requestToken: requestToken,
        regionID: targetRegionID,
        canvasID: savedCanvas.id,
        canvasName: drawingNameDisplayValue(savedCanvas.name)
    )

    let shouldGateRegionChange = currentRegionID != nil &&
        currentRegionID != targetRegionID &&
        hasUnsavedCanvasChanges(drawingCanvasSession: drawingCanvasSession)

    guard shouldGateRegionChange, let currentRegionID else {
        return .navigate(request)
    }

    return .promptToSave(
        PendingLibraryCanvasNavigation(
            request: request,
            currentRegionID: currentRegionID,
            currentSavedCanvases: currentSavedCanvases
        ),
        saveName: resolveCanvasCloseDialogPrefillName(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: currentSavedCanvases
        )
    )
}

func resolveCanvasResolvedMapOpenAction(
    _ action: ResolvedMapSceneOpenAction?
) -> LibraryCanvasOpenPayload? {
    guard case let .openCanvas(payload) = action else {
        return nil
    }
    return payload
}

func resolveImportedGeoJSONResolvedMapOpenAction(
    _ action: ResolvedMapSceneOpenAction?
) -> ImportedGeoJSONOpenPayload? {
    guard case let .openImportedGeoJSON(payload) = action else {
        return nil
    }
    return payload
}

func shouldAutoRefreshPublishState(canvas: SavedCanvas) -> Bool {
    canvas.publish.isPublished
}

func canRebuildPublishedSnapshot(canvas: SavedCanvas) -> Bool {
    guard let publishedSourceVersion = canvas.publish.publishedSourceVersion,
          let cloudVersion = canvas.cloud.cloudVersion else {
        return false
    }
    return publishedSourceVersion != cloudVersion
}

func buildPublishedVersionSummary(sourceVersion: Int?, localCloudVersion: Int?) -> String? {
    switch (sourceVersion, localCloudVersion) {
    case let (.some(sourceVersion), .some(localCloudVersion)):
        return "Published v\(sourceVersion) • local v\(localCloudVersion)"
    case let (.some(sourceVersion), .none):
        return "Published v\(sourceVersion)"
    default:
        return nil
    }
}

func libraryPublishActionProgressMessage(_ action: SavedCanvasPublishAction) -> String {
    switch action {
    case .load:
        "Loading publish status..."
    case .publish:
        "Publishing this plan..."
    case .applyMetadata:
        "Applying published metadata..."
    case .rebuild:
        "Republishing new version..."
    case .unpublish:
        "Removing published copy..."
    }
}

func formatLibraryDateTime(epochMilliseconds: Int64) -> String {
    DateFormatter.libraryUpdatedAt.string(from: Date(timeIntervalSince1970: TimeInterval(epochMilliseconds) / 1_000))
}

func formatLibraryPublishedDateTime(_ value: String?) -> String? {
    guard let value = value?.trimmedNonEmpty else {
        return nil
    }
    return libraryDate(from: value).map(DateFormatter.libraryUpdatedAt.string(from:)) ?? value
}

func formatLibraryPublishedDate(_ value: String?) -> String? {
    guard let value = value?.trimmedNonEmpty else {
        return nil
    }
    return libraryDate(from: value).map(DateFormatter.libraryDateOnly.string(from:)) ?? value
}

func formatLibraryCloudDateTime(_ value: String?) -> String? {
    guard let value = value?.trimmedNonEmpty,
          let date = libraryDate(from: value) else {
        return nil
    }
    return DateFormatter.libraryUpdatedAt.string(from: date)
}

func libraryDate(from value: String) -> Date? {
    ISO8601DateFormatter.libraryPublishedWithFractional.date(from: value)
        ?? ISO8601DateFormatter.libraryPublished.date(from: value)
}

func libraryDocumentSizeString(_ value: Int64?) -> String? {
    guard let value else {
        return nil
    }
    return ByteCountFormatter.libraryDocument.string(fromByteCount: value)
}

func libraryPlanRowTimestampDescending(_ lhs: LibraryPlanRow, _ rhs: LibraryPlanRow) -> Bool {
    let leftTimestamp = libraryPlanRowTimestamp(lhs)
    let rightTimestamp = libraryPlanRowTimestamp(rhs)
    if leftTimestamp != rightTimestamp {
        return leftTimestamp > rightTimestamp
    }
    return lhs.id < rhs.id
}

private func libraryPlanRowTimestamp(_ row: LibraryPlanRow) -> Date {
    switch row {
    case let .local(row):
        Date(timeIntervalSince1970: TimeInterval(row.updatedAtEpochMilliseconds) / 1_000)
    case let .cloud(row):
        libraryDate(from: row.summary.updatedAt ?? "") ?? .distantFuture
    }
}

private func buildLibraryRegionGroups<Item, Row: Equatable>(
    items: [Item],
    regionIDSelector: (Item) -> String,
    timestampSelector: (Item) -> Int64,
    regionLabelsByID: [String: String],
    rowBuilder: (Item, String, String) -> Row
) -> [LibraryRegionGroup<Row>] {
    let buckets = Dictionary(grouping: items) { item in
        regionIDSelector(item).normalizedOrNil ?? ""
    }

    return buckets.map { regionID, bucketItems in
        let regionDisplayLabel = resolveLibraryRegionDisplayLabel(regionID: regionID, regionLabelsByID: regionLabelsByID)
        return LibraryRegionGroup(
            regionID: regionID,
            regionDisplayLabel: regionDisplayLabel,
            items: bucketItems
                .sorted { timestampSelector($0) > timestampSelector($1) }
                .map { item in
                    rowBuilder(item, regionID, regionDisplayLabel)
                }
        )
    }
    .sorted {
        let leftLabel = $0.regionDisplayLabel.lowercased()
        let rightLabel = $1.regionDisplayLabel.lowercased()
        if leftLabel != rightLabel {
            return leftLabel < rightLabel
        }
        return $0.regionID.lowercased() < $1.regionID.lowercased()
    }
}

private func flattenNavRegions(_ root: NavRegion?) -> [NavRegion] {
    guard let root else {
        return []
    }

    var flattened: [NavRegion] = []
    func visit(_ region: NavRegion) {
        flattened.append(region)
        region.subRegions.forEach(visit)
    }
    visit(root)
    return flattened
}

private func defaultLibraryCanvasSyncErrorMessage(_ code: SavedCanvasCloudErrorCode?) -> String {
    switch code {
    case .unauthorized:
        return "Session expired. Sign in again, then retry sync."
    case .invalidRequest:
        return "Plan could not be synced because server rejected it."
    case .notFound:
        return "Cloud plan could not be found. Review sync options before continuing."
    case .tooLarge:
        return "This plan is too large for cloud sync. Reduce it, then retry."
    case .serverError:
        return "Server failed while syncing this plan. Try again later."
    case .networkError:
        return "Network error while syncing this plan. Check connection and retry."
    case .unknown, .none:
        return "This plan could not be synced right now. Retry when ready."
    }
}

private extension String {
    var normalizedOrNil: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }

    var trimmedNonEmpty: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

private extension DateFormatter {
    static let libraryUpdatedAt: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static let libraryDateOnly: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

private extension ISO8601DateFormatter {
    static let libraryPublished: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static let libraryPublishedWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private extension ByteCountFormatter {
    static let libraryDocument: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        formatter.includesUnit = true
        return formatter
    }()
}
