import Foundation

enum SelectedMapTargetKind: String, Equatable, Sendable, Codable {
    case online
    case offline
}

struct SelectedOnlineMapTarget: Equatable, Sendable, Codable {
    let regionID: String

    init?(regionID: String) {
        let trimmedRegionID = regionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegionID.isEmpty else {
            return nil
        }
        self.regionID = trimmedRegionID
    }
}

struct SelectedOfflineMapTarget: Equatable, Sendable, Codable {
    let offlineRegionID: String
    let sourceRegionID: String?
    let metadataJSON: String?
    let styleURI: String?

    init?(
        offlineRegionID: String,
        sourceRegionID: String? = nil,
        metadataJSON: String? = nil,
        styleURI: String? = nil
    ) {
        let trimmedOfflineRegionID = offlineRegionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedOfflineRegionID.isEmpty else {
            return nil
        }

        let trimmedSourceRegionID = sourceRegionID?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        let trimmedMetadataJSON = metadataJSON?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        let trimmedStyleURI = styleURI?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty

        self.offlineRegionID = trimmedOfflineRegionID
        self.sourceRegionID = trimmedSourceRegionID
        self.metadataJSON = trimmedMetadataJSON
        self.styleURI = trimmedStyleURI
    }
}

enum SelectedMapTarget: Equatable, Sendable, Codable {
    case online(SelectedOnlineMapTarget)
    case offline(SelectedOfflineMapTarget)

    var kind: SelectedMapTargetKind {
        switch self {
        case .online:
            .online
        case .offline:
            .offline
        }
    }

    var concreteTargetID: String {
        switch self {
        case let .online(target):
            target.regionID
        case let .offline(target):
            target.offlineRegionID
        }
    }

    var canonicalRegionID: String? {
        switch self {
        case let .online(target):
            target.regionID
        case let .offline(target):
            target.sourceRegionID
        }
    }

    var onlineTarget: SelectedOnlineMapTarget? {
        guard case let .online(target) = self else {
            return nil
        }
        return target
    }

    var offlineTarget: SelectedOfflineMapTarget? {
        guard case let .offline(target) = self else {
            return nil
        }
        return target
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
