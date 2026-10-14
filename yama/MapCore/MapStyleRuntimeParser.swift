import Foundation

enum StyleRuntimeParserError: Error, Equatable {
    case rasterSourceHasMultipleLayers(sourceID: String)
}

func parseStyleRuntime(styleJSON: String) throws -> (tileSources: [String: TileSource], layerGroups: [String: LayerGroup], layerGroupOrder: [String]) {
    guard let data = styleJSON.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return ([:], [:], [])
    }

    let definitions = parseLayerGroupDefinitions(root: root)
    var groups = buildInitialLayerGroups(definitions: definitions)
    var sources = parseInitialTileSources(root: root)
    let styleLayers = root["layers"] as? [[String: Any]] ?? []

    for layer in styleLayers {
        guard let layerID = layer["id"] as? String,
              let sourceID = layer["source"] as? String,
              var source = sources[sourceID] else {
            continue
        }

        let matchingGroupIDs = definitions.orderedIDs.compactMap { groupID in
            definitions.byID[groupID]?.layerIDs.contains(layerID) == true ? groupID : nil
        }
        guard !matchingGroupIDs.isEmpty else {
            continue
        }

        if source.isRaster && !source.layers.isEmpty {
            throw StyleRuntimeParserError.rasterSourceHasMultipleLayers(sourceID: sourceID)
        }

        source = TileSource(
            id: source.id,
            label: source.label,
            type: source.type,
            isRaster: source.isRaster,
            layers: source.layers + [StyleLayer(id: layerID)],
            legend: source.legend,
            provider: source.provider
        )
        sources[sourceID] = source

        let visibility = ((layer["layout"] as? [String: Any])?["visibility"] as? String) ?? "visible"
        let opacity = resolveRasterOpacity((layer["paint"] as? [String: Any])) ?? 0.6

        for groupID in matchingGroupIDs {
            guard let group = groups[groupID] else {
                continue
            }
            groups[groupID] = LayerGroup(
                id: group.id,
                label: group.label,
                access: group.access,
                isRaster: source.isRaster,
                layers: group.layers + [StyleLayer(id: layerID)],
                visible: visibility == "visible",
                opacity: opacity,
                avoidOverlap: group.avoidOverlap
            )
        }
    }

    let retainedSources = sources.filter { _, source in
        !source.layers.isEmpty || source.type == "raster-dem"
    }
    return (retainedSources, groups, definitions.orderedIDs)
}

func parseStyleLayerGroups(styleJSON: String) -> [String: LayerGroup] {
    guard let groups = try? parseStyleRuntime(styleJSON: styleJSON).layerGroups else {
        return [:]
    }
    return groups.filter { !$0.value.layers.isEmpty }
}

private struct LayerGroupDefinition {
    let label: String
    let access: EntitlementAccessLevel
    let layerIDs: [String]
    let avoidOverlap: Bool
    let displayOrder: Int?
}

private struct LayerGroupDefinitions {
    let byID: [String: LayerGroupDefinition]
    let orderedIDs: [String]
}

private func parseLayerGroupDefinitions(root: [String: Any]) -> LayerGroupDefinitions {
    guard let groupJSONByID = root["layer-groups"] as? [String: Any] else {
        return LayerGroupDefinitions(byID: [:], orderedIDs: [])
    }

    let definitionsByID = groupJSONByID.reduce(into: [String: LayerGroupDefinition]()) { partial, entry in
        guard let group = entry.value as? [String: Any],
              let label = group["label"] as? String,
              let rawLayerIDs = group["layers"] as? [String] else {
            return
        }

        partial[entry.key] = LayerGroupDefinition(
            label: label,
            access: EntitlementAccessLevel(rawServerValue: group["access"] as? String),
            layerIDs: rawLayerIDs,
            avoidOverlap: (group["avoid_overlap"] as? Bool) ?? false,
            displayOrder: parseLayerGroupDisplayOrder(group["display_order"])
        )
    }

    let orderedIDs = definitionsByID
        .map { (id: $0.key, displayOrder: $0.value.displayOrder) }
        .sorted { lhs, rhs in
            switch (lhs.displayOrder, rhs.displayOrder) {
            case let (lhsOrder?, rhsOrder?):
                lhsOrder == rhsOrder ? lhs.id < rhs.id : lhsOrder < rhsOrder
            case (.some, .none):
                true
            case (.none, .some):
                false
            case (.none, .none):
                lhs.id < rhs.id
            }
        }
        .map(\.id)
    return LayerGroupDefinitions(byID: definitionsByID, orderedIDs: orderedIDs)
}

