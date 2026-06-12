import Foundation

func resolveOnlineStyleSelection(
    baseMapStyles: [MapStyle],
    onlineRegion: NavRegion?,
    preferredStyleID: String?,
    endpoints: ServerEndpointBuilder = ServerEndpointBuilder()
) -> ResolvedStyleSelection? {
    let allowedStyleIDs = onlineRegion?.availableStyleIDs ?? []
    let defaultStyleID = onlineRegion?.defaultStyleID
    let isAllowedByRegion: (String) -> Bool = { styleID in
        allowedStyleIDs.isEmpty || allowedStyleIDs.contains(styleID)
    }
    let existsGlobally: (String) -> Bool = { styleID in
        baseMapStyles.isEmpty || baseMapStyles.contains { $0.id == styleID }
    }

    let resolvedStyleID: String?
    if let preferredStyleID,
       isAllowedByRegion(preferredStyleID),
       existsGlobally(preferredStyleID) {
        resolvedStyleID = preferredStyleID
    } else if let defaultStyleID,
              isAllowedByRegion(defaultStyleID),
              existsGlobally(defaultStyleID) {
        resolvedStyleID = defaultStyleID
    } else if !allowedStyleIDs.isEmpty {
        resolvedStyleID = allowedStyleIDs.first(where: existsGlobally)
    } else {
        resolvedStyleID = baseMapStyles.first?.id
    }

    guard let resolvedStyleID,
          let styleURI = try? endpoints.styleURL(id: resolvedStyleID).absoluteString else {
        return nil
    }

    return ResolvedStyleSelection(styleID: resolvedStyleID, styleURI: styleURI)
}

func resolveAvailableBaseMapStyles(
    baseMapStyles: [MapStyle],
    onlineRegion: NavRegion?
) -> [MapStyle] {
    let allowedStyleIDs = onlineRegion?.availableStyleIDs ?? []
    guard !allowedStyleIDs.isEmpty else {
        return baseMapStyles
    }

    let globalStylesByID = Dictionary(uniqueKeysWithValues: baseMapStyles.map { ($0.id, $0) })
    return allowedStyleIDs.compactMap { globalStylesByID[$0] }
}

func resolveBaseMapChoice(
    baseMapStyles: [MapStyle],
    styleID: String?
) -> MapStyle? {
    guard let styleID else {
        return nil
    }

    return baseMapStyles.first(where: { $0.id == styleID })
        ?? MapStyle(id: styleID, label: styleID)
}

func resolveDefaultSelectedSourcesForOfflineDownload(
    tileSources: [String: TileSource],
    layerGroups: [String: LayerGroup]
) -> Set<String> {
    guard !tileSources.isEmpty, !layerGroups.isEmpty else {
        return []
    }

    let sourceByLayerID = tileSources.reduce(into: [String: String]()) { partial, entry in
        for layer in entry.value.layers {
            partial[layer.id] = entry.key
        }
    }
    let visibleGroups = layerGroups.values.filter(\.visible)
    guard !visibleGroups.isEmpty else {
        return []
    }

    var selectedSources = Set<String>()
    for group in visibleGroups {
        for layer in group.layers {
            if let sourceID = sourceByLayerID[layer.id] {
                selectedSources.insert(sourceID)
            }
        }
    }

    if !selectedSources.isEmpty {
        return selectedSources
    }

    let normalizedSources = tileSources.mapValues { normalizeOfflineSelectionTokens($0.id, $0.label) }
    for group in visibleGroups {
        let groupTokens = normalizeOfflineSelectionTokens(group.id, group.label)
        for (sourceID, sourceTokens) in normalizedSources {
            let hasMatch = groupTokens.contains { token in
                sourceTokens.contains { sourceToken in
                    token == sourceToken || token.contains(sourceToken) || sourceToken.contains(token)
                }
            }
            if hasMatch {
                selectedSources.insert(sourceID)
            }
        }
    }

    return selectedSources
}

private func normalizeOfflineSelectionTokens(_ values: String...) -> Set<String> {
    Set(
        values
            .flatMap { value in
                value
                    .lowercased()
                    .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
                    .split(separator: " ")
                    .map(String.init)
                    .filter { $0.count > 2 }
            }
    )
}
