import Foundation

func resolveLoadedStyleID(
    loadedStyleURI: String,
    activeMode: MapSceneMode,
    selectedStyleID: String?
) -> String? {
    let styleIDFromLoadedURI = styleIDFromLoadedStyleURI(loadedStyleURI)
    switch activeMode {
    case .online:
        return styleIDFromLoadedURI ?? selectedStyleID
    case .offline:
        return selectedStyleID ?? styleIDFromLoadedURI
    }
}

func isUsableOnlineStyleJSON(_ styleJSON: String?) -> Bool {
    guard let styleJSON, let data = styleJSON.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          root["sources"] is [String: Any],
          root["layers"] is [[String: Any]],
          let groups = root["layer-groups"] as? [String: Any],
          !groups.isEmpty,
          let parsed = try? parseStyleRuntime(styleJSON: styleJSON) else {
        return false
    }
    return !parsed.layerGroups.isEmpty
}

func applyStyleLoadedCallback(
    currentBucket: StyleStateBucket,
    loadedStyleURI: String?,
    loadedStyleJSON: String?,
    resolvedStyleID: String?,
    layerOverrides: [String: LayerGroupOverride]? = nil,
    activeMode: MapSceneMode = .offline
) -> StyleStateBucket? {
    guard let loadedStyleURI = loadedStyleURI?.trimmingCharacters(in: .whitespacesAndNewlines),
          !loadedStyleURI.isEmpty,
          loadedStyleURI == currentBucket.requestedStyleURI else {
        return nil
    }
    if activeMode == .online && !isUsableOnlineStyleJSON(loadedStyleJSON) {
        return nil
    }

    let parsedRuntime: (tileSources: [String: TileSource], layerGroups: [String: LayerGroup], layerGroupOrder: [String])?
    if loadedStyleURI == defaultMapStyleURI {
        parsedRuntime = nil
    } else {
        parsedRuntime = loadedStyleJSON.flatMap { try? parseStyleRuntime(styleJSON: $0) }
    }
    let rawLayerGroups = parsedRuntime?.layerGroups ?? [:]
    let overriddenLayerGroups = mergeLayerGroupOverrides(
        parsedLayerGroups: rawLayerGroups,
        overrides: layerOverrides ?? [:]
    )

    return currentBucket.withLoadedStyle(
        styleURI: loadedStyleURI,
        styleID: resolvedStyleID,
        parsedTileSettings: parsedRuntime?.tileSources ?? [:],
        parsedLayerGroups: overriddenLayerGroups,
        parsedLayerGroupOrder: parsedRuntime?.layerGroupOrder ?? []
    )
}

private func styleIDFromLoadedStyleURI(_ styleURI: String) -> String? {
    guard let range = styleURI.range(of: "/styles/"),
          let endRange = styleURI.range(of: "/style.json", range: range.upperBound..<styleURI.endIndex),
          range.upperBound < endRange.lowerBound else {
        return nil
    }
    return String(styleURI[range.upperBound..<endRange.lowerBound]).nilIfEmpty
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