private func parseLayerGroupDisplayOrder(_ value: Any?) -> Int? {
    guard let number = value as? NSNumber,
          CFGetTypeID(number) != CFBooleanGetTypeID() else {
        return nil
    }
    return value as? Int
}

private func buildInitialLayerGroups(definitions: LayerGroupDefinitions) -> [String: LayerGroup] {
    definitions.byID.reduce(into: [:]) { partial, entry in
        partial[entry.key] = LayerGroup(
            id: entry.key,
            label: entry.value.label,
            access: entry.value.access,
            layers: [],
            visible: false,
            avoidOverlap: entry.value.avoidOverlap
        )
    }
}

private func parseInitialTileSources(root: [String: Any]) -> [String: TileSource] {
    guard let sourceJSONByID = root["sources"] as? [String: [String: Any]] else {
        return [:]
    }
    let sourceLabels = root["source-labels"] as? [String: Any]

    return sourceJSONByID.reduce(into: [:]) { partial, entry in
        let sourceID = entry.key
        let sourceJSON = entry.value
        let type = (sourceJSON["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        partial[sourceID] = TileSource(
            id: sourceID,
            label: resolveSourceLabel(sourceID: sourceID, sourceLabels: sourceLabels),
            type: type,
            isRaster: type == "raster",
            layers: [],
            legend: parseSourceLegend(sourceJSON: sourceJSON),
            provider: ((sourceJSON["metadata"] as? [String: Any])?["provider"] as? String)
        )
    }
}

private func resolveSourceLabel(
    sourceID: String,
    sourceLabels: [String: Any]?
) -> String {
    if let customLabel = sourceLabels?[sourceID] as? String {
        let trimmed = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
    }
    return sourceID
        .replacingOccurrences(of: "[_-]", with: " ", options: .regularExpression)
        .split(separator: " ")
        .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        .joined(separator: " ")
}

private func parseSourceLegend(sourceJSON: [String: Any]) -> SourceLegend? {
    guard let legendValue = sourceJSON["legend"] else {
        return nil
    }

    let legendObject: [String: Any]?
    if let legendDictionary = legendValue as? [String: Any] {
        legendObject = legendDictionary
    } else if let legendString = legendValue as? String,
              let data = legendString.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        legendObject = parsed
    } else {
        legendObject = nil
    }

    guard let legendObject,
          let type = (legendObject["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
          let title = (legendObject["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !title.isEmpty,
          let itemsArray = legendObject["items"] as? [[String: Any]] else {
        return nil
    }

    let items = itemsArray.compactMap { item -> LegendItem? in
        guard let label = (item["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let color = (item["color"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.isEmpty,
              !color.isEmpty else {
            return nil
        }
        return LegendItem(label: label, color: color)
    }

    switch type {
    case "color-scale", "colour-scale":
        guard !items.isEmpty else { return nil }
        return .colorScale(ColorScaleLegend(
            title: title,
            unit: (legendObject["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            items: items
        ))
    case "color-wheel":
        guard (2...8).contains(items.count), items.count == itemsArray.count else { return nil }
        return .colorWheel(ColorWheelLegend(
            title: title,
            unit: (legendObject["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            items: items
        ))
    default:
        return nil
    }
}

private func resolveRasterOpacity(_ paint: [String: Any]?) -> Double? {
    guard let paint else {
        return nil
    }

    if let opacity = paint["raster-opacity"] as? Double {
        return opacity
    }
    if let opacity = paint["raster-opacity"] as? Int {
        return Double(opacity)
    }
    if let opacity = paint["raster-opacity"] as? NSNumber {
        return opacity.doubleValue
    }
    if let rasterOpacity = paint["raster-opacity"] as? [String: Any],
       let stops = rasterOpacity["stops"] as? [[Any]],
       let last = stops.last,
       last.count == 2 {
        if let opacity = last[1] as? Double {
            return opacity
        }
        if let opacity = last[1] as? Int {
            return Double(opacity)
        }
        if let opacity = last[1] as? NSNumber {
            return opacity.doubleValue
        }
    }

    return nil
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
