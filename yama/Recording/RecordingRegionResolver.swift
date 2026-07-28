import Foundation

func resolveRecordingRegionID(
    onlineRegion: NavRegion?,
    offlineMetadata: OfflineRegionMetadata?,
    activeRegionID: String?,
    selectedTarget: SelectedMapTarget?
) -> String? {
    onlineRegion?.id.nilIfBlank
        ?? offlineMetadata?.sourceRegionID?.nilIfBlank
        ?? activeRegionID?.nilIfBlank
        ?? selectedTarget?.onlineTarget?.regionID.nilIfBlank
        ?? selectedTarget?.offlineTarget?.offlineRegionID.nilIfBlank
}

func resolveRecordingPickerRegionLabel(
    onlineRegion: NavRegion?,
    activeRegionName: String?,
    activeRegionID: String?,
    offlineMetadata: OfflineRegionMetadata?,
    selectedTarget: SelectedMapTarget?
) -> String? {
    if let onlineRegion {
        return activeRegionName?.nilIfBlank
            ?? onlineRegion.name.nilIfBlank
            ?? resolveRecordingRegionID(
                onlineRegion: onlineRegion,
                offlineMetadata: offlineMetadata,
                activeRegionID: activeRegionID,
                selectedTarget: selectedTarget
            )
    }

    return resolveOfflineRecordingRegionLabel(
        offlineMetadata: offlineMetadata,
        activeRegionID: activeRegionID,
        selectedTarget: selectedTarget
    ) ?? resolveRecordingRegionID(
        onlineRegion: onlineRegion,
        offlineMetadata: offlineMetadata,
        activeRegionID: activeRegionID,
        selectedTarget: selectedTarget
    )
}

func resolveCurrentRecordingRegionMetadata(
    onlineRegion: NavRegion?,
    offlineMetadata: OfflineRegionMetadata?,
    activeRegionID: String?,
    activeRegionName: String?,
    selectedTarget: SelectedMapTarget?,
    currentMapOpenKey: MapOpenKey?,
    activeRegionBounds: RegionBounds?
) -> RecordingRegionMetadata? {
    let regionName: String?
    if let onlineRegion {
        regionName = activeRegionName?.nilIfBlank ?? onlineRegion.name.nilIfBlank
    } else {
        regionName = resolveOfflineRecordingRegionLabel(
            offlineMetadata: offlineMetadata,
            activeRegionID: activeRegionID,
            selectedTarget: selectedTarget
        )
    }

    let regionID = resolveRecordingRegionID(
        onlineRegion: onlineRegion,
        offlineMetadata: offlineMetadata,
        activeRegionID: activeRegionID,
        selectedTarget: selectedTarget
    )

    guard regionName != nil || regionID != nil else {
        return nil
    }

    return RecordingRegionMetadata(
        regionID: regionID,
        regionName: regionName,
        regionSlug: slugifyRecordingRegion(regionName ?? regionID),
        source: onlineRegion != nil ? "online" : "offline",
        mapOpenKey: currentMapOpenKey?.rawValue,
        bounds: activeRegionBounds.map { RecordingRegionBounds($0) }
    )
}

private func resolveOfflineRecordingRegionLabel(
    offlineMetadata: OfflineRegionMetadata?,
    activeRegionID: String?,
    selectedTarget: SelectedMapTarget?
) -> String? {
    offlineMetadata?.sourceRegionName?.nilIfBlank
        ?? offlineMetadata?.sourceRegionID?.nilIfBlank
        ?? activeRegionID?.nilIfBlank
        ?? offlineMetadata?.regionID?.nilIfBlank
        ?? selectedTarget?.offlineTarget?.offlineRegionID.nilIfBlank
}

private func slugifyRecordingRegion(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
        return nil
    }

    let lowercase = value.lowercased()
    let replaced = lowercase.replacingOccurrences(
        of: "[^a-z0-9_-]+",
        with: "_",
        options: .regularExpression
    )
    let squashed = replaced.replacingOccurrences(
        of: "_+",
        with: "_",
        options: .regularExpression
    )
    let trimmed = squashed.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    return trimmed.isEmpty ? nil : trimmed
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
