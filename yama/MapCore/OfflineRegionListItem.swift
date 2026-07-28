import Foundation

struct OfflineRegionListItem: Equatable, Sendable, Codable {
    let id: String
    let userLabel: String
    let bounds: RegionBounds
    let sourceRegionID: String?
    let isDefaultRegion: Bool
    let isHidden: Bool
    let downloadPercent: Int?
    let metadataJSON: String?
    let styleURI: String?

    init(
        id: String,
        userLabel: String,
        bounds: RegionBounds,
        sourceRegionID: String? = nil,
        isDefaultRegion: Bool = false,
        isHidden: Bool = false,
        downloadPercent: Int? = nil,
        metadataJSON: String? = nil,
        styleURI: String? = nil
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userLabel = userLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bounds = bounds
        self.sourceRegionID = sourceRegionID?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        self.isDefaultRegion = isDefaultRegion
        self.isHidden = isHidden
        self.downloadPercent = downloadPercent
        self.metadataJSON = metadataJSON?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        self.styleURI = styleURI?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
    }

    var isVisibleToUser: Bool {
        !isHidden
    }

    var selectedTarget: SelectedOfflineMapTarget? {
        SelectedOfflineMapTarget(
            offlineRegionID: id,
            sourceRegionID: sourceRegionID,
            metadataJSON: metadataJSON,
            styleURI: styleURI
        )
    }

    func replacingUserLabel(_ userLabel: String, metadataJSON: String?) -> OfflineRegionListItem {
        OfflineRegionListItem(
            id: id,
            userLabel: userLabel,
            bounds: bounds,
            sourceRegionID: sourceRegionID,
            isDefaultRegion: isDefaultRegion,
            isHidden: isHidden,
            downloadPercent: downloadPercent,
            metadataJSON: metadataJSON,
            styleURI: styleURI
        )
    }

    func replacingDownloadPercent(_ downloadPercent: Int?) -> OfflineRegionListItem {
        OfflineRegionListItem(
            id: id,
            userLabel: userLabel,
            bounds: bounds,
            sourceRegionID: sourceRegionID,
            isDefaultRegion: isDefaultRegion,
            isHidden: isHidden,
            downloadPercent: downloadPercent,
            metadataJSON: metadataJSON,
            styleURI: styleURI
        )
    }
}

struct OfflineRegionVisibilitySplit: Equatable, Sendable {
    let all: [OfflineRegionListItem]
    let visible: [OfflineRegionListItem]
    let hidden: [OfflineRegionListItem]

    init(regions: [OfflineRegionListItem]) {
        all = regions
        visible = regions.filter(\.isVisibleToUser)
        hidden = regions.filter(\.isHidden)
    }

    static let empty = OfflineRegionVisibilitySplit(regions: [])
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
