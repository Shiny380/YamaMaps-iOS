import Foundation

enum MapOpenKeyKind: String, Equatable, Sendable, Codable {
    case online
    case offline
}

struct MapOpenKey: RawRepresentable, Equatable, Sendable, Codable {
    let rawValue: String

    init?(rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        self.rawValue = trimmed
    }

    init?(onlineRegionID: String) {
        let trimmedRegionID = onlineRegionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegionID.isEmpty else {
            return nil
        }
        self.rawValue = "online:\(trimmedRegionID)"
    }

    init?(offlineRegionID: String) {
        let trimmedRegionID = offlineRegionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegionID.isEmpty else {
            return nil
        }
        self.rawValue = "offline:\(trimmedRegionID)"
    }

    init?(target: SelectedMapTarget?) {
        guard let target else {
            return nil
        }

        switch target {
        case let .online(onlineTarget):
            self.init(onlineRegionID: onlineTarget.regionID)
        case let .offline(offlineTarget):
            self.init(offlineRegionID: offlineTarget.offlineRegionID)
        }
    }

    var kind: MapOpenKeyKind? {
        guard let separatorIndex = rawValue.firstIndex(of: ":") else {
            return nil
        }
        return MapOpenKeyKind(rawValue: String(rawValue[..<separatorIndex]))
    }

    var concreteMapIdentifier: String? {
        guard let separatorIndex = rawValue.firstIndex(of: ":") else {
            return nil
        }
        let suffix = rawValue[rawValue.index(after: separatorIndex)...]
        return suffix.isEmpty ? nil : String(suffix)
    }
}

func resolveLayerOverrideKey(
    mapOpenKey: MapOpenKey?,
    styleID: String?,
    styleURI: String?
) -> String? {
    let resolvedMapKey = mapOpenKey?.rawValue
    let resolvedStyleKey = styleID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        ?? styleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty

    guard let resolvedMapKey, let resolvedStyleKey else {
        return nil
    }

    return "\(resolvedMapKey)|\(resolvedStyleKey)"
}

func shouldRestoreSavedCamera(
    previousMapOpenKey: MapOpenKey?,
    nextMapOpenKey: MapOpenKey?,
    savedCamera: SavedMapCamera?
) -> Bool {
    previousMapOpenKey != nil && previousMapOpenKey == nextMapOpenKey && savedCamera != nil
}

func shouldDiscardWorkInProgressForRegionOpen(
    previousMapOpenKey: MapOpenKey?,
    nextMapOpenKey: MapOpenKey?
) -> Bool {
    previousMapOpenKey != nil && nextMapOpenKey != nil && previousMapOpenKey != nextMapOpenKey
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
