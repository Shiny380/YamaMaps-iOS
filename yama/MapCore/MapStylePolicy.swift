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
