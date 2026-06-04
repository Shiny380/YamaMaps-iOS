import Foundation

private let availableRegionsRootID = "__available_regions_root__"
private let providerRegionPrefix = "__provider__"

func providerRegionID(_ providerID: String) -> String {
    "\(providerRegionPrefix)\(providerID)"
}

func buildAvailableRegionsRoot(from providers: [MapRegionProvider]) -> NavRegion? {
    guard !providers.isEmpty else {
        return nil
    }

    return NavRegion(
        id: availableRegionsRootID,
        name: "Regions",
        bounds: nil,
        available: true,
        subRegions: providers.map { provider in
            NavRegion(
                id: providerRegionID(provider.id),
                name: provider.name,
                bounds: nil,
                available: true,
                subRegions: provider.navRegions,
                availableStyleIDs: [],
                defaultStyleID: nil,
                info: nil
            )
        },
        availableStyleIDs: [],
        defaultStyleID: nil,
        info: nil
    )
}

func isProviderRegion(_ region: NavRegion) -> Bool {
    region.id.hasPrefix(providerRegionID(""))
}

func collapseProviderOnlyHistory(rootName: String, resolvedHistory: [NavRegion]) -> [String] {
    if resolvedHistory.count == 2,
       let last = resolvedHistory.last,
       isProviderRegion(last) {
        return [rootName]
    }
    return resolvedHistory.map(\.name)
}

func resolveOnlineRegionClickAction(_ region: NavRegion) -> OnlineRegionClickAction {
    switch (region.available, region.subRegions.isEmpty, region.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
    case (false, _, _):
        return .ignore
    case (true, false, _):
        return .navigateToSubRegion
    case (true, true, true):
        return .ignore
    case (true, true, false):
        return .openLeafRegion
    }
}

enum OnlineRegionClickAction: Equatable, Sendable {
    case ignore
    case navigateToSubRegion
    case openLeafRegion
}

enum OnlineRegionBrowseResult: Equatable, Sendable {
    case ignored
    case navigated
    case openLeafRegion
}

func resolveRegionPathNames(root: NavRegion, historyNames: [String]) -> [String] {
    let resolved = resolveRegionHistory(root: root, historyNames: historyNames)
    if resolved.isEmpty {
        return [root.name]
    }
    return resolved.map(\.name)
}

func resolveRegionHistory(root: NavRegion, historyNames: [String]) -> [NavRegion] {
    var resolved = [root]
    var current = root
    let segments = historyNames.first == root.name ? Array(historyNames.dropFirst()) : historyNames

    for segment in segments {
        guard let next = current.subRegions.first(where: { $0.name == segment }) else {
            break
        }
        resolved.append(next)
        current = next
    }

    return resolved
}

func resolveCurrentBrowsableRegion(root: NavRegion, historyNames: [String]) -> NavRegion? {
    let history = resolveRegionHistory(root: root, historyNames: historyNames)
    guard let last = history.last, history.count > 1, !isProviderRegion(last) else {
        return nil
    }
    return last
}

func findRegionPathByID(root: NavRegion, targetRegionID: String) -> [NavRegion]? {
    func search(region: NavRegion, path: [NavRegion]) -> [NavRegion]? {
        if region.id == targetRegionID {
            return path
        }
        for child in region.subRegions {
            if let resolved = search(region: child, path: path + [child]) {
                return resolved
            }
        }
        return nil
    }

    return search(region: root, path: [root])
}
